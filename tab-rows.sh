#!/opt/homebrew/bin/bash
# Splits every session's window list over as few status lines as it needs
# (tmux draws at most 5) and spreads the tabs evenly over them, so lines of
# equal-width tabs end in the same column. Per window it sets @tab_row (the
# line the tab is drawn on) and @tab_row_end (last tab on its line, drawn
# without a trailing separator); per session it sets the `status` line count.
# tab-rows.conf draws the lines from these options and runs this script on
# window/client changes.
#
# The split never depends on which window is active: every line keeps room for
# the widest active-tab expansion plus a couple of Claude status icons, so
# switching windows or an icon change never moves tabs or resizes panes.
#
# Hooks lay out only their own session, so a session's tabs move (and its
# panes resize) only when its own windows or its terminal change, never
# because of icons that happened to be showing during another session's event.
#
# $1 = socket path of the tmux server (hooks pass #{socket_path})
# $2 = session id to lay out; every session when empty (config load)

set -u

# tmux runs hooks with a minimal PATH that may put the system tools first.
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

socket=${1:-${TMUX%%,*}}
only_session=${2:-}
max_lines=5
icon_room=4

tm() { tmux -S "$socket" "$@"; }

session_width() {
  local session=$1 narrowest=0 width
  for width in $(tm list-clients -t "$session" -F '#{client_width}'); do
    if (( narrowest == 0 || width < narrowest )); then
      narrowest=$width
    fi
  done
  if (( narrowest == 0 )); then
    narrowest=$(tm display -p -t "$session" '#{window_width}')
  fi
  echo "$narrowest"
}

# Is line `line` too full for the next tab (width `tab`)?
line_full() {
  if (( placed >= share )); then
    return 0
  fi
  (( used + tab > capacity[line] ))
}

# Puts the tabs on lines in window order, at most `share` tabs per line, where
# share spreads the tabs not placed yet evenly over the lines left out of
# `lines`; spread_tabs 1 just fills every line as far as its width allows.
# Reads ids, tab_widths and capacity; sets new_row, new_end and lines_used.
spread_tabs() {
  local lines=$1 line=0 used=0 placed=0 share i tab lines_left
  share=${#ids[@]}
  if (( lines > 1 )); then
    share=$(( (${#ids[@]} + lines - 1) / lines ))
  fi
  for i in "${!ids[@]}"; do
    tab=${tab_widths[i]}
    if (( placed > 0 && line < max_lines - 1 )) && line_full; then
      new_end[i-1]=1
      line=$(( line + 1 ))
      lines_left=$(( lines - line ))
      if (( lines_left < 1 )); then
        lines_left=1
      fi
      share=$(( (${#ids[@]} - i + lines_left - 1) / lines_left ))
      used=0
      placed=0
    fi
    used=$(( used + tab ))
    placed=$(( placed + 1 ))
    new_row[i]=$line
    new_end[i]=0
  done
  new_end[${#ids[@]}-1]=1
  lines_used=$(( line + 1 ))
}

layout_session() {
  local session=$1
  local width left right separator current_status
  read -r left right separator current_status < <(tm display -p -t "$session" \
    '#{status-left-length} #{status-right-length} #{w:#{E:window-status-separator}} #{status}')
  width=$(session_width "$session")

  local -a ids inactive active old_row old_end
  local id tab_width full_width row end
  while read -r id tab_width full_width row end; do
    ids+=("$id")
    inactive+=("$tab_width")
    active+=("$full_width")
    old_row+=("$row")
    old_end+=("$end")
  done < <(tm list-windows -t "$session" -F \
    '#{window_id} #{w:#{T:window-status-format}} #{w:#{T:window-status-current-format}} #{?@tab_row,#{@tab_row},0} #{?@tab_row_end,1,0}')
  (( ${#ids[@]} == 0 )) && return

  local expansion=0 i
  for i in "${!ids[@]}"; do
    if (( active[i] - inactive[i] > expansion )); then
      expansion=$(( active[i] - inactive[i] ))
    fi
  done
  local room=$(( expansion + icon_room ))
  local -a tab_widths capacity
  for i in "${!ids[@]}"; do
    tab_widths[i]=$(( inactive[i] + separator ))
  done
  # Line 0 holds status-left/right; the other lines are indented by
  # status-left-length so their tabs line up under line 0's.
  capacity[0]=$(( width - left - right - room ))
  for (( i = 1; i < max_lines; i++ )); do
    capacity[i]=$(( width - left - room ))
  done

  local -a new_row new_end
  local lines_used lines
  spread_tabs 1
  lines=$lines_used
  spread_tabs "$lines"
  while (( lines_used > lines && lines < max_lines )); do
    lines=$(( lines + 1 ))
    spread_tabs "$lines"
  done

  local -a commands=()
  for i in "${!ids[@]}"; do
    if [[ ${new_row[i]} != "${old_row[i]}" ]]; then
      commands+=(set -w -t "${ids[i]}" @tab_row "${new_row[i]}" ';')
    fi
    if [[ ${new_end[i]} != "${old_end[i]}" ]]; then
      if (( new_end[i] )); then
        commands+=(set -w -t "${ids[i]}" @tab_row_end 1 ';')
      else
        commands+=(set -wu -t "${ids[i]}" @tab_row_end ';')
      fi
    fi
  done

  local wanted_status=$lines_used
  if (( wanted_status == 1 )); then
    wanted_status=on
  fi
  if [[ $wanted_status != "$current_status" ]]; then
    if [[ $wanted_status == on ]]; then
      commands+=(set -u -t "$session" status ';')
    else
      commands+=(set -t "$session" status "$wanted_status" ';')
    fi
  fi

  if (( ${#commands[@]} > 0 )); then
    unset 'commands[-1]'
    tm "${commands[@]}"
  fi
}

# Runs triggered by a burst of hooks take turns; each reads the windows only
# once it holds the lock, so the last one always lays out the final state.
tm wait-for -L tab-rows
trap 'tm wait-for -U tab-rows' EXIT

sessions=$only_session
if [[ -z $sessions ]]; then
  sessions=$(tm list-sessions -F '#{session_id}')
fi
for session in $sessions; do
  if tm has-session -t "$session" 2>/dev/null; then
    layout_session "$session"
  fi
done
