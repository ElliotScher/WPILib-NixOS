#!/usr/bin/env bash
# Regenerates nix/versions.json (the toolsets the `wpilib` launcher offers)
# from the published vscode-wpilib releases. Run it after a WPILib release,
# then commit the result:
#
#   scripts/update-versions.sh
#
# Needs a logged-in `gh`. The hash is the SHA-256 GitHub records for each
# release's .vsix; the JDK is the one that release's Java template targets.
set -euo pipefail

repo=wpilibsuite/vscode-wpilib
first_season=2026
out=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/nix/versions.json
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

gh api --paginate "repos/$repo/releases" --jq '
  .[] | select(.draft | not) | .tag_name as $tag | .assets[]
  | select(.name == "vscode-wpilib-\($tag | ltrimstr("v")).vsix")
  | [($tag | ltrimstr("v")), .digest] | @tsv' |
  sed 's/-/~/' | sort -V | sed 's/~/-/' | # "~" sorts a prerelease before its final release
  while IFS=$'\t' read -r version digest; do
    [ "${version%%.*}" -ge "$first_season" ] || continue
    [[ $digest == sha256:* ]] || { echo "no SHA-256 published for $version" >&2; exit 1; }
    jdk=$(gh api -H 'Accept: application/vnd.github.raw' \
      "repos/$repo/contents/vscode-wpilib/resources/gradle/java/build.gradle?ref=v$version" |
      sed -nE 's/.*sourceCompatibility = JavaVersion\.VERSION_([0-9]+).*/\1/p' | head -n1)
    [ -n "$jdk" ] || { echo "couldn't find the JDK for $version" >&2; exit 1; }
    echo "$version: JDK $jdk" >&2
    printf '  "%s": { "jdk": %s, "sha256": "%s" }\n' "$version" "$jdk" "${digest#sha256:}"
  done >"$tmp"

[ -s "$tmp" ] || { echo "no releases found" >&2; exit 1; }
{
  echo "{"
  sed '$!s/$/,/' "$tmp"
  echo "}"
} >"$out"
