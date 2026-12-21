#!/usr/bin/env bash
# Regenerates nix/versions.json (the WPILib versions the launcher offers, and
# what each one is made of) from WPILib's installer releases. Run it after a
# WPILib release, then commit the result:
#
#   scripts/update-versions.sh
#
# Needs a logged-in `gh`, curl and jq. Every installer tag is a WPILib release,
# and its scripts/versions.gradle and scripts/maven.gradle say what that release
# ships: the VS Code extension, the tools, and which AdvantageScope and Elastic.
# From 2027 on, each version also gets the FIRST Driver Station of its release.
# The hashes are the SHA-256s that GitHub and WPILib's Maven record; the JDK is
# the one that release's Java project template targets.
set -euo pipefail

# shellcheck source=wpilib-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/wpilib-lib.sh" # sort_versions

installer=wpilibsuite/WPILibInstaller-Avalonia
extension=wpilibsuite/vscode-wpilib
driverstation=wpilibsuite/FirstDriverStation-Public
maven=https://frcmaven.wpi.edu/artifactory
# Early 2027 alphas were only published to the season's own repository.
maven_repos=(release release-2027)
first_season=2026
out=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/nix/versions.json
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() { echo "update-versions: $*" >&2; exit 1; }

raw() { # REPO PATH REF
  gh api -H 'Accept: application/vnd.github.raw' "repos/$1/contents/$2?ref=$3"
}

# gradle_var FILE NAME: the quoted value of `ext.NAME = '...'`, if set.
gradle_var() {
  sed -nE "s/^ext\.$2 = ['\"]([^'\"]+)['\"].*/\1/p" "$1" | head -n1
}

# gradle_list FILE NAME: the entries of the list `def NAME = [ ... ]`.
gradle_list() {
  sed -n "/^def $2 = \[/,/^\]/p" "$1" | grep -oE "'[^']+'" | tr -d "'" || true
}

# maven_artifact GROUP NAME VERSION FILE...: "url<TAB>sha256" of the first FILE
# found in any of the Maven repositories.
maven_artifact() {
  local group=$1 name=$2 version=$3 repo file info
  shift 3
  for file in "$@"; do
    for repo in "${maven_repos[@]}"; do
      if info=$(curl -sf "$maven/api/storage/$repo/${group//.//}/$name/$version/$file"); then
        printf '%s\t%s\n' "$maven/$repo/${group//.//}/$name/$version/$file" \
          "$(jq -er .checksums.sha256 <<<"$info")"
        return 0
      fi
    done
  done
  return 1
}

# known_hash URL: the SHA-256 the current versions.json has for URL, if any.
known_hash() {
  [ -f "$out" ] || return 0
  jq -r --arg url "$1" '[.. | objects | select(.url? == $url) | .sha256] | first // empty' "$out"
}

