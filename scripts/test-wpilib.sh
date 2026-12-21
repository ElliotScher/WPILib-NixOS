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
  "2026.1.1-beta-1": { "jdk": 17, "tools": {} },
  "2026.2.1": { "jdk": 17, "tools": {
    "Glass": { "kind": "native", "version": "2026.2.1" },
    "Shuffleboard": { "kind": "java", "version": "2026.2.1" },
    "AdvantageScope": { "kind": "advantagescope", "version": "26.0.0" } } },
  "2027.0.0-alpha-8": { "jdk": 25, "tools": {} },
  "2027.1-1.0-beta": { "jdk": 25, "tools": {
    "Glass": { "kind": "native", "version": "2027.1-1.0-beta" },
    "DriverStation": { "kind": "driverstation", "version": "2027.1.0-beta" } } }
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
project "$root/beta" java '    id "org.wpilib.GradleRIO" version "2027.1-1.0-beta"'
project "$root/rio/build/copy" java ''
project "$root/core/.generated/copy" java ''

eq "double-quoted pin" 2026.2.1 "$(project_pin "$root/rio")"
eq "single-quoted pin" 2026.2.2 "$(project_pin "$root/cpp")"
eq "commented pin skipped" 2027.0.0-alpha-8 "$(project_pin "$root/core")"
eq "kotlin pin" 2027.0.0-alpha-8 "$(project_pin "$root/kts")"
if project_pin "$tmp" >/dev/null; then echo "FAIL: pin without a project" >&2; exit 1; fi

eq "exact version" 2026.1.1-beta-1 "$(resolve_version "$v" 2026.1.1-beta-1)"
eq "same-season fallback" 2026.2.1 "$(resolve_version "$v" 2026.2.2)"
eq "2027 beta pin" 2027.1-1.0-beta "$(resolve_version "$v" "$(project_pin "$root/beta")")"
eq "newest version" 2027.1-1.0-beta "$(newest_version "$v")"
eq "version sort" "2026.1.1-beta-1 2026.1.1 2027.0.0-alpha-8 2027.0.0-alpha-10 2027.1-1.0-beta 2027.1-1.0" \
  "$(printf '%s\n' 2027.1-1.0 2027.0.0-alpha-10 2026.1.1 2027.1-1.0-beta 2026.1.1-beta-1 2027.0.0-alpha-8 | sort_versions | paste -sd ' ')"
eq "tools of a version" "glass shuffleboard advantagescope" "$(version_tools "$v" 2026.2.1 | cut -f1 | paste -sd ' ')"
eq "tool versions" "Glass 2027.1-1.0-beta,DriverStation 2027.1.0-beta" "$(version_tools "$v" 2027.1-1.0-beta | cut -f2,3 | tr "\t" " " | paste -sd ,)"
if resolve_version "$v" 2025.3.2 >/dev/null; then echo "FAIL: resolved 2025" >&2; exit 1; fi

eq "java sim" simulateJava "$(gradle_task sim java 2026.2.1)"
eq "java sim, alpha-6" simulateJava "$(gradle_task sim java 2027.0.0-alpha-6)"
eq "java sim, alpha-7" run "$(gradle_task sim java 2027.0.0-alpha-7)"
eq "java sim, alpha-10" run "$(gradle_task sim java 2027.0.0-alpha-10)"
eq "java sim, 2027 release" run "$(gradle_task sim java 2027.1.1)"
eq "cpp sim" simulateNative "$(gradle_task sim "$(project_language "$root/cpp")" 2027.0.0-alpha-8)"
eq "build task" build "$(gradle_task build java 2027.0.0-alpha-8)"

eq "projects, without build output" "beta core cpp kts old rio" \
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

# VS Code's Start Tool menu.
ext=$tmp/exts
mkdir -p "$ext/old/wpilibsuite.vscode-wpilib-2026.2.1/out" "$ext/xdg/wpilibsuite.vscode-wpilib-2027.0.0-alpha-8/out" \
  "$ext/beta/wpilibsuite.vscode-wpilib-2027.1-1.0-beta/out"
for e in old/wpilibsuite.vscode-wpilib-2026.2.1 xdg/wpilibsuite.vscode-wpilib-2027.0.0-alpha-8; do
  echo '{ "command": "wpilibcore.startTool" }' >"$ext/$e/package.json"
