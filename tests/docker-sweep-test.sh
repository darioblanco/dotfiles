#!/bin/sh
# Runs docker-sweep with a fake docker that records its arguments, and checks what it asks for.
set -eu
cd "$(dirname "$0")/.."
sweep=sweep/dot_local/bin/executable_docker-sweep
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" CALLS="$tmp/calls" PATH="$tmp/bin:$PATH"
unset DOCKER_HOST BUILDX_BUILDER FAKE_DOWN FAKE_FAIL FAKE_ENDPOINT FAKE_HANG
mkdir -p "$tmp/bin" "$HOME"
fail() {
	echo "docker-sweep test: $1" >&2
	[ ! -f "$tmp/out" ] || cat "$tmp/out" >&2
	exit 1
}
cat >"$tmp/bin/docker" <<'EOF'
#!/bin/sh
echo "${DOCKER_HOST:-none} ${BUILDX_BUILDER:-none} $*" >>"$CALLS"
if [ -n "${FAKE_HANG:-}" ] && [ "$1" = builder ]; then
	# Like the real docker, ignore SIGALRM, and leave a plugin holding the output open.
	trap '' ALRM
	sleep 20 &
	wait
fi
case "$*" in
"context inspect"*) echo "${FAKE_ENDPOINT-unix:///fake.sock}" ;;
version) [ -z "${FAKE_DOWN:-}" ] ;;
"volume ls"*) echo abc123 ;;
"system df") echo disk-use ;;
"volume prune"*)
	if [ -n "${FAKE_FAIL:-}" ]; then
		echo "first line"
		echo "daemon said no"
		exit 1
	fi
	printf 'Deleted Volumes:\nabc123\n\nTotal reclaimed space: 5GB\n'
	;;
"image prune"*) printf 'Deleted Images:\nuntagged: example:1\ndeleted: sha256:1\n\nTotal reclaimed space: 2GB\n' ;;
"builder prune"*) printf 'ID\tSIZE\nx\t1GB\nTotal:\t1GB\n' ;;
*) exit 2 ;;
esac
EOF
chmod +x "$tmp/bin/docker"
run() { run_with FAKE_NOTHING=1 "$@"; }
# run_with NAME=VALUE ARG...: sets the variable for this run only.
run_with() {
	setting=$1
	shift
	: >"$CALLS"
	status=0
	env "$setting" sh "$sweep" "$@" >"$tmp/out" 2>&1 || status=$?
}
no_prune() { if grep -q prune "$CALLS"; then fail "$1"; fi; }

# It asks for exactly these removals, on the Docker it checked: only labelled, unnamed volumes, and
# only images and build cache over a week old.
run
[ "$status" = 0 ] || fail "a sweep failed"
grep prune "$CALLS" >"$tmp/prunes"
diff - "$tmp/prunes" <<'EOF' || fail "unexpected removals"
unix:///fake.sock default volume prune --force --filter label=com.docker.volume.anonymous
unix:///fake.sock default image prune --all --force --filter until=168h
unix:///fake.sock default builder prune --force --filter until=168h
EOF
diff - "$tmp/out" <<'EOF' || fail "unexpected report"
unnamed volumes: 5GB freed
removed the image example:1
unused images: 2GB freed
build cache: 1GB freed
EOF

# A dry run removes nothing.
run --dry-run
[ "$status" = 0 ] || fail "a dry run failed"
no_prune "a dry run removed something"
grep -q 'would remove the unnamed volume abc123' "$tmp/out" || fail "a dry run hid a volume"
grep -q disk-use "$tmp/out" || fail "a dry run hid the disk use"
grep -q 'volume ls --quiet --filter dangling=true --filter label=com.docker.volume.anonymous' "$CALLS" ||
	fail "a dry run listed other volumes"

# Another machine's Docker is never swept, however it is chosen.
run_with FAKE_ENDPOINT=ssh://elsewhere
[ "$status" = 1 ] || fail "accepted a remote context"
no_prune "swept a remote context"
run_with DOCKER_HOST=tcp://elsewhere:2375
[ "$status" = 1 ] || fail "accepted a remote DOCKER_HOST"
no_prune "swept a remote DOCKER_HOST"
run_with FAKE_ENDPOINT=
[ "$status" = 1 ] || fail "accepted an unknown Docker"
no_prune "swept an unknown Docker"

# Docker not running is nothing to do.
run_with FAKE_DOWN=1
[ "$status" = 0 ] || fail "failed when Docker isn't running"
no_prune "swept when Docker isn't running"
grep -q "isn't running" "$tmp/out" || fail "didn't say Docker isn't running"

