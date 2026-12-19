#!/bin/bash
# Runs claude-sessions against fake `claude`, `ps` and `tmux` commands and real temporary git repos.
set -uo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fails=0

check() {
  local name=$1 expected=$2 actual=$3
  if [[ $expected == "$actual" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name"
    echo "     expected: $expected"
    echo "     actual:   $actual"
    fails=$((fails + 1))
  fi
}

# --- fixtures -------------------------------------------------------------
mkdir -p "$work/bin" "$work/repo-a" "$work/repo-b" "$work/no-git"
git -C "$work/repo-a" init -q -b fix-login-bug
git -C "$work/repo-b" init -q -b main
now=$(date +%s)
ms() { echo $(((now - $1) * 1000)); }

# 1001 waiting, pane %1 in a named window
# 1002 busy, started through a wrapper (9000), pane %2 in an auto-named window
# 1003 idle, not in tmux, no git repo
# 1004 the same session as 1001, suspended (stat T)
# 1005 idle, pane %4
# 1006 suspended with no live copy, pane %4
cat >"$work/agents.json" <<EOF
[
  {"pid": 1001, "cwd": "$work/repo-a", "kind": "interactive", "startedAt": $(ms 300), "sessionId": "aaaa-1111", "name": "Fix login redirect loop", "status": "waiting", "waitingFor": "input needed"},
  {"pid": 1002, "cwd": "$work/repo-b", "kind": "interactive", "startedAt": $(ms 120), "sessionId": "bbbb-2222", "name": "Refactor nav component", "status": "busy"},
  {"pid": 1003, "cwd": "$work/no-git", "kind": "interactive", "startedAt": $(ms 7200), "sessionId": "cccc-3333", "name": "Investigate flaky test", "status": "idle"},
  {"pid": 1004, "cwd": "$work/repo-a", "kind": "interactive", "startedAt": $(ms 90000), "sessionId": "aaaa-1111", "name": "Fix login redirect loop", "status": "idle"},
  {"pid": 1005, "cwd": "$work/repo-b", "kind": "interactive", "startedAt": $(ms 600), "sessionId": "dddd-4444", "name": "Update install section", "status": "idle"},
  {"pid": 1006, "cwd": "$work/repo-b", "kind": "interactive", "startedAt": $(ms 90000), "sessionId": "eeee-5555", "name": "Old experiment", "status": "idle"}
]
EOF

cat >"$work/ps.txt" <<'EOF'
  501     1 Ss
  502     1 Ss
  503     1 Ss
  504     1 Ss
 9000   502 S
 1001   501 S+
 1002  9000 S+
 1003   503 S+
 1004   501 T
 1005   504 S+
 1006   504 T
EOF

printf '%s\n' \
  $'501\t%1\twork\t1\tapi\t0' \
  $'502\t%2\twork\t3\t2.1.0\t1' \
  $'504\t%4\twork\t5\tdocs\t0' >"$work/panes.txt"

cat >"$work/bin/claude" <<EOF
#!/bin/bash
[[ -n \${FAKE_CLAUDE_FAIL:-} ]] && exit 1
[[ "\$1 \$2" == "agents --json" ]] && cat "$work/agents.json"
EOF
cat >"$work/bin/ps" <<EOF
#!/bin/bash
cat "$work/ps.txt"
EOF
cat >"$work/bin/tmux" <<EOF
#!/bin/bash
if [[ \$1 == list-panes ]]; then
  [[ -n \${FAKE_TMUX_DOWN:-} ]] && exit 1
  cat "$work/panes.txt"
elif [[ \$1 == show-option ]]; then
  [[ \$3 == @claude-sessions-key ]] && echo "\${FAKE_TMUX_KEY:-}"
else
  echo "\$*" >>"$work/tmux.log"
fi
EOF
chmod +x "$work/bin/"*

cs() { PATH="$work/bin:/usr/bin:/bin" "$root/claude-sessions" "$@"; }

# --- tests ----------------------------------------------------------------
json=$(cs --json)
check "sorted by urgency, then oldest first" "1001 1003 1005 1002 1006" "$(jq -r 'map(.pid) | join(" ")' <<<"$json")"
check "states" "waiting idle idle working suspended" "$(jq -r 'map(.state) | join(" ")' <<<"$json")"
check "window labels (auto-named window shows session:index)" "api - docs work:3 docs" "$(jq -r 'map(.tmux.label // "-") | join(" ")' <<<"$json")"
check "pane found through a wrapper process" "%2" "$(jq -r '.[] | select(.pid == 1002) | .tmux.pane_id' <<<"$json")"
check "branches, null outside git" "fix-login-bug null main" "$(jq -r '[.[0,1,2].branch] | map(. // "null") | join(" ")' <<<"$json")"
check "project is the folder name" "repo-a" "$(jq -r '.[0].project' <<<"$json")"
check "waiting_for passed through" "input needed" "$(jq -r '.[0].waiting_for' <<<"$json")"
check "suspended copy folded into its live row" "[1004]" "$(jq -c '.[] | select(.pid == 1001) | .suspended_pids' <<<"$json")"
check "suspended copy has no row of its own" "0" "$(jq '[.[] | select(.pid == 1004)] | length' <<<"$json")"
check "a lone suspended session keeps its row" "suspended" "$(jq -r '.[] | select(.pid == 1006) | .state' <<<"$json")"
check "age in seconds" "1" "$(jq -r '.[] | select(.pid == 1003) | .age_seconds | (. >= 7200 and . < 7260) | if . then 1 else 0 end' <<<"$json")"

table=$(cs)
check "table: header" "STATE" "$(head -1 <<<"$table" | awk '{print $1}')"
check "table: one row per session" "6" "$(wc -l <<<"$table" | tr -d ' ')"
check "table: waiting first, with what it waits for" "1" "$(sed -n 2p <<<"$table" | grep -c '^waiting .*Fix login redirect loop  (input needed)  (+1 suspended)$')"
check "table: ages" "5m 2h 10m 2m 1d" "$(tail -n +2 <<<"$table" | awk '{print $2}' | paste -sd' ' -)"
check "table: no color when not a terminal" "0" "$(grep -c $'\033' <<<"$table")"

lines=$(cs --picker-lines)
check "picker: pid as hidden first field" "1001" "$(sed -n 2p <<<"$lines" | cut -f1)"
check "picker: colored" "1" "$(grep -c $'\033\\[1;33mwaiting' <<<"$lines")"
check "picker: NO_COLOR honored" "0" "$(NO_COLOR=1 cs --picker-lines | grep -c $'\033')"

check "summary" "⚠1 ✓2 …1" "$(cs --summary)"
check "summary is silent on failure" "" "$(FAKE_CLAUDE_FAIL=1 cs --summary 2>&1)"

: >"$work/tmux.log"
cs jump 1005
check "jump by pid" "switch-client -t %4 ; select-window -t %4 ; select-pane -t %4" "$(cat "$work/tmux.log")"

: >"$work/tmux.log"
cs jump 1004
check "jump by a folded suspended pid goes to its live pane" "switch-client -t %1 ; select-window -t %1 ; select-pane -t %1" "$(cat "$work/tmux.log")"

: >"$work/tmux.log"
cs jump aaaa
check "jump by session id prefix" "switch-client -t %1 ; select-window -t %1 ; select-pane -t %1" "$(cat "$work/tmux.log")"

out=$(cs jump 1003 2>&1); status=$?
check "jump outside tmux fails clearly" "1:no pane" "$status:$(grep -o 'no pane' <<<"$out")"
out=$(cs jump 9999 2>&1); status=$?
check "jump to an unknown id fails" "1:no running session matches 9999" "$status:${out#claude-sessions: }"

: >"$work/tmux.log"
echo 3 | CLAUDE_SESSIONS_NO_FZF=1 cs --popup >/dev/null
check "numbered picker jumps to the chosen row" "switch-client -t %4 ; select-window -t %4 ; select-pane -t %4" "$(cat "$work/tmux.log")"

check "no tmux server: still lists sessions" "5:0" "$(FAKE_TMUX_DOWN=1 cs --json | jq -r '"\(length):\(map(select(.tmux)) | length)"')"
out=$(FAKE_CLAUDE_FAIL=1 cs 2>&1); status=$?
check "claude agents failure is reported" "1:1" "$status:$(grep -c 'claude agents --json' <<<"$out")"

# --- TPM entry point ------------------------------------------------------------
: >"$work/tmux.log"
PATH="$work/bin:/usr/bin:/bin" "$root/claude-sessions.tmux"
check "tpm: binds S by default" "bind-key S display-popup -E -w 90% -h 50% $root/claude-sessions --popup" "$(cat "$work/tmux.log")"
: >"$work/tmux.log"
FAKE_TMUX_KEY=g PATH="$work/bin:/usr/bin:/bin" "$root/claude-sessions.tmux"
check "tpm: honors @claude-sessions-key" "bind-key g" "$(cut -d' ' -f1-2 "$work/tmux.log")"

# --- installer --------------------------------------------------------------
dest="$work/install-bin"
out=$(PATH="$work/bin:/usr/bin:/bin" "$root/install.sh" --prefix "$dest" --key g 2>&1)
check "install: copies an executable" "1" "$([[ -x $dest/claude-sessions ]] && echo 1)"
check "install: prints the binding for the chosen key" "1" "$(grep -c "bind-key g display-popup -E -w 90% -h 50% \"$dest/claude-sessions --popup\"" <<<"$out")"
"$root/install.sh" --uninstall --prefix "$dest" >/dev/null
check "uninstall: removes it" "gone" "$([[ -e $dest/claude-sessions ]] || echo gone)"

echo
if [[ $fails == 0 ]]; then echo "All tests passed."; else echo "$fails failed."; exit 1; fi
