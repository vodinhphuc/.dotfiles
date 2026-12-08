#!/bin/bash
# Tests for .local/bin/tmux-dev-layout
#
# Runnable on its own:  bash scripts/tests/test_tmux_layout_cli.sh
# Or as part of everything:  bash scripts/test_programs.sh
#
# Drives a real tmux server on a private socket (no network, no root). Pointing
# $TMUX at that socket makes every `tmux` call inside the script talk to it, so
# the user's own sessions are never touched. The pane commands are swapped for
# harmless `echo`s so nothing launches nvim or claude.
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTFILES_DIR="$(cd "$TESTS_DIR/../.." && pwd)"
# shellcheck source=scripts/tests/lib/assertions.sh
source "$TESTS_DIR/lib/assertions.sh"
# shellcheck source=scripts/tests/lib/mocks.sh
source "$TESTS_DIR/lib/mocks.sh"

LAYOUT="$DOTFILES_DIR/.local/bin/tmux-dev-layout"

if ! command -v tmux >/dev/null 2>&1; then
    echo "  SKIP: tmux not installed"
    finish_suite "tmux-dev-layout"
    exit 0
fi

SOCK="$TEST_DIR/tmux.sock"
export TMUX="$SOCK,0,0"
unset TMUX_PANE
t() { tmux -S "$SOCK" "$@"; }
trap 't kill-server 2>/dev/null; rm -rf "$TEST_DIR"' EXIT

# new_session <name> [command...]: detached 200x50 session with harmless pane commands
new_session() {
    local name="$1"; shift
    t -f /dev/null new-session -d -s "$name" -x 200 -y 50 -c "$TEST_DIR" "$@"
    t set -g @dev_layout_editor 'echo EDITOR_RAN'
    t set -g @dev_layout_side 'echo SIDE_RAN'
}
panes() { t display-message -p -t "$1" '#{window_panes}'; }

echo ""
echo "=== tmux-dev-layout: builds editor / terminal / side panes ==="
new_session dev
pane="$(t list-panes -t dev -F '#{pane_id}' | head -1)"
sleep 0.3
"$LAYOUT" "$pane"
assert_equals "window has 3 panes" "3" "$(panes dev)"
# pane geometry: left,top,width,height per pane, sorted by position
geo="$(t list-panes -t dev -F '#{pane_left} #{pane_top} #{pane_width} #{pane_height} #{pane_id}' | sort -n -k1,1 -k2,2)"
editor_line="$(sed -n 1p <<<"$geo")"; term_line="$(sed -n 2p <<<"$geo")"; side_line="$(sed -n 3p <<<"$geo")"
read -r _ e_top e_w e_h e_id <<<"$editor_line"
read -r t_left t_top t_w t_h _ <<<"$term_line"
read -r s_left s_top _ s_h s_id <<<"$side_line"
assert_equals "editor is the original pane (top-left)" "$pane" "$e_id"
assert_equals "editor starts at the top" "0" "$e_top"
assert_equals "terminal sits under the editor" "0" "$t_left"
assert_equals "terminal is as wide as the editor" "$e_w" "$t_w"
assert_equals "terminal is below the editor" "1" "$([ "$t_top" -gt "$e_top" ] && echo 1 || echo 0)"
assert_equals "editor is taller than the terminal" "1" "$([ "$e_h" -gt "$t_h" ] && echo 1 || echo 0)"
assert_equals "side pane is on the right" "1" "$([ "$s_left" -gt "$e_w" ] && echo 1 || echo 0)"
assert_equals "side pane spans the full height" "50" "$((s_top + s_h))"
assert_equals "focus is on the editor" "$pane" "$(t display-message -p -t dev '#{pane_id}')"
sleep 0.5
assert_output_contains "editor command typed into editor pane" "EDITOR_RAN" "$(t capture-pane -p -t "$e_id")"
assert_output_contains "side command typed into side pane" "SIDE_RAN" "$(t capture-pane -p -t "$s_id")"

echo ""
echo "=== tmux-dev-layout --auto: skips a window that is already split ==="
"$LAYOUT" --auto "$pane"
assert_equals "still 3 panes" "3" "$(panes dev)"

echo ""
echo "=== tmux-dev-layout --auto: skips a session started with its own command ==="
new_session busy sleep 30
"$LAYOUT" --auto "$(t list-panes -t busy -F '#{pane_id}' | head -1)"
assert_equals "sleep session left as 1 pane" "1" "$(panes busy)"

echo ""
echo "=== tmux-dev-layout --auto: honours @dev_layout off ==="
new_session off
t set -g @dev_layout off
"$LAYOUT" --auto "$(t list-panes -t off -F '#{pane_id}' | head -1)"
assert_equals "@dev_layout off leaves 1 pane" "1" "$(panes off)"
t set -g @dev_layout on

echo ""
echo "=== tmux-dev-layout --auto: applies to a fresh shell session ==="
new_session fresh
"$LAYOUT" --auto "$(t list-panes -t fresh -F '#{pane_id}' | head -1)"
assert_equals "fresh session gets 3 panes" "3" "$(panes fresh)"

echo ""
echo "=== tmux-dev-layout: errors without a target outside tmux ==="
out="$(env -u TMUX_PANE "$LAYOUT" 2>&1)"; code=$?
assert_equals "exit 1 without target" "1" "$code"
assert_output_contains "explains why" "not inside tmux" "$out"

echo ""
echo "=== .tmux.conf wires the hook and key binding ==="
assert_file_contains "session-created hook runs --auto" "$DOTFILES_DIR/.tmux.conf" "tmux-dev-layout --auto #{pane_id}"
assert_file_contains "prefix + W applies the layout" "$DOTFILES_DIR/.tmux.conf" "bind 'W' run-shell"

echo ""
echo "=== session-created hook: lays out new plain sessions, not command sessions ==="
# Fresh server whose config carries the same hook, pointed at the repo copy of
# the script. This catches timing problems the direct calls above cannot: the
# hook fires before the pane's shell has exec'd.
t kill-server 2>/dev/null
cat > "$TEST_DIR/hook.conf" <<EOF
set -g @dev_layout_editor 'echo EDITOR_RAN'
set -g @dev_layout_side 'echo SIDE_RAN'
set-hook -g session-created 'run-shell "$LAYOUT --auto #{pane_id}"'
EOF
t -f "$TEST_DIR/hook.conf" new-session -d -s hooked -x 200 -y 50 -c "$TEST_DIR"
t new-session -d -s hookcmd -x 200 -y 50 sleep 30
sleep 1
assert_equals "hook: plain session gets 3 panes" "3" "$(panes hooked)"
assert_equals "hook: session with its own command keeps 1 pane" "1" "$(panes hookcmd)"

finish_suite "tmux-dev-layout"
