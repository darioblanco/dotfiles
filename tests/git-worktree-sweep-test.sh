#!/bin/sh
# Builds throwaway repositories with one worktree per case, runs git-worktree-sweep with a fake
# gh, and checks which worktrees it removed. Run it outside the Claude sandbox: the sweep refuses
# to run where it can't see other processes.
set -eu
here=$(cd "$(dirname "$0")" && pwd -P)
sweep="$here/../sweep/dot_local/bin/executable_git-worktree-sweep"
tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd -P)
inuse_pid=
named_pid=
cleanup() {
	for pid in $inuse_pid $named_pid; do
		{ kill "$pid" && wait "$pid"; } 2>/dev/null || true
	done
	chmod -R u+w "$tmp" 2>/dev/null || true
	rm -rf "$tmp"
}
trap cleanup EXIT

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export XDG_CACHE_HOME="$tmp/cache"

# The fake gh checks it was asked for one branch's pull requests in any state, and prints those in
# $FAKE_GH_PRS (branch, head commit, state) as the real one does with the script's --jq.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/gh" <<'EOF'
#!/bin/sh
if [ -n "${FAKE_GH_FAIL:-}" ]; then
	echo "gh: not logged in" >&2
	exit 1
fi
case " $* " in " pr list --head "*" --state all "*" headRefOid,state "*) ;; *) echo "unexpected gh $*" >&2; exit 2 ;; esac
B=$4 awk -F'\t' '$1 "" == ENVIRON["B"] "" { print $2 "\t" $3 }' "$FAKE_GH_PRS"
EOF
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"
export FAKE_GH_PRS="$tmp/prs.tsv"

git init -q --bare -b main "$tmp/origin.git"
git clone -q "$tmp/origin.git" "$tmp/repo" 2>/dev/null
repo="$tmp/repo"
echo one >"$repo/tracked.txt"
git -C "$repo" add tracked.txt
git -C "$repo" commit -q -m first
git -C "$repo" push -q origin main
git -C "$repo" remote set-head origin main
# Ignored in every worktree: rebuildable folders and an env file.
printf 'node_modules/\n.env\nbuild/\n.claude/\n.local/\n' >"$repo/.git/info/exclude"
# Hiding untracked files must not hide them from the sweep.
git -C "$repo" config status.showUntrackedFiles no

# new_worktree BRANCH [FOLDER]: a worktree on BRANCH, in $tmp/wt/FOLDER (BRANCH by default),
# with one commit of its own; prints its commit.
new_worktree() {
	dir="$tmp/wt/${2:-$1}"
	git -C "$repo" worktree add -q -b "$1" "$dir" main
	git -C "$dir" commit -q --allow-empty -m "$1"
	git -C "$dir" rev-parse HEAD
}
pr() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >>"$FAKE_GH_PRS"; }
: >"$FAKE_GH_PRS"

pr merged "$(new_worktree merged)" MERGED
pr closed "$(new_worktree closed)" CLOSED
pr open "$(new_worktree open)" OPEN
# An earlier pull request of the branch was closed at this commit, and a new one is open.
reopened=$(new_worktree reopened)
pr reopened "$reopened" CLOSED
pr reopened "$reopened" OPEN
new_worktree no-pr >/dev/null
pr spaced "$(new_worktree spaced "with space")" MERGED

old=$(new_worktree moved-on)
pr moved-on "$old" MERGED
git -C "$tmp/wt/moved-on" commit -q --allow-empty -m "after the merge"

pr untracked "$(new_worktree untracked)" MERGED
echo work >"$tmp/wt/untracked/notes.txt"
pr changed "$(new_worktree changed)" MERGED
echo two >"$tmp/wt/changed/tracked.txt"

