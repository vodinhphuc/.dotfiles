#!/bin/bash
# Tests for .local/bin/work
#
# Runnable on its own:  bash scripts/tests/test_work_cli.sh
# Or as part of everything:  bash scripts/test_programs.sh
#
# Same approach as test_tmux_layout_cli.sh: a real tmux server on a private
# socket ($TMUX points at it), pane commands swapped for `echo`s, and
# WORK_NO_ATTACH=1 so nothing tries to attach a terminal.
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTFILES_DIR="$(cd "$TESTS_DIR/../.." && pwd)"
# shellcheck source=scripts/tests/lib/assertions.sh
source "$TESTS_DIR/lib/assertions.sh"
# shellcheck source=scripts/tests/lib/mocks.sh
source "$TESTS_DIR/lib/mocks.sh"

WORK="$DOTFILES_DIR/.local/bin/work"
LAYOUT="$DOTFILES_DIR/.local/bin/tmux-dev-layout"

if ! command -v tmux >/dev/null 2>&1; then
    echo "  SKIP: tmux not installed"
    finish_suite "work"
    exit 0
fi

SOCK="$TEST_DIR/tmux.sock"
export TMUX="$SOCK,0,0"
export WORK_NO_ATTACH=1
export SHELL=/bin/bash
unset TMUX_PANE
t() { tmux -S "$SOCK" "$@"; }
trap 't kill-server 2>/dev/null; rm -rf "$TEST_DIR"' EXIT

PROJECT="$TEST_DIR/my project"
mkdir -p "$PROJECT" "$TEST_DIR/elsewhere"

# Server carrying the real hook (pointed at the repo copy) and harmless commands,
# so the tests also prove `work` and the hook don't both build a layout.
cat > "$TEST_DIR/tmux.conf" <<EOF
set -g @dev_layout_editor 'echo EDITOR_RAN'
set -g @dev_layout_side 'echo SIDE_RAN'
set-hook -g session-created 'run-shell "$LAYOUT --auto #{pane_id}"'
EOF
t -f "$TEST_DIR/tmux.conf" new-session -d -s bootstrap -c "$TEST_DIR" sleep 300

panes() { t display-message -p -t "=$1:" '#{window_panes}'; }

echo ""
echo "=== work <name> <folder>: creates the session in the folder ==="
out="$(cd "$TEST_DIR/elsewhere" && "$WORK" proj "$PROJECT" 2>&1)"; code=$?
sleep 1
assert_equals "exits 0" "0" "$code"
assert_output_contains "reports creation" "created session 'proj'" "$out"
assert_equals "session exists" "0" "$(t has-session -t =proj 2>/dev/null; echo $?)"
assert_equals "exactly 3 panes (hook did not add a second layout)" "3" "$(panes proj)"
paths="$(t list-panes -t =proj -F '#{pane_current_path}' | sort -u)"
assert_equals "every pane is in the folder" "$PROJECT" "$paths"
first="$(t list-panes -t =proj -F '#{pane_left} #{pane_top} #{pane_id}' | sort -n | head -1 | cut -d' ' -f3)"
side="$(t list-panes -t =proj -F '#{pane_left} #{pane_id}' | sort -n | tail -1 | cut -d' ' -f2)"
assert_output_contains "editor command ran in top-left pane" "EDITOR_RAN" "$(t capture-pane -p -t "$first")"
assert_output_contains "side command ran in right pane" "SIDE_RAN" "$(t capture-pane -p -t "$side")"

echo ""
echo "=== work <name>: folder defaults to the current directory ==="
(cd "$TEST_DIR/elsewhere" && "$WORK" here >/dev/null 2>&1)
sleep 1
assert_equals "uses \$PWD" "$TEST_DIR/elsewhere" "$(t list-panes -t =here -F '#{pane_current_path}' | sort -u)"

echo ""
echo "=== work <existing>: reuses the session, does not re-split ==="
out="$("$WORK" proj "$TEST_DIR/elsewhere" 2>&1)"
assert_output_contains "says it already exists" "already exists" "$out"
assert_equals "still 3 panes" "3" "$(panes proj)"

echo ""
echo "=== work: exact name match (proj must not match projX) ==="
"$WORK" projX "$PROJECT" >/dev/null 2>&1
assert_equals "projX created separately" "0" "$(t has-session -t =projX 2>/dev/null; echo $?)"

echo ""
echo "=== work: '.' and ':' in names become '_' like tmux does ==="
"$WORK" "my.app:v2" "$PROJECT" >/dev/null 2>&1
assert_equals "session my_app_v2 exists" "0" "$(t has-session -t =my_app_v2 2>/dev/null; echo $?)"

echo ""
echo "=== work: @dev_layout off does not stop work's own layout ==="
t set -g @dev_layout off
"$WORK" forced "$PROJECT" >/dev/null 2>&1
sleep 1
assert_equals "3 panes even with auto-layout off" "3" "$(panes forced)"
t set -g @dev_layout on

echo ""
echo "=== work: rejects a missing folder ==="
out="$("$WORK" nope "$TEST_DIR/does-not-exist" 2>&1)"; code=$?
assert_equals "exit 1" "1" "$code"
assert_output_contains "names the folder" "not a directory" "$out"
assert_equals "no session created" "1" "$(t has-session -t =nope 2>/dev/null; echo $?)"

echo ""
echo "=== work: rejects extra arguments ==="
"$WORK" a b c >/dev/null 2>&1; code=$?
assert_equals "exit 2" "2" "$code"

echo ""
echo "=== work (no args): lists sessions ==="
out="$("$WORK" 2>&1)"
assert_output_contains "shows usage" "Usage: work" "$out"
assert_output_contains "lists proj" "proj" "$out"

finish_suite "work"
