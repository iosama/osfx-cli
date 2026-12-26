#!/usr/bin/env bash
# Installs the Osfx agent skills for every coding agent on this machine, before any app exists:
#   ~/.agents/skills (Codex, OpenCode, Copilot, Cursor, ...) and ~/.claude/skills (Claude Code).
#
#   curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/scripts/install-skills.sh | bash
#
# Run it again to update. Once `osfx` is installed, `osfx skills install --global` does the same.
set -euo pipefail

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
curl -fsSL https://codeload.github.com/iosama/osfx-cli/tar.gz/refs/heads/main -o "$tmp/repo.tar.gz" \
  || { echo "error: couldn't download the skills. Check your network." >&2; exit 1; }
tar -xzf "$tmp/repo.tar.gz" -C "$tmp"
skills="$(echo "$tmp"/*/plugin/skills)"
[ -d "$skills" ] || { echo "error: no skills found in the repository." >&2; exit 1; }

for target in "$HOME/.agents/skills" "$HOME/.claude/skills"; do
  mkdir -p "$target"
  # The single "osfx" skill was split into the osfx-* skills.
  if grep -qx 'name: osfx' "$target/osfx/SKILL.md" 2>/dev/null; then rm -rf "${target:?}/osfx"; fi
  for skill in "$skills"/*/; do
    name="$(basename "$skill")"
    rm -rf "${target:?}/$name"
    cp -R "$skill" "$target/$name"
  done
  echo "ok  skills in $target: $(ls "$skills" | paste -sd' ' -)"
done
echo
echo "Restart your coding agent so it picks them up."