# A Docker that hangs is given up on. A copy with a short limit keeps the test fast.
sed 's/within 1800/within 1/' "$sweep" >"$tmp/short"
real=$sweep
sweep="$tmp/short"
began=$(date +%s)
run_with FAKE_HANG=1
sweep=$real
[ $(($(date +%s) - began)) -lt 10 ] || fail "waited for a Docker that hangs"
[ "$status" = 1 ] || fail "hid a Docker that hangs"
grep -q '^failed to remove build cache' "$tmp/out" || fail "didn't report a Docker that hangs"

# A builder chosen elsewhere is not pruned.
run_with BUILDX_BUILDER=team-remote
grep -q '^unix:///fake.sock default builder prune' "$CALLS" || fail "pruned another builder"

# One failure is reported and doesn't stop the rest.
run_with FAKE_FAIL=1
[ "$status" = 1 ] || fail "hid a failure"
grep -qx 'failed to remove unnamed volumes: daemon said no' "$tmp/out" || fail "didn't report the failure"
grep -q 'builder prune' "$CALLS" || fail "a failure stopped the sweep"

run --unknown
[ "$status" = 64 ] || fail "accepted an unknown option"
no_prune "swept with an unknown option"
run --log
[ ! -s "$tmp/out" ] || fail "--log printed"
grep -qE '^[0-9TZ:-]+ unused images: 2GB freed$' "$HOME/Library/Logs/docker-sweep.log" || fail "--log didn't log"
run --help
grep -q '^Usage: docker-sweep' "$tmp/out" || fail "--help has no usage"

# --enable writes and loads a valid nightly job that logs. --disable removes it. A job that launchd
# refuses isn't left behind.
cat >"$tmp/bin/launchctl" <<'EOF'
#!/bin/sh
echo "$*" >>"$FAKE_LAUNCHCTL"
[ "$1" != bootstrap ] || [ -z "${FAKE_LAUNCHCTL_FAIL:-}" ]
EOF
chmod +x "$tmp/bin/launchctl"
export FAKE_LAUNCHCTL="$tmp/launchctl.log"
job="$HOME/Library/LaunchAgents/local.docker-sweep.plist"
run --enable
[ "$status" = 0 ] || fail "--enable failed"
no_prune "--enable swept"
plutil -lint -s "$job" || fail "--enable wrote an invalid job"
grep -q '/docker-sweep" --log<' "$job" || fail "the nightly job doesn't log"
[ "$(plutil -extract EnvironmentVariables.DOCKER_HOST raw "$job")" = unix:///fake.sock ] ||
	fail "the nightly job may sweep another Docker"
case $(plutil -extract EnvironmentVariables.PATH raw "$job") in
"$tmp/bin:"*) ;;
*) fail "the nightly job may not find docker" ;;
esac
grep -q "^bootstrap gui/$(id -u) $job$" "$FAKE_LAUNCHCTL" || fail "--enable didn't load the job"
run --disable
[ ! -e "$job" ] || fail "--disable left the job"
[ "$(tail -n 1 "$FAKE_LAUNCHCTL")" = "bootout gui/$(id -u)/local.docker-sweep" ] || fail "--disable didn't unload the job"
run_with DOCKER_HOST=ssh://elsewhere --enable
[ "$status" = 1 ] || fail "--enable accepted a remote Docker"
[ ! -e "$job" ] || fail "--enable scheduled a remote Docker"
run_with FAKE_LAUNCHCTL_FAIL=1 --enable
[ "$status" = 1 ] || fail "--enable hid a launchd failure"
[ ! -e "$job" ] || fail "--enable left a job launchd refused"

# The installer adds only this command, leaves the job off and never overwrites local edits.
export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
installed="$HOME/.local/bin/docker-sweep"
sh agents/install-sweep.sh docker-sweep >"$tmp/out" 2>&1 || fail "the installer failed"
cmp -s "$sweep" "$installed" || fail "the installer didn't install the command"
[ -x "$installed" ] || fail "the installed command can't run"
[ ! -e "$HOME/.local/bin/git-worktree-sweep" ] || fail "the installer added the other sweep"
[ ! -e "$job" ] || fail "installing enabled the nightly job"
echo '# local edit' >>"$installed"
if sh agents/install-sweep.sh docker-sweep >"$tmp/out" 2>&1; then fail "the installer overwrote local edits"; fi
grep -qx '# local edit' "$installed" || fail "the installer lost local edits"
if sh agents/install-sweep.sh missing >"$tmp/out" 2>&1; then fail "installed an unknown sweep"; fi
echo "docker-sweep: ok"
