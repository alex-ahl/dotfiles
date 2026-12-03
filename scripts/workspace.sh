#!/usr/bin/env bash
# Ghostty + tmux workspace launcher.
#
# Opens one Ghostty window attached to a tmux session named after the current
# workspace (macOS; elsewhere attaches in the current terminal), with windows:
# shell, shell, dev, ai-1, ai-2, trek. The ai-* windows
# auto-run the configured agent (see scripts/lib/agent.sh; default claude, one
# per CLAUDE_CONFIG_DIR).
#
# Setup:
#   1. brew install --cask ghostty
#   2. brew install tmux
#   3. (optional) alias wsg=~/.scripts/workspace.sh
#   4. From inside a worktree (or any folder), run: wsg
#
# Reset:  wsg --reset    (kills the tmux session for this workspace)

set -Eeuo pipefail

. "$(dirname "$0")/lib/agent.sh"
. "$(dirname "$0")/lib/session-name.sh"

WS="$(ws_name "$PWD")"
SESSION="$(session_name "$PWD")"

TMUX_CONF="$HOME/.config/tmux/tmux.conf"
GHOSTTY_CFG="$HOME/.config/ghostty/base.conf"
SOCKET=wsg

tm() { tmux -L "$SOCKET" -f "$TMUX_CONF" "$@"; }

if [ "${1-}" = "--reset" ]; then
  tm kill-session -t "$SESSION" 2>/dev/null || true
  echo "killed tmux session: $SESSION" >&2
  exit 0
fi

if [ -n "${1-}" ]; then
  echo "Usage: $(basename "$0") [--reset]" >&2
  exit 1
fi

if ! tm has-session -t "$SESSION" 2>/dev/null; then
  tm new-session -d -s "$SESSION" -n shell -c "$PWD"
  tm set-option -t "$SESSION" @workspace "$WS"
  # Launch context for agent-relaunch.sh — see wt-session.sh for why.
  tm set-option -t "$SESSION" @wsg_agent  "$WSG_AGENT"
  # Resolve the default here so the stamp and agent_launch_cmd below agree;
  # reading it separately in each place let a cold pane launch unfiltered.
  WSG_EGRESS="${WSG_EGRESS:-1}"; export WSG_EGRESS
  tm set-option -t "$SESSION" @wsg_egress "$WSG_EGRESS"
  # Two shells: one to work in, one to leave a long-running command in.
  tm new-window  -t "$SESSION:" -n shell -c "$PWD"
  tm new-window  -t "$SESSION:" -n dev -c "$PWD" \
    "zsh -ic 'nvim; exec zsh'"
  for w in $(agent_windows); do
    inner="$(agent_launch_cmd "$w" "")"
    tm new-window  -t "$SESSION:" -n "$w" -c "$PWD" "zsh -ic '$inner; exec zsh'"
  done
  tm new-window  -t "$SESSION:" -n trek -c "$PWD" "zsh -ic 'trek; exec zsh'"
  # Temporary: the dev build, alongside the released trek.
  tm new-window  -t "$SESSION:" -n trek-dev -c "$PWD" \
    "zsh -ic 'trek-dev; exec zsh'"
  # `:^` (first window), not `:shell` — two windows share that name now, and a
  # duplicate name is unresolvable as a tmux target.
  tm select-window -t "$SESSION:^"
fi

# If already inside the wsg tmux server, switch in place — no new window.
if [ -n "${TMUX-}" ] && \
   [ "$(tmux display-message -p '#{socket_path}' 2>/dev/null)" = \
     "$(tmux -L "$SOCKET" display-message -p '#{socket_path}' 2>/dev/null)" ]; then
  exec tmux switch-client -t "$SESSION"
fi

# Off macOS there may be no GUI, so attach in this terminal. Unset TMUX: inside
# another tmux server, attach otherwise refuses to nest.
if [ "$(uname -s)" != Darwin ]; then
  unset TMUX
  exec tmux -L "$SOCKET" -f "$TMUX_CONF" attach -t "$SESSION"
fi

# Ghostty's --command word-splits on spaces and the resulting login/bash
# wrap mangles multi-arg commands. Pass a single-path wrapper instead.
WRAPPER="${TMPDIR:-/tmp}/wsg-attach-$SESSION.sh"
cat >"$WRAPPER" <<EOF
#!/usr/bin/env bash
exec /opt/homebrew/bin/tmux -L $SOCKET -f $TMUX_CONF attach -t $SESSION
EOF
chmod +x "$WRAPPER"

open -na Ghostty --args \
  --config-file="$GHOSTTY_CFG" \
  --title="$WS" \
  --working-directory="$PWD" \
  --command="direct:$WRAPPER"
