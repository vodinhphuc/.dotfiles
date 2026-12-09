#!/bin/bash
set -euo pipefail

# Go toolchain from the official go.dev release tarball, into /usr/local/go.
#
# Why the tarball and not apt's golang-go: Ubuntu's package lags upstream by
# several minor releases, and gopls/goimports (which nvim's Mason builds with
# `go install` once go is on PATH) routinely require a recent Go. /usr/local/go
# is also where ~/.zshrc already looks: it adds /usr/local/go/bin and
# $GOPATH/bin (~/go/bin) to PATH.
#
# Works the same on native and WSL. Upgrading is deliberate, not automatic:
#   sudo rm -rf /usr/local/go && bash scripts/programs/go.sh
#
# Hooks (tests, or pinning a version):
#   GO_VERSION      e.g. go1.27.5; default: the latest, from go.dev
#   GO_ROOT         install dir; must end in /go (the tarball's top folder)
#   GO_DL_BASE      download mirror;  GO_VERSION_URL  latest-version lookup

GO_ROOT="${GO_ROOT:-/usr/local/go}"
GO_DL_BASE="${GO_DL_BASE:-https://dl.google.com/go}"
GO_VERSION_URL="${GO_VERSION_URL:-https://go.dev/VERSION?m=text}"

if [ -x "$GO_ROOT/bin/go" ]; then
    echo "Already installed: go ($("$GO_ROOT/bin/go" version | awk '{print $3}'))"
elif command -v go &>/dev/null; then
    # Some other Go (e.g. apt's golang-go) is on PATH. Installing a second one
    # would leave which `go` runs down to PATH order; respect the existing one.
    echo "Already installed: go ($(command -v go); not the /usr/local/go tarball)"
else
    if [ "$(basename "$GO_ROOT")" != "go" ]; then
        echo "GO_ROOT must end in /go (the tarball unpacks a go/ folder): $GO_ROOT" >&2
        exit 1
    fi
    case "$(uname -m)" in
        x86_64)        arch="amd64" ;;
        aarch64|arm64) arch="arm64" ;;
        *) echo "Unsupported architecture for the Go tarball: $(uname -m)" >&2; exit 1 ;;
    esac

    version="${GO_VERSION:-$(curl -fsSL "$GO_VERSION_URL" | head -n1)}"
    # Reject anything that is not a plain version (an HTML error page, an empty
    # reply) before it is spliced into a URL and a file name.
    if ! [[ "$version" =~ ^go[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
        echo "Could not determine the Go version to install (got: '${version}')" >&2
        exit 1
    fi

    file="${version}.linux-${arch}.tar.gz"
    echo "Installing Go ${version} (${arch}) to ${GO_ROOT}..."
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL "${GO_DL_BASE}/${file}" -o "$tmp/$file"

    # Verify against the checksum go.dev publishes beside every tarball, before
    # anything is unpacked as root.
    expected="$(curl -fsSL "${GO_DL_BASE}/${file}.sha256" | awk '{print $1}')"
    if ! [[ "$expected" =~ ^[0-9a-f]{64}$ ]]; then
        echo "Could not fetch the checksum for ${file}" >&2
        exit 1
    fi
    actual="$(sha256sum "$tmp/$file" | awk '{print $1}')"
    if [ "$actual" != "$expected" ]; then
        echo "Checksum mismatch for ${file}: expected ${expected}, got ${actual}" >&2
        exit 1
    fi

    # go.dev's own instructions: never unpack over an existing tree, old files
    # left behind break the toolchain. Only reached when no working go binary
    # is there, so this clears a partial or broken install, never a good one.
    sudo rm -rf "$GO_ROOT"
    sudo mkdir -p "$(dirname "$GO_ROOT")"
    sudo tar -C "$(dirname "$GO_ROOT")" -xzf "$tmp/$file"
    echo "Installed: $("$GO_ROOT/bin/go" version)"
    echo "Open a new shell (or run: exec zsh) to get go on PATH."
fi
