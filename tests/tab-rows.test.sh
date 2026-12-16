#!/opt/homebrew/bin/bash
# Acceptance tests for the multi-row window list (tab-rows.conf + tab-rows.sh).
#
# Spec:
#   - every inactive tab is exactly 21 columns wide whatever its Claude icons
#     and window number: the name gets the room left, cut with "…" when long,
#     padded with spaces when short; the active tab shows the full name
#   - windows flow into as many status lines as needed (max 5), spread evenly
#     (tab counts per line differ by at most one); a session whose tabs fit
#     stays on a single line
#   - the first tab of every line starts in the same column, so tabs line up
#   - the split does not change when another window becomes active, and every
#     line still fits the terminal width whichever window is active, even when
#     a Claude status icon is added to a tab
#   - the split follows windows being added, closed and renamed (hooks)
#   - status-left/right sit on the first status line only; every tab stays
#     clickable (range=window) on every line
#
# Runs against an isolated tmux server (own socket, empty config plus
# tab-rows.conf) so the live server, the Claude status daemon and continuum
# saves are never touched.

set -u
export LC_ALL=en_US.UTF-8
unset TMUX

repo="$(cd "$(dirname "$0")/.." && pwd)"
socket="tab-rows-test-$$"
width=241
failures=0

socket_file=""

t() { tmux -u -L "$socket" "$@"; }
cleanup() {
  t kill-server 2>/dev/null
  if [[ -n $socket_file ]]; then
    rm -f "$socket_file"
  fi
}
trap cleanup EXIT

