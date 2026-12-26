#!/usr/bin/env bash
# Installs the `osfx` command.
#
#   curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash
#   ... | bash -s -- --version 0.5.1-preview     a specific version
#   ... | bash -s -- --uninstall
#   bash install.sh --from DIR                   from a folder that holds the release files (archive and SHA256SUMS)
#
# It downloads the release binary for this machine from GitHub, checks its SHA-256 and puts `osfx` in
# ~/.osfx/bin (override with OSFX_HOME). It never installs the .NET SDK; it tells you if it is missing.
set -euo pipefail

repo="iosama/osfx-cli"
home="${OSFX_HOME:-$HOME/.osfx}"
bin="$home/bin"
version=""
from=""
uninstall=0

while [ $# -gt 0 ]; do
  case "$1" in
    --version) version="${2:?--version needs a value}"; shift 2 ;;
    --from) from="${2:?--from needs a folder}"; shift 2 ;;
    --uninstall) uninstall=1; shift ;;
    -h|--help) sed -n 2,11p "$0" 2>/dev/null || true; exit 0 ;;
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
# A shell under Rosetta says x86_64 on an Apple Silicon Mac.
if [ "$os" = osx ] && [ "$(sysctl -n sysctl.proc_translated 2>/dev/null || true)" = 1 ]; then arch=arm64; fi
# The release binaries are built against glibc.
if [ "$os" = linux ]; then
  case "$(ldd --version 2>&1 || true)" in
    *musl*) echo "osfx install: no binary for musl Linux (Alpine). Use: dotnet tool install -g Osfx.Cli --prerelease" >&2; exit 1 ;;
  esac
fi
rid="$os-$arch"

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
tag="${version:+v${version#v}}"

# "latest" on GitHub skips pre-releases, and every Osfx version is one, so find the newest tag ourselves.
if [ -z "$tag" ] && [ -z "$from" ]; then
  tag="$(curl -fsSL "https://api.github.com/repos/$repo/releases?per_page=1" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)"
  [ -n "$tag" ] || { echo "osfx install: no release found in $repo." >&2; exit 1; }
fi

fetch() { # fetch <asset>
  if [ -n "$from" ]; then
    cp "$from/$1" "$tmp/$1"
  else
    curl -fsSL "https://github.com/$repo/releases/download/$tag/$1" -o "$tmp/$1"
  fi
}

archive="osfx-$rid.tar.gz"
if [ -n "$from" ]; then echo "Installing osfx from $from ($rid)..."; else echo "Downloading osfx $tag ($rid)..."; fi
fetch "$archive"
fetch "SHA256SUMS"

expected="$(grep " $archive\$" "$tmp/SHA256SUMS" | cut -d' ' -f1 || true)"
if command -v sha256sum >/dev/null 2>&1; then actual="$(sha256sum "$tmp/$archive" | cut -d' ' -f1)"; else actual="$(shasum -a 256 "$tmp/$archive" | cut -d' ' -f1)"; fi
if [ -z "$expected" ] || [ "$expected" != "$actual" ]; then
  echo "osfx install: checksum mismatch for $archive; nothing was installed." >&2
  exit 1
fi

mkdir -p "$bin"
tar -xzf "$tmp/$archive" -C "$bin"
chmod +x "$bin/osfx"
if ! installed="$("$bin/osfx" --version)"; then
  echo "osfx install: $bin/osfx was unpacked but does not run." >&2
  if [ "$os" = linux ]; then echo "A minimal Linux image often lacks ICU: install libicu (Debian and Ubuntu: apt-get install libicu-dev)." >&2; fi
  exit 1
fi
echo "Installed $installed to $bin/osfx"

case ":$PATH:" in
  *":$bin:"*) ;;
  *)
    line="echo 'export PATH=\"$bin:\$PATH\"' >>"
    case "${SHELL##*/}" in
      zsh) line="$line \"\${ZDOTDIR:-\$HOME}/.zshrc\"" ;;
      bash)
        # A terminal on macOS starts a login shell, which reads .bash_profile (or .profile), not .bashrc.
        if [ "$os" != osx ]; then line="$line ~/.bashrc"
        elif [ ! -f "$HOME/.bash_profile" ] && [ -f "$HOME/.profile" ]; then line="$line ~/.profile"
        else line="$line ~/.bash_profile"; fi ;;
      fish) line="fish_add_path \"$bin\"" ;;
      *) line="$line ~/.profile" ;;
    esac
    echo
    echo "Add it to your PATH (then open a new terminal):"
    echo "  $line"
    ;;
esac

if ! dotnet --list-sdks 2>/dev/null | grep -q '^11\.'; then
  echo
  echo "Note: osfx builds apps with the .NET 11 SDK, which isn't installed. Get it from https://dotnet.microsoft.com/download"
fi
