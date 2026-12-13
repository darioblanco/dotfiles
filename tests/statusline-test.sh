#!/bin/sh
# Runs the Claude status line with a fake df and checks when it shows free disk space.
set -eu
here=$(cd "$(dirname "$0")" && pwd -P)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat >"$tmp/df" <<'FAKE'
#!/bin/sh
printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
printf '/dev/disk3s5 970000000 1 %s 50%% /\n' "$FAKE_FREE_KB"
FAKE
chmod +x "$tmp/df"
input='{"model":{"display_name":"Opus"},"cwd":"/x/repo","context_window":{"used_percentage":12}}'
line() { printf '%s' "$input" | HOME="$tmp" FAKE_FREE_KB=$(($1 * 1048576)) PATH="$tmp:$PATH" sh "$here/../home/dot_claude/executable_statusline.sh"; }
fail() {
	printf 'statusline: %s\n' "$1" >&2
	exit 1
}
esc=$(printf '\033')
[ "$(line 150)" = "Opus · repo · ctx 12%" ] || fail "showed disk space with 150 GB free: $(line 150)"
[ "$(line 80)" = "Opus · repo · ctx 12% · disk 80 GB free" ] || fail "didn't show 80 GB free: $(line 80)"
[ "$(line 30)" = "Opus · repo · ctx 12% · ${esc}[31mdisk 30 GB free${esc}[0m" ] || fail "didn't show 30 GB free in red: $(line 30)"
echo "statusline: ok"
bar="$here/../home/dot_config/swiftbar/executable_agents.1m.sh"
HOME="$tmp" sh "$bar" | grep -q 'Open a Claude Code session' || fail "empty usage"
mkdir -p "$tmp/.cache"
echo '{"five_hour_left":18,"seven_day_left":40,"five_hour_resets_at":0,"seven_day_resets_at":0,"updated_at":0}' >"$tmp/.cache/claude-limits.json"
HOME="$tmp" sh "$bar" | grep -q '18% | color=' || fail "low balance"
echo '{"five_hour_left":18,"updated_at":0}' >"$tmp/.cache/claude-limits.json"
HOME="$tmp" sh "$bar" | grep -q 'Weekly: unavailable' || fail "partial limits"
