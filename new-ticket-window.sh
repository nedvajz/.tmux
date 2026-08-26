#!/opt/homebrew/bin/bash
# Postaví ticket template: vlevo claude (pojmenovaná session), vpravo shell
# ve složce projektu. Jméno okna i claude session = slug.
# Voláno z `prefix + n` / `prefix + N` (tmux keybindy) nebo shell funkce `tt`.
#
# Argumenty:
#   $1 = syrový vstup z promptu, např. "em3-26 auth"
#   $2 = startovní cesta (složka projektu); fallback na $PWD
#   $3 = režim: "new" (výchozí) = nové okno, "here" = přestav aktuální okno
#   $4 = pane_id aktivního pane (jen pro režim "here")
#
# Claude session se pojmenuje přes `--name` (display name v pickeru i titulku),
# takže není potřeba dodatečný `/rename` ani čekání na start claude.
#
# Když už session se stejným jménem v tomto projektu existuje (okno bylo zavřeno,
# transcript ale zůstal), naváže se na ni přes `--resume`. Nový claude vzniká
# jen když se nic nenajde.

set -u

raw="${1:-}"
start_path="${2:-$PWD}"
mode="${3:-new}"
pane="${4:-}"

# Slug: ořež okraje, vnitřní mezery → jedna pomlčka ("em3-26 auth" → "em3-26-auth").
slug="$(printf '%s' "$raw" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//; s/[[:space:]]+/-/g')"

# Prázdný vstup → nedělej nic (žádná bezejmenná okna).
[[ -z "$slug" ]] && exit 0

# SessionId živých claude procesů. Resumovat běžící session nejde – dva procesy
# by psaly do jednoho transcriptu. Soubor je pojmenovaný pidem, ale zůstává i po
# pádu procesu, proto se pid ověřuje přes `kill -0`.
# Soubory nekončí novým řádkem, proto se id vypisuje přes printf – sed by je
# jinak slepil do jedné dlouhé řádky.
running_session_ids() {
  local f pid sid
  for f in "$HOME"/.claude/sessions/*.json; do
    [[ -e "$f" ]] || continue
    pid="${f##*/}"
    pid="${pid%.json}"
    kill -0 "$pid" 2>/dev/null || continue
    sid="$(sed -n 's/.*"sessionId":"\([^"]*\)".*/\1/p' "$f")"
    [[ -n "$sid" ]] && printf '%s\n' "$sid"
  done
}

# Nejnovější uzavřená session pojmenovaná jako slug, hledaná v transcriptech
# projektu. Claude ukládá jméno z `--name` jako řádek {"type":"agent-name",...}
# a adresář projektu odvozuje z cwd nahrazením nealfanumerických znaků pomlčkou.
find_resumable_session() {
  local dir sid busy f
  dir="$HOME/.claude/projects/$(printf '%s' "$start_path" | sed 's/[^a-zA-Z0-9]/-/g')"
  [[ -d "$dir" ]] || return 1

  busy="$(running_session_ids)"
  while IFS= read -r f; do
    grep -qiF "\"agentName\":\"$slug\"" "$f" || continue
    sid="${f##*/}"
    sid="${sid%.jsonl}"
    grep -qxF "$sid" <<<"$busy" && continue
    printf '%s' "$sid"
    return 0
  done < <(ls -t "$dir"/*.jsonl 2>/dev/null)
  return 1
}

if resume_id="$(find_resumable_session)"; then
  claude_cmd="claude --resume \"$resume_id\" --name \"$slug\""
else
  claude_cmd="claude --name \"$slug\""
fi

if [[ "$mode" == "here" ]]; then
  # Aktuální okno: claude poběží v tomhle pane, takže v něm musí být volný shell –
  # jinak by send-keys jen naťukal text do běžícího programu.
  [[ -z "$pane" ]] && pane="$(tmux display-message -p '#{pane_id}')"
  running="$(tmux display-message -p -t "$pane" '#{pane_current_command}')"
  case "$running" in
    bash | -bash | zsh | -zsh | sh | fish) ;;
    *)
      tmux display-message "V panelu běží '$running' – template potřebuje volný shell."
      exit 1
      ;;
  esac

  win="$(tmux display-message -p -t "$pane" '#{window_id}')"
  tmux rename-window -t "$win" "$slug"
  tmux send-keys -t "$pane" "$claude_cmd" Enter
  # Shell vpravo jen u jednopanelového okna – hotové rozdělení nerozbíjíme.
  if [[ "$(tmux display-message -p -t "$win" '#{window_panes}')" == "1" ]]; then
    tmux split-window -h -t "$pane" -c "$start_path"
    tmux select-pane -t "$pane"
  fi
  exit 0
fi

# Nové okno (levý pane = shell), spusť v něm claude, pak odděl pravý pane.
win="$(tmux new-window -P -F '#{window_id}' -c "$start_path" -n "$slug")"
tmux send-keys -t "$win" "$claude_cmd" Enter
tmux split-window -h -t "$win" -c "$start_path"
tmux select-pane -t "$win" -L
