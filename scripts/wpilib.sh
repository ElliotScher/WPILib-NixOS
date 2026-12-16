# shellcheck shell=bash
# Runs any WPILib robot project with any published 2026+ WPILib toolset (VS
# Code extension + JDK). With no arguments it opens a graphical picker.
#
# The version only picks the *tools*: project files are never changed, and the
# code always builds against the GradleRIO version pinned in its build.gradle.
#
# Packaged by nix/launcher.nix, which sets the WPILIB_* variables used here;
# each version's environment is in nix/environments.nix.
set -euo pipefail

# shellcheck source=/dev/null
source "${WPILIB_LIB:-$(dirname "${BASH_SOURCE[0]}")/wpilib-lib.sh}"

self=$(readlink -f "$0")
gui=
state=${XDG_STATE_HOME:-$HOME/.local/state}/wpilib-launcher
# Not .../wpilib: WPILib 2027 keeps its own files there.
data=${XDG_DATA_HOME:-$HOME/.local/share}/wpilib-launcher
versions=$WPILIB_VERSIONS

usage() {
  cat <<'USAGE'
Usage: wpilib                  pick a project, version and action in a window
       wpilib ACTION [PROJECT] [--version V] [-- GRADLE ARGS...]
       wpilib versions         list the WPILib versions available
       wpilib projects         list the robot projects found

Actions: code, sim, build, deploy, shell
PROJECT defaults to the current directory, V to the version it pins.
USAGE
}

# Works whether or not the user has enabled flakes.
nix_develop() { nix --extra-experimental-features "nix-command flakes" develop "$@"; }

say() { echo "wpilib: $*" >&2; }

die() {
  say "$*"
  if [ -n "$gui" ]; then zenity --error --title=WPILib --no-markup --text="$*" || true; fi
  exit 1
}

# prepare VERSION: downloads the version's environment into a saved profile,
# which also keeps it from being garbage collected. If that fails (offline at
# an event, say), the copy saved last time is used.
prepare() {
  local profile=$state/$1 log pid drv
  drv=$(environment_drv "$WPILIB_ENVIRONMENTS" "$1")
  mkdir -p "$state"
  log=$(mktemp)
  nix_develop --profile "$profile" "$drv^*" --command true >"$log" 2>&1 &
  pid=$!
  if [ -n "$gui" ]; then
    tail --pid="$pid" -f /dev/null |
      zenity --progress --pulsate --auto-close --no-cancel --title=WPILib \
        --text="Getting WPILib $1 ready..." || true
  else
    say "getting WPILib $1 ready..."
  fi
  if wait "$pid"; then
    # Old generations would pin outdated copies forever.
    nix --extra-experimental-features "nix-command flakes" profile wipe-history --profile "$profile" >/dev/null 2>&1 || true
  elif [ -e "$profile" ]; then
    say "couldn't refresh WPILib $1, using the saved copy"
  else
    tail -n 15 "$log" >&2
    local reason
    reason=$(tail -n 5 "$log")
    rm -f "$log"
    die "couldn't set up WPILib $1:"$'\n'"$reason"
  fi
  rm -f "$log"
}

# Runs inside the version's devShell.
inside() { # ACTION PROJECT VERSION [GRADLE ARGS...]
  local action=$1 project=$2 version=$3
  shift 3
  # nix develop points these at a throwaway directory.
  unset TMPDIR TMP TEMP TEMPDIR NIX_BUILD_TOP
  export SHELL=$WPILIB_SHELL
  cd "$project"
  case "$action" in
    code)
      # One data directory per version: VS Code runs one instance per data
      # directory, and that instance's environment (so its JDK) is fixed by
      # whoever started it.
      command -v code >/dev/null || die "VS Code (the 'code' command) isn't installed"
      local dir=$data/$version
      mkdir -p "$dir/user-data/User"
      sync_extensions "$WPILIB_EXTENSIONS" "$dir/extensions" "$data/shared"
      prune_shared "$data"
      if [ "$(cat "$dir/settings-source" 2>/dev/null)" != "$WPILIB_SETTINGS" ]; then
        install -m 644 "$WPILIB_SETTINGS" "$dir/user-data/User/settings.json"
        echo "$WPILIB_SETTINGS" >"$dir/settings-source"
      fi
      exec code --user-data-dir "$dir/user-data" --extensions-dir "$dir/extensions" \
        --class=wpilib -n "$project"
      ;;
    shell)
      say "WPILib $version shell, $(java -version 2>&1 | head -n1)"
      # direnv would replace the picked JDK in projects that have an .envrc.
      exec "$SHELL" --rcfile <(echo '[ ! -f ~/.bashrc ] || . ~/.bashrc; _direnv_hook() { :; }') -i
      ;;
    *)
      local pin
      pin=$(project_pin "$project") || pin=
      exec bash ./gradlew "$(gradle_task "$action" "$(project_language "$project")" "$pin")" "$@"
      ;;
  esac
}

