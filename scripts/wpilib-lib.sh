# shellcheck shell=bash
# Pure helpers for scripts/wpilib.sh (tested by scripts/test-wpilib.sh).
# VERSIONS below is always the path to nix/versions.json, oldest first.

# project_pin DIR: the GradleRIO version pinned in DIR's Gradle build file.
project_pin() {
  local f pin
  for f in "$1/build.gradle" "$1/build.gradle.kts"; do
    [ -f "$f" ] || continue
    pin=$(sed -nE "s/^[[:space:]]*id[[:space:](]*[\"'](edu\.wpi\.first|org\.wpilib)\.GradleRIO[\"'][[:space:])]*version[[:space:](]*[\"']([^\"']+)[\"'].*/\2/p" "$f" | head -n1)
    if [ -n "$pin" ]; then
      echo "$pin"
      return 0
    fi
  done
  return 1
}

# project_language DIR: "cpp" or "java".
project_language() {
  local lang
  lang=$(jq -r '.currentLanguage // "java"' "$1/.wpilib/wpilib_preferences.json" 2>/dev/null) || lang=java
  if [ "$lang" = cpp ]; then echo cpp; else echo java; fi
}

list_versions() { # VERSIONS
  jq -r 'keys_unsorted[]' "$1"
}

version_jdk() { # VERSIONS VERSION
  jq -er --arg v "$2" '.[$v].jdk // empty' "$1"
}

# environment_drv TABLE VERSION: the derivation of VERSION's environment.
environment_drv() {
  local version drv
  while IFS=$'\t' read -r version drv; do
    if [ "$version" = "$2" ]; then echo "$drv"; return 0; fi
  done <"$1"
  return 1
}

# resolve_version VERSIONS PIN: the toolset for PIN - itself if published,
# otherwise the newest of the same season.
resolve_version() {
  jq -er --arg v "$2" '
    if has($v) then $v
    else [keys_unsorted[] | select(startswith(($v | split(".")[0]) + "."))] | last // empty
    end' "$1"
}

# find_projects ROOT: every robot project directory under ROOT, except copies in
# hidden (generated) and build directories.
find_projects() {
  find "$1" -mindepth 1 \( -name node_modules -o -name build -o -name '.*' ! -name .wpilib \) -prune \
    -o -path '*/.wpilib/wpilib_preferences.json' -printf '%h\n' 2>/dev/null |
    sed 's|/\.wpilib$||' | sort
}

# recent_first FILE: stdin's lines, those listed in FILE first, in its order.
recent_first() {
  local all line
  all=$(cat)
  if [ -f "$1" ]; then
    while IFS= read -r line; do
      if grep -qxF -- "$line" <<<"$all"; then printf '%s\n' "$line"; fi
    done <"$1"
    grep -vxFf "$1" <<<"$all" || true
  else
    printf '%s\n' "$all"
  fi
}

# remember_recent FILE PROJECT: moves PROJECT to the top of FILE.
remember_recent() {
  local old=""
  mkdir -p "$(dirname "$1")"
  if [ -f "$1" ]; then old=$(grep -vxF -- "$2" "$1" | head -n 49) || true; fi
  printf '%s\n' "$2" ${old:+"$old"} >"$1"
}

# gradle_task ACTION LANGUAGE PIN: Java projects simulate with `run` from
# GradleRIO 2027.0.0-alpha-7 on, where simulateJava was removed.
gradle_task() {
  case "$1:$2:$3" in
    sim:cpp:*) echo simulateNative ;;
    sim:*: | sim:*:202[0-6].* | sim:*:2027.0.0-alpha-[1-6]) echo simulateJava ;;
    sim:*) echo run ;;
    *) echo "$1" ;;
  esac
}

# sync_extensions SOURCE TARGET SHARED: fills the writable TARGET with links to
# the extensions in SOURCE, keeping any the user installed there themselves.
# SHARED holds writable copies that several versions can link to.
sync_extensions() {
  local source=$1 target=$2 shared=$3 entry name real copy
  mkdir -p "$target"
  if [ "$(cat "$target/.wpilib-source" 2>/dev/null)" = "$source" ]; then return 0; fi
  find "$target" -mindepth 1 -maxdepth 1 -type l -delete
  # VS Code rebuilds its index by scanning the directory.
  rm -f "$target/extensions.json" "$target/.obsolete"
  for entry in "$source"/*; do
    name=${entry##*/}
    case "$name" in
      extensions.json) ;;
      vscjava.vscode-java-debug)
        # Writes into its own install directory, and breaks if its real path
        # isn't where VS Code loaded it from (NixOS/nixpkgs#394692).
        rm -rf "${target:?}/$name"
        cp -rL --no-preserve=mode "$entry" "$target/$name"
        ;;
      ms-vscode.cpptools)
        # Has to be able to chmod its own binaries, but at over 1 GB a copy
        # per version would add up.
        real=$(readlink -f "$entry")
        copy=$shared/$(sha256sum <<<"$real" | cut -c1-16)
        if [ ! -d "$copy" ]; then
          rm -rf "$copy.tmp"
          mkdir -p "$shared"
          cp -rL "$real" "$copy.tmp"
          chmod -R u+w "$copy.tmp"
          mv "$copy.tmp" "$copy"
        fi
        ln -sfn "$copy" "$target/$name"
        ;;
      *) ln -sfn "$(readlink -f "$entry")" "$target/$name" ;;
    esac
  done
  echo "$source" >"$target/.wpilib-source"
}

# prune_shared DATA: deletes shared copies no version links to any more.
prune_shared() {
  local copy
  for copy in "$1"/shared/*; do
    [ -d "$copy" ] || continue
    if [ -z "$(find "$1"/*/extensions -maxdepth 1 -lname "$copy" -print -quit)" ]; then rm -rf "$copy"; fi
  done
}