pass() { printf '  ok    %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; failures=$((failures + 1)); }
check() { # description, then a command that must succeed
  local description=$1; shift
  if "$@"; then pass "$description"; else fail "$description"; fi
}

relayout() { t run-shell "/opt/homebrew/bin/bash $repo/tab-rows.sh '#{socket_path}'"; }
status_lines() { t display -p -t "$1" '#{status}'; }
row_of() { t display -p -t "$1:$2" '#{?@tab_row,#{@tab_row},0}'; }
rows_snapshot() { t list-windows -t "$1" -F '#{window_index}=#{?@tab_row,#{@tab_row},0}' | tr '\n' ' '; }
# Rendered width of one status line, minus the two "<" ">" list markers.
line_width() { echo $(( $(t display -p -t "$1" "#{w:#{E:status-format[$2]}}") - 2 )); }
line_text() { t display -p -t "$1" "#{E:status-format[$2]}"; }

status_is() { [ "$(status_lines "$1")" = "$2" ]; }
several_lines() { [ "$(status_lines "$1")" != on ]; }
no_layout_running() { ! pgrep -f "tab-rows.sh .*$socket" >/dev/null; }
row_is() { [ "$(row_of "$1" "$2")" = "$3" ]; }

wait_for() { # timeout in tenths of a second, then a command that must succeed
  local tries=$1; shift
  while (( tries-- > 0 )); do
    "$@" && return 0
    sleep 0.1
  done
  return 1
}

# Every line fits the terminal with any window active.
all_lines_fit() {
  local session=$1 lines index line
  lines=$(status_lines "$session")
  [[ $lines == on ]] && lines=1
  for index in $(t list-windows -t "$session" -F '#{window_index}'); do
    t select-window -t "$session:$index"
    for (( line = 0; line < lines; line++ )); do
      if (( $(line_width "$session" "$line") > width )); then
        echo "    line $line overflows with window $index active: $(line_width "$session" "$line") > $width"
        return 1
      fi
    done
  done
}

# ---------------------------------------------------------------------------

t -f /dev/null new-session -d -s boot -x "$width" -y 50
socket_file=$(t display -p '#{socket_path}')
# Same window numbering as tmux.conf.
t set -g base-index 1
t set -g renumber-windows on
t source-file "$repo/tab-rows.conf"

new_session() { # name, then "icon|name" per window
  local session=$1 first=1 entry; shift
  for entry in "$@"; do
    if (( first )); then
      t new-session -d -s "$session" -x "$width" -y 50 -n "${entry#*|}"
      first=0
    else
      t new-window -d -t "$session:" -n "${entry#*|}"
    fi
    if [[ -n ${entry%%|*} ]]; then
      t set -w -t "$session:{end}" @cc_status "${entry%%|*}"
    fi
  done
}

new_session small \
  '|development-ai-research' '|hkbar' '|hkfactory-ustava' '|on-idle' \
  '|antrophic-certificate' '|2.1.332'

new_session busy \
  '🔄⏳⏳⏳|NOC-1206 Velín' '🟠|EM3-1737 transient step repeat' \
  '⏳|EM3-1824 prediction first load' '🟠🟠|EM3-1070 power state tariff precedence' \
  '🟠⏳|EM3-1747 gauge last readings endpoint' '⏳|EM3-1748 last reading column deferred' \
  '🟠|EM3-119 Building Core CRUD & Listing' '🟠|EM3-1663 building migration resync' \
  '🟠|EM3-1665 figures recalc timeout' '🔄|EM3-1664 building detail uat fixes' \
  '🟠|EM3-1666 client managed sectors' '🟠✅|EM3-1667 backdated parameter versions' \
  '🟠|EM3-1668 building list consumption sort' '✅|toggl-day' \
  '🟠|EM3-1628 chart export cost baseline' '🟠|EM3-1630 specific values table' \
  '🟠|EM3-1673 audit unit flow labels' '🟠|EM3-990 invoice tolerance' \
  '🟠|epic-run claude pres shell' '🔄|EM3-1769 number input' \
  '🟠🟠|EM3-1768 tolerance followup' '🟠|EM3-1631 year comparison table' \
  '🟠|EM3-1745 nightly red on main' '🔄✅|chore code-review delta' \
  '⏳🔄|CR' '🔄|toggl-day'

relayout

echo "labels"
inactive_widths() { t list-windows -t "$1" -F '#{w:#{T:window-status-format}}' | sort -u | tr '\n' ' '; }
check "every inactive tab is 21 columns wide, 0-4 icons, 1-2 digit numbers  ($(inactive_widths busy))" \
  [ "$(inactive_widths busy)" = "21 " ]
check "every inactive tab without icons is 21 columns wide  ($(inactive_widths small))" \
  [ "$(inactive_widths small)" = "21 " ]
label=$(t display -p -t busy:2 '#{T:window-status-format}')
check "a long name fills the room left and ends with …  ($label)" \
  grep -q ' 2:EM3-1737 tran… $' <<<"$label"
label=$(t display -p -t busy:14 '#{T:window-status-format}')
check "a short name is padded with spaces  ($label)" \
  grep -qE ' 14:toggl-day {2,}$' <<<"$label"
label=$(t display -p -t busy:2 '#{T:window-status-current-format}')
check "active tab shows the full name  ($label)" \
  grep -q ' 2:EM3-1737 transient step repeat $' <<<"$label"

echo "few windows"
check "6 short windows keep a single status line" [ "$(status_lines small)" = on ]
check "all of them are on line 0" [ "$(rows_snapshot small)" = "1=0 2=0 3=0 4=0 5=0 6=0 " ]

echo "26 windows (em3-like)"
check "26 windows need 4 status lines  (got $(status_lines busy))" [ "$(status_lines busy)" = 4 ]
rows_in_order() {
  local previous=0 index row
  for index in $(t list-windows -t busy -F '#{window_index}'); do
    row=$(row_of busy "$index")
    (( row < previous || row > previous + 1 )) && return 1
    previous=$row
  done
  (( previous == 3 ))
}
check "windows fill lines 0..3 in index order  ($(rows_snapshot busy))" rows_in_order
line_counts() { t list-windows -t "$1" -F '#{?@tab_row,#{@tab_row},0}' | sort -n | uniq -c | awk '{print $1}' | tr '\n' ' '; }
spread_evenly() {
  local counts
  read -ra counts <<<"$(line_counts "$1")"
  local smallest=${counts[0]} largest=${counts[0]} count
  for count in "${counts[@]}"; do
    (( count < smallest )) && smallest=$count
    (( count > largest )) && largest=$count
  done
  (( largest - smallest <= 1 ))
}
check "lines hold the same number of tabs, ±1  ($(line_counts busy))" spread_evenly busy
first_tab_column() { # text before the first tab of a line is ASCII once styles are stripped
  local text
  text=$(line_text busy "$1")
  text=${text%%'#[range=window|'*}
  text=$(sed -E 's/#\[[^]]*\]//g' <<<"$text")
  echo "${#text}"
}
first_tab_columns() { local line; for line in 0 1 2 3; do printf '%s ' "$(first_tab_column "$line")"; done; }
check "the first tab of every line starts in the same column  ($(first_tab_columns))" \
  [ "$(first_tab_columns | tr ' ' '\n' | sort -u | grep -c .)" = 1 ]
check "every line fits the terminal whichever window is active" all_lines_fit busy

each_window_on_its_line() {
  local index row name line text
  for index in $(t list-windows -t busy -F '#{window_index}'); do
    row=$(row_of busy "$index")
    name=$(t display -p -t "busy:$index" '#{=5:window_name}')
    for line in 0 1 2 3; do
      text=$(line_text busy "$line")
      if [[ $line == "$row" ]]; then
        [[ $text == *" $index:$name"* ]] || { echo "    window $index missing on line $line"; return 1; }
        [[ $text == *"range=window|$index "* ]] || { echo "    window $index not clickable on line $line"; return 1; }
      else
        [[ $text != *" $index:$name"* ]] || { echo "    window $index also on line $line"; return 1; }
      fi
    done
  done
}
check "each window is drawn (and clickable) on its own line only" each_window_on_its_line
check "session name is on line 0" grep -q '\[busy\]' <<<"$(line_text busy 0)"
lacks() { ! grep -q "$1" <<<"$2"; }
check "session name is not on line 1" lacks '\[busy\]' "$(line_text busy 1)"

before=$(rows_snapshot busy)
t select-window -t busy:4
relayout
check "switching windows keeps the split" [ "$(rows_snapshot busy)" = "$before" ]
check "switching windows keeps 4 lines" [ "$(status_lines busy)" = 4 ]

for index in 1 9 16 23; do
  t set -w -t "busy:$index" @cc_status "$(t show -wv -t "busy:$index" @cc_status)🔄"
done
check "a new Claude icon on a tab of each line still fits without a relayout" all_lines_fit busy
check "a new Claude icon keeps inactive tabs 21 columns wide  ($(inactive_widths busy))" \
  [ "$(inactive_widths busy)" = "21 " ]

t set -wu -t busy:5 @tab_row
check "a window without a row yet is drawn on line 0" grep -q ' 5:EM3-1' <<<"$(line_text busy 0)"
relayout

echo "other sessions"
before=$(rows_snapshot busy)
before_status=$(status_lines busy)
for index in $(t list-windows -t busy -F '#{window_index}'); do
  t set -wu -t "busy:$index" @cc_status
done
new_session other '|a'
for index in $(seq 1 20); do
  t new-window -d -t other: -n "EM3-$index some quite long ticket name"
done
wait_for 50 status_is other 2
t rename-window -t other:1 "renamed"
sleep 1
check "windows changing in another session leave this split alone  ($(rows_snapshot busy))" \
  [ "$(rows_snapshot busy)" = "$before" ]
check "windows changing in another session leave this line count alone" \
  [ "$(status_lines busy)" = "$before_status" ]

echo "hooks"
new_session grow '|one' '|two' '|three'
# A newer session, so tmux's fallback session in hooks is not `grow`.
new_session later '|x'
wait_for 30 status_is grow on
for index in $(seq 1 20); do
  t new-window -d -t grow: -n "EM3-$index some quite long ticket name"
done
check "adding windows adds a status line by itself" wait_for 50 several_lines grow
wait_for 100 no_layout_running
t new-window -d -t later: -n y
wait_for 100 no_layout_running
for index in $(seq 1 20); do
  t kill-window -t grow:{end}
done
check "closing windows drops back to one line by itself" wait_for 50 status_is grow on
for index in $(seq 1 6); do
  t new-window -d -t grow: -n "w$index"
done
wait_for 50 no_layout_running
check "nine tabs fit one line" status_is grow on
# A much longer full name needs more room for the active tab on every line.
t rename-window -t grow:4 "EM3-4 a very long ticket name that takes most of a status line"
check "renaming a window to a much longer name adds a status line by itself" \
  wait_for 50 several_lines grow

echo
if (( failures )); then
  echo "$failures failed"
  exit 1
fi
echo "all passed"