launch() { # ACTION PROJECT VERSION-OR-EMPTY [GRADLE ARGS...]
  local action=$1 project=$2 version=$3 pin pin_tools pin_jdk jdk
  shift 3
  [ -d "$project" ] || die "no such directory: $project"
  project=$(realpath -- "$project")
  [ -f "$project/.wpilib/wpilib_preferences.json" ] || die "not a WPILib project: $project"
  pin=$(project_pin "$project") || pin=
  pin_tools=
  if [ -n "$pin" ]; then pin_tools=$(resolve_version "$versions" "$pin") || pin_tools=; fi

  if [ -z "$version" ]; then
    [ -n "$pin" ] || die "couldn't find a GradleRIO version in $project - pick one with --version"
    [ -n "$pin_tools" ] || die "there are no tools for WPILib $pin - pick a version with --version"
    version=$pin_tools
    if [ "$version" != "$pin" ]; then say "no separate tools for WPILib $pin, using $version"; fi
  fi
  jdk=$(version_jdk "$versions" "$version") || die "unknown WPILib version: $version (see: wpilib versions)"

  if [ -n "$pin_tools" ]; then
    pin_jdk=$(version_jdk "$versions" "$pin_tools")
    if [ "$pin_jdk" != "$jdk" ]; then
      local warning="${project##*/} is pinned to WPILib $pin (JDK $pin_jdk), but $version uses JDK $jdk. Builds will probably fail."
      say "warning: $warning"
      if [ -n "$gui" ]; then zenity --warning --title=WPILib --no-markup --text="$warning" || true; fi
    fi
  fi

  remember_recent "$state/recent" "$project"
  if [ -n "$gui" ] && [ "$action" != code ]; then
    exec kgx --title="WPILib: $action ${project##*/}" --working-directory="$project" -- \
      "$self" "$action" "$project" --version "$version" --hold
  fi
  prepare "$version"
  nix_develop "$state/$version" --command "$self" __inside "$action" "$project" "$version" "$@"
}

pick() {
  gui=1
  local -a projects=() rows=() choices=()
  local project pin match choice version action default_label
  mapfile -t projects < <(find_projects "$WPILIB_SEARCH_ROOT" | grep -v /fixtures/ | recent_first "$state/recent")
  [ -n "${projects[0]:-}" ] || die "no robot projects found under $WPILIB_SEARCH_ROOT"
  for project in "${projects[@]}"; do
    pin=$(project_pin "$project") || pin="unknown"
    rows+=("$project" "${project##*/}" "$pin" "${project#"$WPILIB_SEARCH_ROOT"/}")
  done
  project=$(zenity --list --title=WPILib --text="Which project?" --width=760 --height=480 \
    --column=path --column=Project --column="WPILib version" --column=Location \
    --hide-column=1 --print-column=1 "${rows[@]}") || exit 0
  [ -n "$project" ] || exit 0

  mapfile -t choices < <(list_versions "$versions" | tac)
  default_label=
  if pin=$(project_pin "$project") && match=$(resolve_version "$versions" "$pin"); then
    default_label="Match project ($match)"
    choices=("$default_label" "${choices[@]}")
  fi
  choice=$(zenity --forms --title=WPILib --text="${project##*/}" --separator='|' \
    --add-combo="WPILib version" --combo-values="$(IFS='|'; echo "${choices[*]}")" \
    --add-combo="Action" --combo-values="Open in VS Code|Simulate|Build|Deploy to robot|Terminal") || exit 0
  version=${choice%%|*}
  # Nothing selected means the first entry.
  if [ -z "$version" ]; then version=${choices[0]}; fi
  if [ "$version" = "$default_label" ]; then version=; fi
  case "${choice#*|}" in
    "Open in VS Code" | "") action=code ;;
    Simulate) action=sim ;;
    Build) action=build ;;
    "Deploy to robot") action=deploy ;;
    Terminal) action=shell ;;
    *) die "unexpected choice: $choice" ;;
  esac
  launch "$action" "$project" "$version"
}

main() {
  local action=${1:-} project="" version="" hold="" status=0
  local -a gradle_args=()
  if [ "$action" = __inside ]; then
    shift
    inside "$@"
    return
  fi
  case "$action" in -h | --help | help) usage; return ;; esac
  case "$action" in
    "") pick; return ;;
    versions) jq -r 'to_entries[] | "\(.key)\tJDK \(.value.jdk)"' "$versions"; return ;;
    projects)
      find_projects "$WPILIB_SEARCH_ROOT" | while IFS= read -r project; do
        printf '%s\t%s\n' "$(project_pin "$project" || echo unknown)" "$project"
      done
      return
      ;;
    code | sim | build | deploy | shell) shift ;;
    *) usage >&2; exit 2 ;;
  esac
  while [ $# -gt 0 ]; do
    case "$1" in
      --version) [ $# -ge 2 ] || die "--version needs a value"; version=$2; shift ;;
      --version=*) version=${1#*=} ;;
      --hold) hold=1 ;; # set by the picker: keep the terminal open at the end
      --) shift; gradle_args=("$@"); break ;;
      -*) usage >&2; exit 2 ;;
      *) [ -z "$project" ] || { usage >&2; exit 2; }; project=$1 ;;
    esac
    shift
  done
  if [ ${#gradle_args[@]} -gt 0 ]; then
    case "$action" in code | shell) die "'$action' doesn't take Gradle arguments" ;; esac
  fi
  if [ -z "$hold" ] || [ "$action" = shell ]; then
    launch "$action" "${project:-.}" "$version" "${gradle_args[@]}"
    return
  fi
  trap : INT # Ctrl+C stops the robot program, not this window
  (launch "$action" "${project:-.}" "$version" "${gradle_args[@]}") || status=$?
  echo
  if [ "$status" = 0 ]; then echo "Finished."; else echo "Failed (exit code $status)."; fi
  read -rp "Press Enter to close. " || true
  return "$status"
}

main "$@"
