#!/usr/bin/env bash
# Installs the `osfx` command.
#
#   curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash
#   ... | bash -s -- --version 0.5.1-preview     a specific version
#   ... | bash -s -- --uninstall
#
# It downloads the release binary for this machine from GitHub, checks its SHA-256 and puts `osfx` in
# ~/.osfx/bin (override with OSFX_HOME). It never installs the .NET SDK; it tells you if it is missing.
set -euo pipefail

repo="iosama/osfx-cli"
home="${OSFX_HOME:-$HOME/.osfx}"
bin="$home/bin"
version=""
uninstall=0

while [ $# -gt 0 ]; do
  case "$1" in
    --version) version="${2:?--version needs a value}"; shift 2 ;;
    --uninstall) uninstall=1; shift ;;
    -h|--help) sed -n 2,10p "$0" 2>/dev/null || true; exit 0 ;;
    *) echo "osfx install: unknown option $1" >&2; exit 2 ;;
  esac
done

if [ "$uninstall" = 1 ]; then
  rm -rf "$home"
  echo "Removed $home. Remove the PATH line from your shell profile if you added it."
  exit 0
fi

case "$(uname -s)" in
  Darwin) os=osx ;;
  Linux) os=linux ;;
  *) echo "osfx install: unsupported OS $(uname -s). On Windows use install.ps1." >&2; exit 1 ;;
esac
case "$(uname -m)" in
  arm64|aarch64) arch=arm64 ;;
  x86_64|amd64) arch=x64 ;;
  *) echo "osfx install: unsupported CPU $(uname -m)." >&2; exit 1 ;;
esac
rid="$os-$arch"

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
tag="${version:+v$version}"

# "latest" on GitHub skips pre-releases, and every Osfx version is one, so find the newest tag ourselves.
if [ -z "$tag" ]; then
  tag="$(curl -fsSL "https://api.github.com/repos/$repo/releases?per_page=1" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)"
  [ -n "$tag" ] || { echo "osfx install: no release found in $repo." >&2; exit 1; }
fi

fetch() { # fetch <asset>
  curl -fsSL "https://github.com/$repo/releases/download/$tag/$1" -o "$tmp/$1"
}

archive="osfx-$rid.tar.gz"
echo "Downloading osfx $tag ($rid)..."
fetch "$archive"
fetch "SHA256SUMS"

expected="$(grep " $archive\$" "$tmp/SHA256SUMS" | cut -d' ' -f1)"
if command -v sha256sum >/dev/null 2>&1; then actual="$(sha256sum "$tmp/$archive" | cut -d' ' -f1)"; else actual="$(shasum -a 256 "$tmp/$archive" | cut -d' ' -f1)"; fi
if [ -z "$expected" ] || [ "$expected" != "$actual" ]; then
  echo "osfx install: checksum mismatch for $archive; nothing was installed." >&2
  exit 1
fi

mkdir -p "$bin"
tar -xzf "$tmp/$archive" -C "$bin"
chmod +x "$bin/osfx"
echo "Installed $("$bin/osfx" --version) to $bin/osfx"

case ":$PATH:" in
  *":$bin:"*) ;;
  *) echo; echo "Add it to your PATH (then open a new terminal):"; echo "  echo 'export PATH=\"$bin:\$PATH\"' >> ~/.zshrc    # or ~/.bashrc" ;;
esac

if ! dotnet --list-sdks 2>/dev/null | grep -q '^11\.'; then
  echo
  echo "Note: osfx builds apps with the .NET 11 SDK, which isn't installed. Get it from https://dotnet.microsoft.com/download"
fi
