#!/usr/bin/env bash
# For contributors: sets up this machine for Osfx daily builds. It checks the .NET SDK, signs NuGet in to the private
# daily feed and installs the daily `osfx` as a .NET tool. For the released version use install.sh instead.
#
#   curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/scripts/setup.sh | bash
#
# Safe to run again: it updates the feed login and the tool.
# Your token is only written to your own NuGet config (~/.nuget/NuGet/NuGet.Config) and is never printed.
#   Token: OSFX_FEED_TOKEN if set (a classic GitHub token with read:packages), otherwise your `gh` login.
#   User:  OSFX_FEED_USER if set, otherwise your `gh` login name.
set -euo pipefail

feed="https://nuget.pkg.github.com/iosama/index.json"
probe="https://nuget.pkg.github.com/iosama/download/osfx.cli/index.json"

say() { printf '%s\n' "$*"; }
fail() { printf 'error: %s\n' "$*" >&2; exit 1; }
status_of() { curl -s -o /dev/null -w '%{http_code}' -u "$1:$2" "$probe"; }

# 1. .NET 11 SDK
command -v dotnet >/dev/null 2>&1 || fail "the .NET SDK is not installed. Get .NET 11 from https://dotnet.microsoft.com/download and run this again."
dotnet --list-sdks | grep -q '^11\.' || fail "no .NET 11 SDK found (installed: $(dotnet --list-sdks | cut -d' ' -f1 | paste -sd, -)). Get .NET 11 from https://dotnet.microsoft.com/download"
say "ok  .NET SDK $(dotnet --version)"

# 2. A login for the feed
user="${OSFX_FEED_USER:-}"
token="${OSFX_FEED_TOKEN:-}"
have_gh=0
if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then have_gh=1; fi
if [ -z "$user" ] && [ "$have_gh" = 1 ]; then user="$(gh api user --jq .login)"; fi
if [ -z "$token" ] && [ "$have_gh" = 1 ]; then token="$(gh auth token)"; fi
[ -n "$user" ] && [ -n "$token" ] || fail "no GitHub login found. Either run 'gh auth login', or set OSFX_FEED_USER and OSFX_FEED_TOKEN (a classic token with read:packages) and run this again."

code="$(status_of "$user" "$token")"
if [ "$code" != 200 ] && [ "$have_gh" = 1 ] && [ -z "${OSFX_FEED_TOKEN:-}" ]; then
  say "Your gh login can't read packages yet. Adding the read:packages permission (a browser window may open)..."
  gh auth refresh -h github.com -s read:packages
  token="$(gh auth token)"
  code="$(status_of "$user" "$token")"
fi
case "$code" in
  200) say "ok  GitHub login $user can read the Osfx packages" ;;
  401) fail "GitHub rejected the token (401). It needs the read:packages permission: create a classic token at https://github.com/settings/tokens and set OSFX_FEED_TOKEN." ;;
  403|404) fail "$user can't see the Osfx packages ($code). Ask Osama to give you read access to them, then run this again." ;;
  *) fail "unexpected answer from GitHub Packages ($code). Check your network and try again." ;;
esac

# 3. The NuGet source, named "osfx" (the nuget.config in every new app refers to it by this name)
if dotnet nuget list source | grep -q "$feed"; then
  dotnet nuget update source osfx --source "$feed" --username "$user" --password "$token" --store-password-in-clear-text >/dev/null
else
  dotnet nuget add source "$feed" --name osfx --username "$user" --password "$token" --store-password-in-clear-text >/dev/null
fi
say "ok  NuGet source 'osfx' set"

# 4. The tool: the newest on any source, which is the daily build
dotnet tool update -g Osfx.Cli --prerelease >/dev/null
say "ok  Osfx.Cli installed"

if command -v osfx >/dev/null 2>&1; then
  say "ok  $(osfx --version)   ($(command -v osfx))"
else
  say
  say "osfx is installed but not on your PATH yet. Add the dotnet tools folder and open a new terminal:"
  case "${SHELL##*/}" in
    zsh) say "  echo 'export PATH=\"\$HOME/.dotnet/tools:\$PATH\"' >> \"\${ZDOTDIR:-\$HOME}/.zshrc\"" ;;
    fish) say "  fish_add_path \"\$HOME/.dotnet/tools\"" ;;
    bash)
      if [ "$(uname -s)" != Darwin ]; then profile="~/.bashrc"
      elif [ ! -f "$HOME/.bash_profile" ] && [ -f "$HOME/.profile" ]; then profile="~/.profile"
      else profile="~/.bash_profile"; fi
      say "  echo 'export PATH=\"\$HOME/.dotnet/tools:\$PATH\"' >> $profile" ;;
    *) say "  echo 'export PATH=\"\$HOME/.dotnet/tools:\$PATH\"' >> ~/.profile" ;;
  esac
fi
say
say "Next: osfx new Shop"