pr rebuildable "$(new_worktree rebuildable)" MERGED
mkdir -p "$tmp/wt/rebuildable/node_modules" "$tmp/wt/rebuildable/app/node_modules"
echo dependency >"$tmp/wt/rebuildable/node_modules/x.js"
echo dependency >"$tmp/wt/rebuildable/app/node_modules/y.js"
pr env-file "$(new_worktree env-file)" MERGED
echo SECRET=local >"$tmp/wt/env-file/.env"
# An ignored folder is judged by what is in it.
pr claude-cache "$(new_worktree claude-cache)" MERGED
mkdir -p "$tmp/wt/claude-cache/.claude/.cc-writes"
echo x >"$tmp/wt/claude-cache/.claude/.cc-writes/x"
pr local-keys "$(new_worktree local-keys)" MERGED
mkdir -p "$tmp/wt/local-keys/.local/cache"
echo key >"$tmp/wt/local-keys/.local/keys"

# A rebuildable-named folder is still searched for what would be lost: a clone or an env file.
pr build-env "$(new_worktree build-env)" MERGED
mkdir -p "$tmp/wt/build-env/build/config"
echo SECRET=local >"$tmp/wt/build-env/build/config/.env"

# A worktree nested in an ignored, rebuildable folder of another: removing the outer one would
# take the inner one's work with it.
pr outer "$(new_worktree outer)" MERGED
git -C "$repo" worktree add -q -b inner "$tmp/wt/outer/build/inner" main
echo work >"$tmp/wt/outer/build/inner/notes.txt"

pr in-use "$(new_worktree in-use)" MERGED
mkdir -p "$tmp/wt/in-use/sub dir"
(cd "$tmp/wt/in-use/sub dir" && exec sleep 100000) >/dev/null 2>&1 &
inuse_pid=$!
# A process working elsewhere that names a file in the worktree on its command line.
pr named "$(new_worktree named)" MERGED
(cd / && exec perl -e 'sleep 100000' "$tmp/wt/named/server.js") >/dev/null 2>&1 &
named_pid=$!
# A worktree whose path is only the start of the one that process names: not in use.
pr nam "$(new_worktree nam)" MERGED

sleep 0 &
dead_pid=$!
wait "$dead_pid"
pr stale-lock "$(new_worktree stale-lock)" MERGED
git -C "$repo" worktree lock --reason "claude agent agent-a1 (pid $dead_pid start Mon Jan 1 00:00:00 2026)" "$tmp/wt/stale-lock"
pr live-lock "$(new_worktree live-lock)" MERGED
git -C "$repo" worktree lock --reason "claude agent agent-a2 (pid $$ start Mon Jan 1 00:00:00 2026)" "$tmp/wt/live-lock"
pr own-lock "$(new_worktree own-lock)" MERGED
git -C "$repo" worktree lock --reason "keep this one" "$tmp/wt/own-lock"

# Detached worktrees: their .git file's time is when they were made.
for name in detached-on-main detached-ahead detached-new rebasing; do
	git -C "$repo" worktree add -q --detach "$tmp/wt/$name" main
done
git -C "$tmp/wt/detached-ahead" commit -q --allow-empty -m "not on main"
mkdir "$(git -C "$tmp/wt/rebasing" rev-parse --absolute-git-dir)/rebase-merge"
touch -t 202601010000 "$tmp/wt/detached-on-main/.git" "$tmp/wt/detached-ahead/.git" "$tmp/wt/rebasing/.git"

# Worktrees whose folder is gone. Only a record that is old, whose parent folder is there and whose
# commit a branch has, is removed.
age_record() { touch -t 202601010000 "$(git -C "$1" rev-parse --absolute-git-dir)/gitdir"; }
new_worktree gone >/dev/null
age_record "$tmp/wt/gone"
new_worktree unplugged disk/unplugged >/dev/null
age_record "$tmp/wt/disk/unplugged"
new_worktree moved >/dev/null
new_worktree gone-locked >/dev/null
age_record "$tmp/wt/gone-locked"
git -C "$repo" worktree lock "$tmp/wt/gone-locked"
git -C "$repo" worktree add -q --detach "$tmp/wt/gone-detached" main
git -C "$tmp/wt/gone-detached" commit -q --allow-empty -m "only here"
age_record "$tmp/wt/gone-detached"
mkdir "$tmp/away"
mv "$tmp/wt/gone" "$tmp/wt/disk" "$tmp/wt/moved" "$tmp/wt/gone-locked" "$tmp/wt/gone-detached" "$tmp/away"
recorded() { git -C "$repo" worktree list --porcelain | grep -q "^worktree $tmp/wt/$1$"; }

