#!/bin/bash
# Tests for scripts/programs/go.sh
#
# Runnable on its own:  bash scripts/tests/test_go.sh
# Or as part of everything:  bash scripts/test_programs.sh
#
# No network, no root: a fake Go release tarball and its .sha256 are served
# from disk via file:// URLs (GO_DL_BASE / GO_VERSION_URL), sudo is a
# pass-through mock, and GO_ROOT points into the test dir. PATH is limited to
# $BIN_DIR plus a folder of links to the few real tools the script needs, so a
# real `go` installed on the machine cannot leak into the results.
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTFILES_DIR="$(cd "$TESTS_DIR/../.." && pwd)"
# shellcheck source=scripts/tests/lib/assertions.sh
source "$TESTS_DIR/lib/assertions.sh"
# shellcheck source=scripts/tests/lib/mocks.sh
source "$TESTS_DIR/lib/mocks.sh"

GO_SH="$DOTFILES_DIR/scripts/programs/go.sh"

TOOLS_DIR="$TEST_DIR/tools"
mkdir -p "$TOOLS_DIR"
for tool in bash curl tar gzip sha256sum awk head basename dirname mktemp rm mkdir uname cat; do
    ln -s "$(command -v "$tool")" "$TOOLS_DIR/$tool"
done
mock_sudo
SAFE_PATH="$BIN_DIR:$TOOLS_DIR"

# A release tarball shaped like go.dev's: a top-level go/ folder with bin/go.
DL_DIR="$TEST_DIR/dl"
mkdir -p "$DL_DIR" "$TEST_DIR/build/go/bin"
printf '#!/bin/bash\necho "go version go1.99.1 linux/amd64"\n' > "$TEST_DIR/build/go/bin/go"
chmod +x "$TEST_DIR/build/go/bin/go"
TARBALL="go1.99.1.linux-amd64.tar.gz"
tar -C "$TEST_DIR/build" -czf "$DL_DIR/$TARBALL" go
sha256sum "$DL_DIR/$TARBALL" | awk '{print $1}' > "$DL_DIR/$TARBALL.sha256"
printf 'go1.99.1\ntime 2026-12-04T21:51:27Z\n' > "$DL_DIR/VERSION"

# run_go <root> [VAR=value...]: run go.sh against a test GO_ROOT
run_go() {
    local root="$1"; shift
    env PATH="$SAFE_PATH" GO_ROOT="$root" GO_DL_BASE="file://$DL_DIR" \
        GO_VERSION_URL="file://$DL_DIR/VERSION" "$@" bash "$GO_SH" 2>&1
}

echo ""
echo "=== go.sh: installs the latest release when go is missing ==="
ROOT="$TEST_DIR/fresh/usr/local/go"
output="$(run_go "$ROOT")"; code=$?
assert_exit_zero "exits 0" "$code"
assert_output_contains "resolves the latest version from go.dev" "Installing Go go1.99.1 (amd64)" "$output"
assert_file_exists "unpacks bin/go under GO_ROOT" "$ROOT/bin/go"
assert_output_contains "reports the installed version" "Installed: go version go1.99.1" "$output"
assert_output_contains "tells you to open a new shell" "exec zsh" "$output"

echo ""
echo "=== go.sh: skips when the tarball install is already there ==="
output="$(run_go "$ROOT")"; code=$?
assert_exit_zero "exits 0" "$code"
assert_output_contains "prints Already installed with the version" "Already installed: go (go1.99.1)" "$output"
assert_output_not_contains "downloads nothing" "Installing Go" "$output"

echo ""
echo "=== go.sh: respects another go already on PATH (e.g. apt golang-go) ==="
ROOT="$TEST_DIR/other/usr/local/go"
mock_cmd go
output="$(run_go "$ROOT")"; code=$?
rm -f "$BIN_DIR/go"
assert_exit_zero "exits 0" "$code"
assert_output_contains "says which go it found" "not the /usr/local/go tarball" "$output"
assert_equals "does not create GO_ROOT" "no" "$([ -e "$ROOT" ] && echo yes || echo no)"

echo ""
echo "=== go.sh: GO_VERSION pins the version without the lookup ==="
ROOT="$TEST_DIR/pinned/usr/local/go"
output="$(run_go "$ROOT" GO_VERSION=go1.99.1 GO_VERSION_URL="file://$TEST_DIR/no-such-file")"; code=$?
assert_exit_zero "exits 0 with lookup URL unreachable" "$code"
assert_file_exists "installs the pinned version" "$ROOT/bin/go"

echo ""
echo "=== go.sh: replaces a broken install (folder without bin/go) ==="
ROOT="$TEST_DIR/broken/usr/local/go"
mkdir -p "$ROOT/src" && touch "$ROOT/src/stale_file"
output="$(run_go "$ROOT")"; code=$?
assert_exit_zero "exits 0" "$code"
assert_file_exists "bin/go now present" "$ROOT/bin/go"
assert_equals "stale files removed, not unpacked over" "no" "$([ -e "$ROOT/src/stale_file" ] && echo yes || echo no)"

echo ""
echo "=== go.sh: refuses a tarball whose checksum does not match ==="
ROOT="$TEST_DIR/badsum/usr/local/go"
cp "$DL_DIR/$TARBALL.sha256" "$TEST_DIR/good.sha256"
printf '%064d\n' 0 > "$DL_DIR/$TARBALL.sha256"
output="$(run_go "$ROOT")"; code=$?
cp "$TEST_DIR/good.sha256" "$DL_DIR/$TARBALL.sha256"
assert_equals "exits 1" "1" "$code"
assert_output_contains "says checksum mismatch" "Checksum mismatch" "$output"
assert_equals "nothing unpacked" "no" "$([ -e "$ROOT" ] && echo yes || echo no)"

echo ""
echo "=== go.sh: refuses a missing checksum file ==="
ROOT="$TEST_DIR/nosum/usr/local/go"
mv "$DL_DIR/$TARBALL.sha256" "$TEST_DIR/moved.sha256"
output="$(run_go "$ROOT")"; code=$?
mv "$TEST_DIR/moved.sha256" "$DL_DIR/$TARBALL.sha256"
assert_equals "exits non-zero" "1" "$([ "$code" -ne 0 ] && echo 1 || echo 0)"
assert_equals "nothing unpacked" "no" "$([ -e "$ROOT" ] && echo yes || echo no)"

echo ""
echo "=== go.sh: rejects a version lookup that is not a version ==="
ROOT="$TEST_DIR/badver/usr/local/go"
printf '<html>rate limited</html>\n' > "$TEST_DIR/bad_version"
output="$(run_go "$ROOT" GO_VERSION_URL="file://$TEST_DIR/bad_version")"; code=$?
assert_equals "exits 1" "1" "$code"
assert_output_contains "explains" "Could not determine the Go version" "$output"

echo ""
echo "=== go.sh: rejects a GO_ROOT not ending in /go ==="
output="$(run_go "$TEST_DIR/elsewhere/golang")"; code=$?
assert_equals "exits 1" "1" "$code"
assert_output_contains "explains" "GO_ROOT must end in /go" "$output"

echo ""
echo "=== go.sh: rejects an unsupported architecture ==="
printf '#!/bin/bash\necho riscv64\n' > "$BIN_DIR/uname" && chmod +x "$BIN_DIR/uname"
output="$(run_go "$TEST_DIR/riscv/usr/local/go")"; code=$?
rm -f "$BIN_DIR/uname"
assert_equals "exits 1" "1" "$code"
assert_output_contains "names the architecture" "Unsupported architecture for the Go tarball: riscv64" "$output"

finish_suite "go.sh"