# github_asset REPO TAG NAME: "url<TAB>sha256" of a release asset. GitHub only
# records digests for assets uploaded since mid-2025; older ones are hashed
# here, once (later runs find the hash in versions.json).
github_asset() {
  local url hash
  IFS=$'\t' read -r url hash < <(gh api "repos/$1/releases/tags/$2" --jq ".assets[]
    | select(.name == \"$3\") | [.browser_download_url, (.digest // \"\" | ltrimstr(\"sha256:\"))] | @tsv") ||
    return 1
  [ -n "$url" ] || return 1
  if [ -z "$hash" ]; then hash=$(known_hash "$url"); fi
  if [ -z "$hash" ]; then
    echo "update-versions: hashing $url" >&2
    hash=$(nix-prefetch-url --type sha256 "$url" 2>/dev/null | xargs nix --extra-experimental-features nix-command hash convert --hash-algo sha256 --to base16)
  fi
  printf '%s\t%s\n' "$url" "$hash"
}

# The FIRST Driver Station (2027 on) isn't part of the installer: it has its
# own releases, mostly named like WPILib's.
mapfile -t ds_tags < <(gh api --paginate "repos/$driverstation/releases" \
  --jq '.[] | select(.draft | not) | "\(.tag_name)\t\(.published_at)"')

# ds_tag VERSION: the Driver Station release for WPILib VERSION. Its own name if
# there is one, else WPILib's 2027.1-1.0-beta spelled as the DS spells it
# (2027.1.0-beta), else the newest DS of that season out by the day VERSION's
# installer was.
ds_tag() {
  local version=$1 alt date line tag published best="" best_date=""
  alt=$(sed -E 's/^([0-9]{4})\.([0-9]+)-[0-9]+\.([0-9]+)-/\1.\2.\3-/' <<<"$version")
  for want in "v$version" "v$alt"; do
    for line in "${ds_tags[@]}"; do
      [ "${line%%$'\t'*}" != "$want" ] || { echo "$want"; return 0; }
    done
  done
  date=$(gh api "repos/$installer/commits/v$version" --jq .commit.committer.date)
  for line in "${ds_tags[@]}"; do
    IFS=$'\t' read -r tag published <<<"$line"
    [[ $tag == "v${version%%.*}."* ]] || continue
    [[ ! $published > $date ]] || continue
    if [[ $published > $best_date ]]; then best=$tag best_date=$published; fi
  done
  [ -n "$best" ] && echo "$best"
}

mapfile -t tags < <(gh api --paginate "repos/$installer/tags" --jq '.[].name' |
  sed -nE 's/^v([0-9]{4}\..*)/\1/p' | sort_versions)

for version in "${tags[@]}"; do
  [ "${version%%.*}" -ge "$first_season" ] || continue
  dir=$tmp/$version
  mkdir -p "$dir"
  raw "$installer" gradle.properties "v$version" >"$dir/gradle.properties"
  raw "$installer" scripts/versions.gradle "v$version" >"$dir/versions.gradle"
  raw "$installer" scripts/maven.gradle "v$version" >"$dir/maven.gradle"

  # The installer's build is versioned by its GradleRIO, which is also the
  # version of every WPILib artifact it ships.
  wpilib=$(sed -nE 's/^gradleRioVersion[:=][[:space:]]*(.+)/\1/p' "$dir/gradle.properties" | tr -d '[:space:]')
  [ "$wpilib" = "$version" ] || fail "installer v$version is built for GradleRIO '$wpilib'"

  vscode=$(gradle_var "$dir/versions.gradle" vscodeExtensionVersion)
  vscode=${vscode:-$version}
  vsix=$(github_asset "$extension" "v$vscode" "vscode-wpilib-$vscode.vsix") ||
    fail "$version: no vscode-wpilib-$vscode.vsix release"
  [ -n "$(cut -f2 <<<"$vsix")" ] || fail "$version: no SHA-256 published for vscode-wpilib $vscode"
  jdk=$(raw "$extension" vscode-wpilib/resources/gradle/java/build.gradle "v$vscode" |
    sed -nE 's/.*sourceCompatibility = JavaVersion\.VERSION_([0-9]+).*/\1/p' | head -n1)
  [ -n "$jdk" ] || fail "$version: couldn't find the JDK of vscode-wpilib $vscode"

  : >"$dir/tools.tsv" # NAME KIND TOOL-VERSION URL SHA256
  # processstarter is the installer's own helper for starting the others.
  for artifact in $(gradle_list "$dir/maven.gradle" cppToolsArtifacts); do
    group=${artifact%%:*} name=${artifact##*:}
    [ "$name" != processstarter ] || continue
    found=$(maven_artifact "$group" "$name" "$version" "$name-$version-linuxx86-64.zip") ||
      fail "$version: no Linux build of $artifact"
    printf '%s\tnative\t%s\t%s\n' "$name" "$version" "$found" >>"$dir/tools.tsv"
  done
  for artifact in $(gradle_list "$dir/maven.gradle" toolArtifacts); do
    group=${artifact%%:*} name=${artifact##*:}
    found=$(maven_artifact "$group" "$name" "$version" "$name-$version-linuxx64.jar" "$name-$version.jar") ||
      fail "$version: no Linux build of $artifact"
    printf '%s\tjava\t%s\t%s\n' "$name" "$version" "$found" >>"$dir/tools.tsv"
  done
  tag=$(gradle_var "$dir/versions.gradle" advantagescopeGitTag)
  if [ -n "$tag" ]; then
    found=$(github_asset Mechanical-Advantage/AdvantageScope "$tag" advantagescope-wpilib-linux-x64.zip) ||
      fail "$version: no AdvantageScope $tag for Linux"
    printf 'AdvantageScope\tadvantagescope\t%s\t%s\n' "${tag#v}" "$found" >>"$dir/tools.tsv"
  fi
  tag=$(gradle_var "$dir/versions.gradle" elasticGitTag)
  if [ -n "$tag" ]; then
    found=$(github_asset Gold872/elastic-dashboard "$tag" Elastic-WPILib-Linux.zip) ||
      fail "$version: no Elastic $tag for Linux"
    printf 'Elastic\telastic\t%s\t%s\n' "${tag#v}" "$found" >>"$dir/tools.tsv"
  fi
  if [ "${version%%.*}" -ge 2027 ]; then
    tag=$(ds_tag "$version") || fail "$version: no FIRST Driver Station release for it"
    found=$(github_asset "$driverstation" "$tag" "FirstDriverStation-linux-x64-${tag#v}.tar.gz") ||
      fail "$version: no FIRST Driver Station $tag for Linux"
    printf 'DriverStation\tdriverstation\t%s\t%s\n' "${tag#v}" "$found" >>"$dir/tools.tsv"
  fi
  if awk -F'\t' '$5 == ""' "$dir/tools.tsv" | grep -q .; then
    fail "$version: no SHA-256 published for $(awk -F'\t' '$5 == "" { print $1 }' "$dir/tools.tsv" | paste -sd ' ')"
  fi

  echo "$version: JDK $jdk, extension $vscode, $(cut -f1 "$dir/tools.tsv" | paste -sd ' ')" >&2
  jq -n --arg version "$version" --argjson jdk "$jdk" --arg vscode "$vscode" \
    --arg vsixUrl "$(cut -f1 <<<"$vsix")" --arg vsixHash "$(cut -f2 <<<"$vsix")" \
    --rawfile tools "$dir/tools.tsv" '{
      ($version): {
        jdk: $jdk,
        vscode: { version: $vscode, url: $vsixUrl, sha256: $vsixHash },
        tools: ($tools | split("\n") | map(select(. != "") | split("\t")
          | { key: .[0], value: { kind: .[1], version: .[2], url: .[3], sha256: .[4] } })
          | from_entries)
      }
    }' >"$dir/entry.json"
  echo "$dir/entry.json" >>"$tmp/entries"
done

[ -s "$tmp/entries" ] || fail "no releases found"
if [ -f "$out" ]; then
  for old in $(jq -r 'keys_unsorted[]' "$out"); do
    [ -d "$tmp/$old" ] || echo "update-versions: dropped $old, which has no installer release" >&2
  done
fi
# One version per block, oldest first (jq's `add` keeps that order).
xargs cat <"$tmp/entries" | jq -s add >"$out.tmp"
mv "$out.tmp" "$out"