removed="merged closed with?space rebuildable claude-cache nam stale-lock detached-on-main"
kept="open reopened no-pr moved-on untracked changed env-file local-keys build-env outer outer/build/inner"
kept="$kept in-use named live-lock own-lock detached-ahead detached-new rebasing"

fail() {
	printf 'git-worktree-sweep: %s\n--- output\n%s\n' "$1" "$output" >&2
	exit 1
}
check() {
	for name in $removed; do
		# shellcheck disable=SC2086 # the glob matches the name with a space
		set -- "$tmp"/wt/$name
		[ ! -e "$1" ] || fail "kept $name, which it should remove"
	done
	for name in $kept; do
		[ -d "$tmp/wt/$name" ] || fail "removed $name, which it should keep"
	done
}

# Where it can't see other processes (a sandbox), it stops before removing anything.
mkdir "$tmp/no-ps"
printf '#!/bin/sh\nexit 1\n' >"$tmp/no-ps/ps"
chmod +x "$tmp/no-ps/ps"
if output=$(PATH="$tmp/no-ps:$PATH" sh "$sweep" "$repo" 2>&1); then fail "ran without seeing processes"; fi
[ -d "$tmp/wt/merged" ] || fail "removed a worktree without seeing processes"

# Nor where lsof sees almost no processes.
mkdir "$tmp/blind-lsof"
printf '#!/bin/sh\nexit 0\n' >"$tmp/blind-lsof/lsof"
chmod +x "$tmp/blind-lsof/lsof"
if output=$(PATH="$tmp/blind-lsof:$PATH" sh "$sweep" "$repo" 2>&1); then fail "ran with an lsof that sees nothing"; fi
[ -d "$tmp/wt/merged" ] || fail "removed a worktree with an lsof that sees nothing"

# gh failing: nothing is removed.
output=$(FAKE_GH_FAIL=1 sh "$sweep" "$repo")
[ -d "$tmp/wt/merged" ] || fail "removed a worktree while gh was failing"
case $output in *"can't list its pull requests"*) ;; *) fail "didn't say why it skipped the repository" ;; esac

# A dry run removes nothing and names what it would remove.
output=$(sh "$sweep" --dry-run "$tmp")
[ -d "$tmp/wt/merged" ] || fail "removed a worktree in a dry run"
case $output in *"would remove $tmp/wt/merged"*) ;; *) fail "the dry run didn't list the merged worktree" ;; esac
recorded gone || fail "removed a record in a dry run"

# A path inside a worktree sweeps its repository; the main checkout is never touched.
output=$(sh "$sweep" "$tmp/wt/open")
check
[ -d "$repo/.git" ] || fail "removed the main checkout"
case $output in *"kept $tmp/wt/untracked: uncommitted changes"*) ;; *) fail "didn't give the reason it kept a worktree" ;; esac
case $output in *"kept $tmp/wt/env-file: ignored files that may not rebuild (.env)"*) ;; *) fail "didn't name the ignored file it kept" ;; esac
case $output in *"kept $tmp/wt/local-keys: ignored files that may not rebuild (.local/keys)"*) ;; *) fail "didn't name the file in an ignored folder" ;; esac
git -C "$repo" show-ref -q --verify refs/heads/merged || fail "deleted a branch"
case $output in *"review $tmp/wt/no-pr: "*) ;; *) fail "didn't ask for a review of a branch without a pull request" ;; esac
case $output in *"review $tmp/wt/detached-ahead: "*) ;; *) fail "didn't ask for a review of a detached commit" ;; esac
case $output in *"kept the record of $tmp/wt/gone-locked: locked"*) ;; *) fail "didn't say a missing worktree is locked" ;; esac
if recorded gone; then fail "kept the record of a worktree that is gone"; fi
git -C "$repo" show-ref -q --verify refs/heads/gone || fail "deleted the branch of a worktree that is gone"
for name in disk/unplugged moved gone-locked gone-detached; do
	recorded "$name" || fail "removed the record of $name, which may come back"
