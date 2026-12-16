#!/usr/bin/env bash
# Tests scripts/wpilib-lib.sh, and scripts/wpilib.sh with a stub `nix`.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
source "$here/wpilib-lib.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
eq() { # DESC EXPECTED ACTUAL
  [ "$2" = "$3" ] || { printf 'FAIL: %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3" >&2; exit 1; }
}
has() { # DESC NEEDLE HAYSTACK
  [[ $3 == *"$2"* ]] || { printf 'FAIL: %s\n  missing: %s\n  in: %s\n' "$1" "$2" "$3" >&2; exit 1; }
}

mkdir -p "$tmp/hub"
v=$tmp/hub/versions.json
cat >"$v" <<'J'
{
  "2026.1.1-beta-1": { "jdk": 17, "sha256": "x" },
  "2026.2.1": { "jdk": 17, "sha256": "x" },
  "2027.0.0-alpha-8": { "jdk": 25, "sha256": "x" }
}
J

project() { # PATH LANGUAGE BUILD-LINE [FILE]
  mkdir -p "$1/.wpilib"
  echo "{\"currentLanguage\": \"$2\"}" >"$1/.wpilib/wpilib_preferences.json"
  printf 'plugins {\n    id "java"\n%s\n}\n' "$3" >"$1/${4:-build.gradle}"
}
root="$tmp/my projects"
project "$root/rio" java '    id "edu.wpi.first.GradleRIO" version "2026.2.1"'
project "$root/cpp" cpp "    id 'edu.wpi.first.GradleRIO' version '2026.2.2'"
project "$root/core" java '    // id "org.wpilib.GradleRIO" version "2027.0.0-alpha-1"
    id "org.wpilib.GradleRIO" version "2027.0.0-alpha-8"'
project "$root/kts" java '    id("org.wpilib.GradleRIO") version "2027.0.0-alpha-8"' build.gradle.kts
project "$root/old" java '    id "edu.wpi.first.GradleRIO" version "2025.3.2"'
project "$root/rio/build/copy" java ''
project "$root/core/.generated/copy" java ''

eq "double-quoted pin" 2026.2.1 "$(project_pin "$root/rio")"
eq "single-quoted pin" 2026.2.2 "$(project_pin "$root/cpp")"
eq "commented pin skipped" 2027.0.0-alpha-8 "$(project_pin "$root/core")"
eq "kotlin pin" 2027.0.0-alpha-8 "$(project_pin "$root/kts")"
if project_pin "$tmp" >/dev/null; then echo "FAIL: pin without a project" >&2; exit 1; fi

eq "exact version" 2026.1.1-beta-1 "$(resolve_version "$v" 2026.1.1-beta-1)"
eq "same-season fallback" 2026.2.1 "$(resolve_version "$v" 2026.2.2)"
if resolve_version "$v" 2025.3.2 >/dev/null; then echo "FAIL: resolved 2025" >&2; exit 1; fi

eq "java sim" simulateJava "$(gradle_task sim java 2026.2.1)"
eq "java sim, alpha-6" simulateJava "$(gradle_task sim java 2027.0.0-alpha-6)"
eq "java sim, alpha-7" run "$(gradle_task sim java 2027.0.0-alpha-7)"
eq "java sim, alpha-10" run "$(gradle_task sim java 2027.0.0-alpha-10)"
eq "java sim, 2027 release" run "$(gradle_task sim java 2027.1.1)"
eq "cpp sim" simulateNative "$(gradle_task sim "$(project_language "$root/cpp")" 2027.0.0-alpha-8)"
eq "build task" build "$(gradle_task build java 2027.0.0-alpha-8)"

eq "projects, without build output" "core cpp kts old rio" \
  "$(find_projects "$root" | sed 's|.*/||' | paste -sd ' ')"

recent=$tmp/state/recent
remember_recent "$recent" b
remember_recent "$recent" c
remember_recent "$recent" b
remember_recent "$recent" gone
eq "recent order" "gone b c" "$(paste -sd ' ' "$recent")"
eq "recent first" "b c a d" "$(printf '%s\n' a b c d | recent_first "$recent" | paste -sd ' ')"
eq "no recents" "a b" "$(printf '%s\n' a b | recent_first "$tmp/none" | paste -sd ' ')"

src=$tmp/ext-src data=$tmp/data
mkdir -p "$src/redhat.java" "$src/vscjava.vscode-java-debug" "$src/ms-vscode.cpptools" "$data/1/extensions/mine" "$data/shared/unused"
echo code >"$src/vscjava.vscode-java-debug/x.js"
ln -s /nowhere "$data/1/extensions/stale"
sync_extensions "$src" "$data/1/extensions" "$data/shared"
sync_extensions "$src" "$data/2/extensions" "$data/shared"
prune_shared "$data"
eq "one shared copy, unused pruned" 1 "$(find "$data/shared" -mindepth 1 -maxdepth 1 | wc -l)"
[ -w "$data/1/extensions/ms-vscode.cpptools/" ] || { echo "FAIL: cpptools not writable" >&2; exit 1; }
eq "extensions synced" "mine ms-vscode.cpptools redhat.java vscjava.vscode-java-debug" "$(cd "$data/1/extensions" && echo *)"
[ -L "$data/1/extensions/redhat.java" ] && [ ! -L "$data/1/extensions/vscjava.vscode-java-debug" ] ||
  { echo "FAIL: java-debug must be a real copy, the rest links" >&2; exit 1; }

# The whole command, with `nix` printing what it was asked to enter.
mkdir "$tmp/bin"
echo "#!$BASH" >"$tmp/bin/nix" # the Nix sandbox has no /usr/bin/env
cat >>"$tmp/bin/nix" <<'N'
if [ "$1" = --extra-experimental-features ]; then shift 2; fi
if [ "$1 $2" = "develop --profile" ]; then
  [ -z "${NIX_OFFLINE:-}" ] || { echo "no network" >&2; exit 1; }
  touch "$3"
elif [ "$1" = develop ]; then
  shift; echo "ENTER ${1##*/}"; shift 3; printf 'ARG %s\n' "$@"
fi
N
chmod +x "$tmp/bin/nix"
envs=$tmp/hub/environments
jq -r 'keys_unsorted[] | "\(.)\t/drv/\(.).drv"' "$v" >"$envs"
eq "environment lookup" /drv/2026.2.1.drv "$(environment_drv "$envs" 2026.2.1)"
if environment_drv "$envs" 2026 >/dev/null; then echo "FAIL: partial version matched" >&2; exit 1; fi
run() {
  env PATH="$tmp/bin:$PATH" HOME="$tmp/home" XDG_STATE_HOME="$tmp/xdg" XDG_DATA_HOME="$tmp/xdg-data" \
    WPILIB_VERSIONS="$v" WPILIB_ENVIRONMENTS="$envs" WPILIB_SEARCH_ROOT="$root" bash "$here/wpilib.sh" "$@" 2>&1
}
out=$(run build "$root/rio")
has "uses the pin" "ENTER 2026.2.1" "$out"
out=$(run deploy "$root/cpp" -- --dry-run "a b")
has "says when it falls back" "no separate tools for WPILib 2026.2.2, using 2026.2.1" "$out"
has "passes Gradle args whole" $'ARG --dry-run\nARG a b' "$out"
out=$(run sim "$root/rio" --version 2027.0.0-alpha-8)
has "uses the picked version" "ENTER 2027.0.0-alpha-8" "$out"
has "warns on a JDK mismatch" "Builds will probably fail" "$out"
out=$(cd "$root/core" && run code)
has "defaults to the current directory" "ARG $root/core" "$out"
[[ $out != *warning* ]] || { echo "FAIL: warned without a mismatch" >&2; exit 1; }
out=$(NIX_OFFLINE=1 run build "$root/rio")
has "offline uses the saved copy" "ENTER 2026.2.1" "$out"
if out=$(NIX_OFFLINE=1 run build "$root/rio" --version 2026.1.1-beta-1); then echo "FAIL: offline, never saved" >&2; exit 1; fi
has "offline error shown" "no network" "$out"
if out=$(run build "$root/old"); then echo "FAIL: 2025 project" >&2; exit 1; fi
has "unsupported season" "no tools for WPILib 2025.3.2" "$out"
if out=$(run build "$root/rio" --version 1); then echo "FAIL: bad version" >&2; exit 1; fi
has "unknown version" "unknown WPILib version" "$out"
if out=$(run build "$tmp"); then echo "FAIL: not a project" >&2; exit 1; fi
has "not a project" "not a WPILib project" "$out"
if out=$(run build "$tmp/nope"); then echo "FAIL: missing directory" >&2; exit 1; fi
has "missing directory" "no such directory: $tmp/nope" "$out"
if run frobnicate >/dev/null; then echo "FAIL: bad action" >&2; exit 1; fi

echo "all wpilib tests passed"
