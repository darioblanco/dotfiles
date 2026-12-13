#!/bin/sh
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# Claude reports plan usage locally. Rex shows live agent status.
jq=$(command -v jq || echo /opt/homebrew/bin/jq)
file="$HOME/.cache/claude-limits.json"

if [ -f "$file" ]; then limits=$(cat "$file"); else limits='null'; fi

# shellcheck disable=SC2016 # jq expressions, not shell
"$jq" -rn --argjson l "$limits" '
  def until(t): ((t // 0) - now) as $s
    | if t == null or $s <= 0 then "now"
      elif $s >= 86400 then "\($s / 86400 | round) days"
      elif $s >= 3600 then "\($s / 3600 | round) h"
      else "\([$s / 60 | round, 1] | max) min" end;
  def ago(t): ((now - t) / 60 | round) as $m
    | if $m < 1 then "just now" elif $m < 60 then "\($m) min ago" else "\($m / 60 | round) h ago" end;
  (if $l == null then "✻ –" else "✻ \($l.five_hour_left)%" end) as $limit
  | (if $l != null and $l.five_hour_left < 20 then " | color=#d97757" else "" end) as $warn
  | "\($limit)\($warn)",
    "---",
    (if $l == null then "Open a Claude Code session to load your limits"
     else
       (if $l.five_hour_resets_at == null then "5 hours: unavailable" else "5 hours: \($l.five_hour_left)% left · resets in \(until($l.five_hour_resets_at))" end),
       (if $l.seven_day_resets_at == null then "Weekly: unavailable" else "Weekly: \($l.seven_day_left)% left · resets in \(until($l.seven_day_resets_at))" end),
       "Updated \(ago($l.updated_at)) | color=gray"
     end)
'
