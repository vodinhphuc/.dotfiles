#!/bin/bash
# Tests for scripts/programs/custome_zsh.sh
#
# Runnable on its own:  bash scripts/tests/test_custome_zsh.sh
# Or as part of everything:  bash scripts/test_programs.sh
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTFILES_DIR="$(cd "$TESTS_DIR/../.." && pwd)"
# shellcheck source=scripts/tests/lib/assertions.sh
source "$TESTS_DIR/lib/assertions.sh"
# shellcheck source=scripts/tests/lib/mocks.sh
source "$TESTS_DIR/lib/mocks.sh"

# assert_test <desc> <test(1) args...>: PASS when `[ args ]` is true.
assert_test() {
    local desc="$1"; shift
    local rc=0
    [ "$@" ] || rc=1
    assert_exit_zero "$desc" "$rc"
}

# --- custome_zsh.sh: skips all components when already present ---
echo ""
echo "=== custome_zsh.sh: skip all components when already installed ==="
MOCK_HOME="$TEST_DIR/home_zsh"
mkdir -p "$MOCK_HOME/.oh-my-zsh/custom/themes/powerlevel10k"
mkdir -p "$MOCK_HOME/.oh-my-zsh/custom/plugins/conda-zsh-completion"
touch "$MOCK_HOME/.antigen.zsh"
output=$(HOME="$MOCK_HOME" bash "$DOTFILES_DIR/scripts/programs/custome_zsh.sh" 2>&1)
code=$?
assert_exit_zero "custome_zsh.sh exits 0 when all components installed" "$code"
assert_output_contains "custome_zsh.sh prints 'Already installed' for oh-my-zsh" "Already installed: oh-my-zsh" "$output"
assert_output_contains "custome_zsh.sh prints 'Already installed' for antigen" "Already installed: ~/.antigen.zsh" "$output"
assert_output_contains "custome_zsh.sh prints 'Already installed' for powerlevel10k" "Already installed: powerlevel10k" "$output"
assert_output_contains "custome_zsh.sh prints 'Already installed' for conda-zsh-completion" "Already installed: conda-zsh-completion" "$output"

echo ""
echo "=== custome_zsh.sh: oh-my-zsh installer must keep the stowed .zshrc ==="
assert_file_contains "oh-my-zsh installer runs with KEEP_ZSHRC=yes" \
    "$DOTFILES_DIR/scripts/programs/custome_zsh.sh" "KEEP_ZSHRC=yes sh -c"

echo ""
echo "=== custome_zsh.sh: restores a .zshrc symlink the installer moved aside ==="
MOCK_HOME="$TEST_DIR/home_zsh_swapped"
mkdir -p "$MOCK_HOME/.oh-my-zsh/custom/themes/powerlevel10k" \
         "$MOCK_HOME/.oh-my-zsh/custom/plugins/conda-zsh-completion"
touch "$MOCK_HOME/.antigen.zsh"
echo "# stowed" > "$TEST_DIR/stowed_zshrc"
ln -s "$TEST_DIR/stowed_zshrc" "$MOCK_HOME/.zshrc.pre-oh-my-zsh"
echo 'ZSH_THEME="robbyrussell"' > "$MOCK_HOME/.zshrc"
HOME="$MOCK_HOME" bash "$DOTFILES_DIR/scripts/programs/custome_zsh.sh" >/dev/null 2>&1
assert_test ".zshrc is a symlink again" -L "$MOCK_HOME/.zshrc"
assert_test ".zshrc.pre-oh-my-zsh is gone" ! -e "$MOCK_HOME/.zshrc.pre-oh-my-zsh"

echo ""
echo "=== custome_zsh.sh: leaves a regular .zshrc alone when there is no moved symlink ==="
rm -f "$MOCK_HOME/.zshrc"
echo 'user content' > "$MOCK_HOME/.zshrc"
HOME="$MOCK_HOME" bash "$DOTFILES_DIR/scripts/programs/custome_zsh.sh" >/dev/null 2>&1
assert_output_contains "regular .zshrc untouched" "user content" "$(cat "$MOCK_HOME/.zshrc")"

echo ""
echo "=== custome_zsh.sh: removes an antigen oh-my-zsh bundle that was never cloned ==="
OMZ_BUNDLE="$MOCK_HOME/.antigen/bundles/robbyrussell/oh-my-zsh"
mkdir -p "$OMZ_BUNDLE/cache/completions"
touch "$MOCK_HOME/.antigen/init.zsh"
HOME="$MOCK_HOME" bash "$DOTFILES_DIR/scripts/programs/custome_zsh.sh" >/dev/null 2>&1
assert_test "empty bundle dir removed" ! -e "$OMZ_BUNDLE"
assert_test "antigen cache cleared" ! -e "$MOCK_HOME/.antigen/init.zsh"

echo ""
echo "=== custome_zsh.sh: keeps a real antigen oh-my-zsh clone ==="
mkdir -p "$OMZ_BUNDLE"
touch "$OMZ_BUNDLE/oh-my-zsh.sh" "$MOCK_HOME/.antigen/init.zsh"
HOME="$MOCK_HOME" bash "$DOTFILES_DIR/scripts/programs/custome_zsh.sh" >/dev/null 2>&1
assert_test "cloned bundle kept" -f "$OMZ_BUNDLE/oh-my-zsh.sh"
assert_test "antigen cache kept" -f "$MOCK_HOME/.antigen/init.zsh"
assert_test "script no longer creates the bundle cache dir" ! -e "$OMZ_BUNDLE/cache"

finish_suite "custome_zsh.sh"