done
echo '{}' >"$ext/beta/wpilibsuite.vscode-wpilib-2027.1-1.0-beta/package.json"
echo 'os.homedir()' >"$ext/old/wpilibsuite.vscode-wpilib-2026.2.1/out/extension.js"
echo 'env.XDG_DATA_HOME' >"$ext/xdg/wpilibsuite.vscode-wpilib-2027.0.0-alpha-8/out/extension.js"
eq "home, 2026" "$HOME/wpilib/2026" "$(extension_home "$ext/old" 2026)"
eq "home, 2027 alpha" "/x/wpilib/2027" "$(XDG_DATA_HOME=/x extension_home "$ext/xdg" 2027)"
eq "home, relative XDG_DATA_HOME ignored" "$HOME/.local/share/wpilib/2027" "$(XDG_DATA_HOME=x extension_home "$ext/xdg" 2027)"
if extension_home "$ext/beta" 2027 >/dev/null; then echo "FAIL: beta has no Start Tool" >&2; exit 1; fi

home=$tmp/wpilib-home
sync_home_tools "$home" /store/tools-a Glass AdvantageScope
eq "start tool links" "/store/tools-a/bin/glass /store/tools-a/bin/glass /store/tools-a/bin/advantagescope" \
  "$(readlink "$home/tools/Glass" "$home/tools/glass" "$home/tools/advantagescope" | paste -sd " ")"