done

# A removal git can't finish is logged as a failure, not as a worktree it kept.
pr stuck "$(new_worktree stuck)" MERGED
mkdir -p "$tmp/wt/stuck/node_modules/pkg"
echo dependency >"$tmp/wt/stuck/node_modules/pkg/x.js"
chmod 555 "$tmp/wt/stuck/node_modules/pkg"
HOME="$tmp/home" sh "$sweep" --log "$repo"
chmod 755 "$tmp/wt/stuck/node_modules/pkg"
log="$tmp/home/Library/Logs/git-worktree-sweep.log"
output=$(cat "$log")
case $output in *"failed $tmp/wt/stuck"*) ;; *) fail "didn't log the failed removal" ;; esac
case $output in *kept*) fail "--log logged the worktrees it kept" ;; esac

# --enable writes a valid nightly job and loads it; --disable unloads and removes it. A job that
# launchd refuses isn't left behind. The fake launchctl records its arguments.
cat >"$tmp/bin/launchctl" <<'EOF'
#!/bin/sh
echo "$*" >>"$FAKE_LAUNCHCTL"
[ "$1" != bootstrap ] || [ -z "${FAKE_LAUNCHCTL_FAIL:-}" ]
EOF
chmod +x "$tmp/bin/launchctl"
export FAKE_LAUNCHCTL="$tmp/launchctl.log"
job="$tmp/home/Library/LaunchAgents/local.git-worktree-sweep.plist"
output=$(HOME="$tmp/home" sh "$sweep" --enable 2>&1) || fail "--enable failed"
plutil -lint -s "$job" || fail "--enable wrote an invalid job"
grep -q "^bootstrap gui/$(id -u) $job$" "$FAKE_LAUNCHCTL" || fail "--enable didn't load the job"
output=$(HOME="$tmp/home" sh "$sweep" --disable 2>&1) || fail "--disable failed"
[ ! -e "$job" ] || fail "--disable left the job"
[ "$(tail -n 1 "$FAKE_LAUNCHCTL")" = "bootout gui/$(id -u)/local.git-worktree-sweep" ] || fail "--disable didn't unload the job"
if output=$(FAKE_LAUNCHCTL_FAIL=1 HOME="$tmp/home" sh "$sweep" --enable 2>&1); then fail "--enable hid a launchd failure"; fi
[ ! -e "$job" ] || fail "--enable left a job launchd refused"

# The installer adds only the command, replaces its own copy, and never overwrites local edits.
installed="$tmp/install/.local/bin/git-worktree-sweep"
mkdir "$tmp/install"
install_sweep() {
	HOME="$tmp/install" XDG_CONFIG_HOME="$tmp/install/.config" XDG_DATA_HOME="$tmp/install/.local/share" \
		sh "$here/../agents/install-sweep.sh" 2>&1
}
output=$(install_sweep) || fail "the installer failed"
output=$(install_sweep) || fail "the installer failed the second time"
[ -x "$installed" ] || fail "the installer didn't install the command"
[ ! -e "$tmp/install/Library/LaunchAgents" ] || fail "installing enabled the nightly job"
echo '# local edit' >>"$installed"
if output=$(install_sweep); then fail "the installer overwrote local edits"; fi
grep -q '^# local edit$' "$installed" || fail "the installer lost local edits"

echo "git-worktree-sweep: ok"