eq "tools.json" '["Glass","AdvantageScope"]' "$(jq -c 'map(.name)' "$home/tools/tools.json")"
sync_home_tools "$home" /store/tools-b Glass
eq "relinked for another version" "Glass glass" "$(cd "$home/tools" && find . -type l -printf '%f\n' | LC_ALL=C sort | paste -sd ' ')"
mkdir -p "$tmp/real/tools"
echo real >"$tmp/real/tools/tools.json"
if sync_home_tools "$tmp/real" /store/tools-a Glass; then echo "FAIL: touched a real install" >&2; exit 1; fi
eq "real install left alone" real "$(cat "$tmp/real/tools/tools.json")"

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
elif [ "$1 $2 $3" = "build --no-link --profile" ]; then
  [ -z "${NIX_OFFLINE:-}" ] || { echo "no network" >&2; exit 1; }
  # A "tool" that says what it is and how it was started.
  drv=${5%.drv^*} command=${drv##*/} version=${drv%/*}
  mkdir -p "$4/bin"
  printf '#!%s\necho "RAN %s %s in $PWD"; printf "ARG %%s\\n" "$@"\n' "$BASH" "${version##*/}" "$command" >"$4/bin/$command"
  chmod +x "$4/bin/$command"
fi
N
# zenity: says what it was asked; a list "picks" $ZENITY_PICK.
echo "#!$BASH" >"$tmp/bin/zenity"
cat >>"$tmp/bin/zenity" <<'Z'
printf '%s\n' "$*" >>"$ZENITY_LOG"
case " $* " in *" --progress "*) cat >/dev/null ;; *" --list "*) echo "$ZENITY_PICK" ;; esac
Z
chmod +x "$tmp/bin/zenity"
chmod +x "$tmp/bin/nix"
envs=$tmp/hub/environments
jq -r 'keys_unsorted[] | "\(.)\t/drv/\(.).drv"' "$v" >"$envs"
eq "environment lookup" /drv/2026.2.1.drv "$(environment_drv "$envs" 2026.2.1)"
if environment_drv "$envs" 2026 >/dev/null; then echo "FAIL: partial version matched" >&2; exit 1; fi
tool_table=$tmp/hub/tools
jq -r 'to_entries[] | .key as $v | .value.tools | keys_unsorted[] | "\($v)\t\(ascii_downcase)\t/drv/\($v)/\(ascii_downcase).drv"' "$v" >"$tool_table"
# What launcher.nix writes for a tool nixpkgs's config doesn't allow.
sed -i "s|/drv/2027.1-1.0-beta/driverstation.drv|unfree:first-driverstation|" "$tool_table"
eq "tool lookup" /drv/2026.2.1/shuffleboard.drv "$(tool_drv "$tool_table" 2026.2.1 shuffleboard)"
if tool_drv "$tool_table" 2027.1-1.0-beta shuffleboard >/dev/null; then echo "FAIL: tool of another version" >&2; exit 1; fi
eq "a tool's versions, newest first" "2027.1-1.0-beta 2026.2.1" "$(tool_versions "$v" glass | cut -f1 | paste -sd ' ')"
eq "a tool's name and version" "26.0.0 AdvantageScope" "$(tool_versions "$v" advantagescope | cut -f2,3 | tr '\t' ' ')"
run() {
  env PATH="$tmp/bin:$PATH" HOME="$tmp/home" XDG_STATE_HOME="$tmp/xdg" XDG_DATA_HOME="$tmp/xdg-data" \
    WPILIB_VERSIONS="$v" WPILIB_ENVIRONMENTS="$envs" WPILIB_TOOL_TABLE="$tool_table" ZENITY_LOG="$tmp/zenity.log" WPILIB_SEARCH_ROOT="$root" bash "$here/wpilib.sh" "$@" 2>&1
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

out=$(run build "$root/beta")
has "beta pin used as is" "ENTER 2027.1-1.0-beta" "$out"
[[ $out != *"no separate tools"* ]] || { echo "FAIL: beta fell back" >&2; exit 1; }
out=$(cd "$tmp" && run tool glass)
has "tool outside a project: newest, on its own" "RAN 2027.1-1.0-beta glass in $tmp" "$out"
[[ $out != *ENTER* ]] || { echo "FAIL: a tool entered the whole environment" >&2; exit 1; }
out=$(cd "$tmp" && NIX_OFFLINE=1 run tool glass)
has "offline tool uses the saved copy" "couldn't refresh glass from WPILib 2027.1-1.0-beta, using the saved copy" "$out"
has "offline tool still started" "RAN 2027.1-1.0-beta glass" "$out"
if out=$(NIX_OFFLINE=1 run tool glass --version 2026.2.1); then echo "FAIL: offline tool, never saved" >&2; exit 1; fi
has "offline tool error" "couldn't set up glass from WPILib 2026.2.1" "$out"
if out=$(cd "$tmp" && run tool driverstation); then echo "FAIL: started an unfree tool nixpkgs doesn't allow" >&2; exit 1; fi
has "says how to allow an unfree tool" 'add "first-driverstation" to nixpkgs.config.allowUnfreePredicate' "$out"
out=$(run tool Shuffleboard "$root/rio" -- --x "a b")
has "tool of the project's version, in it" "RAN 2026.2.1 shuffleboard in $root/rio" "$out"
has "tool args" $'ARG --x\nARG a b' "$out"
rm -f "$tmp/zenity.log"
out=$(ZENITY_PICK=2026.2.1 run tool glass "$root/beta" --pick)
has "picked version started" "RAN 2026.2.1 glass" "$out"
picker=$(grep -- --list "$tmp/zenity.log")
has "picker: project's version first, then newest first" \
  "2027.1-1.0-beta 2027.1-1.0-beta (this project) 2027.1-1.0-beta 2026.2.1 2026.2.1 2026.2.1" "$picker"
grep -q -- --progress "$tmp/zenity.log" || { echo "FAIL: no progress window from the app entry" >&2; exit 1; }
if ZENITY_PICK='' run tool glass --pick >/dev/null; then :; else echo "FAIL: cancelling the picker is an error" >&2; exit 1; fi
if run build "$root/rio" --pick >/dev/null; then echo "FAIL: --pick outside tool" >&2; exit 1; fi
if out=$(run tool shuffleboard "$root/beta"); then echo "FAIL: 2027 has no Shuffleboard" >&2; exit 1; fi
has "unknown tool" "WPILib 2027.1-1.0-beta has no tool 'shuffleboard'; it has: glass" "$out"
if run tool >/dev/null; then echo "FAIL: tool without a name" >&2; exit 1; fi
out=$(run tools --version 2026.2.1)
has "tools listed" "advantagescope           AdvantageScope           26.0.0" "$out"
out=$(cd "$root/rio" && run tools)
has "tools of the project's version" "tools of WPILib 2026.2.1" "$out"

echo "all wpilib tests passed"
