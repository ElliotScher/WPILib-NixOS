# shellcheck shell=bash
# Runs any WPILib robot project with any published 2026+ WPILib toolset (VS
# Code extension, JDK and tools), or one of a version's tools. With no
# arguments it opens a graphical picker.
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
tool_pick=
state=${XDG_STATE_HOME:-$HOME/.local/state}/wpilib-launcher
# Not .../wpilib: WPILib 2027 keeps its own files there.
data=${XDG_DATA_HOME:-$HOME/.local/share}/wpilib-launcher
versions=$WPILIB_VERSIONS

usage() {
  cat <<'USAGE'
Usage: wpilib                  pick a project, version and action in a window
       wpilib ACTION [PROJECT] [--version V] [-- GRADLE ARGS...]
       wpilib tool TOOL [PROJECT] [--version V | --pick] [-- TOOL ARGS...]
       wpilib versions         list the WPILib versions available
       wpilib tools [--version V]   list a version's tools
       wpilib projects         list the robot projects found

Actions: code, sim, build, deploy, shell
PROJECT defaults to the current directory, V to the version it pins (for a
tool outside a project: the newest version). --pick asks which version, in a
window.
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

# save_profile PROFILE WHAT COMMAND...: runs COMMAND, which downloads WHAT into
# the saved profile PROFILE; that also keeps it from being garbage collected.
# If it fails (offline at an event, say), the copy saved last time is used.
save_profile() {
  local profile=$1 what=$2 log pid
  shift 2
  mkdir -p "$(dirname "$profile")"
  log=$(mktemp)
  "$@" >"$log" 2>&1 &
  pid=$!
  if [ -n "$gui" ]; then
    tail --pid="$pid" -f /dev/null |
      zenity --progress --pulsate --auto-close --no-cancel --title=WPILib \
        --text="Getting $what ready..." || true
  else
    say "getting $what ready..."
  fi
  if wait "$pid"; then
    # Old generations would pin outdated copies forever.
    nix --extra-experimental-features "nix-command flakes" profile wipe-history --profile "$profile" >/dev/null 2>&1 || true
  elif [ -e "$profile" ]; then
    say "couldn't refresh $what, using the saved copy"
  else
    tail -n 15 "$log" >&2
    local reason
    reason=$(tail -n 5 "$log")
    rm -f "$log"
    die "couldn't set up $what:"$'\n'"$reason"
  fi
  rm -f "$log"
}

# prepare VERSION: the version's environment, saved in $state/VERSION.
prepare() {
  local drv
  drv=$(environment_drv "$WPILIB_ENVIRONMENTS" "$1")
  save_profile "$state/$1" "WPILib $1" nix_develop --profile "$state/$1" "$drv^*" --command true
}

# prepare_tool VERSION COMMAND: just that tool, saved in $state/tools - so
# starting Glass doesn't download the version's JDK and VS Code extensions.
prepare_tool() {
  local drv profile=$state/tools/$1/$2
  drv=$(tool_drv "$WPILIB_TOOL_TABLE" "$1" "$2") || die "WPILib $1 has no tool '$2'"
  case $drv in unfree:*)
    die "$2 is unfree, and your nixpkgs doesn't allow it: add \"${drv#unfree:}\" to nixpkgs.config.allowUnfreePredicate (see the README)" ;;
  esac
  save_profile "$profile" "$2 from WPILib $1" \
    nix --extra-experimental-features "nix-command flakes" build --no-link --profile "$profile" "$drv^*"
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
      # The extension's Start Tool menu only looks in its WPILib home.
      local home
      if home=$(extension_home "$WPILIB_EXTENSIONS" "${version%%.*}"); then
        # shellcheck disable=SC2086 # one word per tool
        sync_home_tools "$home" "$WPILIB_TOOLS" $WPILIB_TOOL_NAMES ||
          say "$home/tools belongs to another WPILib install, so Start Tool will open its tools"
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

launch() { # ACTION PROJECT VERSION-OR-EMPTY [GRADLE ARGS... | TOOL [TOOL ARGS...]]
  local action=$1 project=$2 version=$3 pin="" pin_tools="" pin_jdk jdk is_project=""
  shift 3
  [ -d "$project" ] || die "no such directory: $project"
  project=$(realpath -- "$project")
  # A tool can be started anywhere; it then just uses the newest version.
  if [ -f "$project/.wpilib/wpilib_preferences.json" ]; then
    is_project=1
  elif [ "$action" != tool ]; then
    die "not a WPILib project: $project"
  fi
  if [ -n "$is_project" ]; then pin=$(project_pin "$project") || pin=; fi
  if [ -n "$pin" ]; then pin_tools=$(resolve_version "$versions" "$pin") || pin_tools=; fi
  if [ "$action" = tool ] && [ -n "$tool_pick" ] && [ -z "$version" ]; then
    gui=1 # started from its app entry: show progress and errors in windows
    version=$(pick_tool_version "${1:-}" "$pin_tools") || exit 0
  fi

  if [ -z "$version" ] && [ "$action" = tool ] && [ -z "$pin_tools" ]; then
    version=$(newest_version "$versions")
  elif [ -z "$version" ]; then
    [ -n "$pin" ] || die "couldn't find a GradleRIO version in $project - pick one with --version"
    [ -n "$pin_tools" ] || die "there are no tools for WPILib $pin - pick a version with --version"
    version=$pin_tools
    if [ "$version" != "$pin" ]; then say "no separate tools for WPILib $pin, using $version"; fi
  fi
  jdk=$(version_jdk "$versions" "$version") || die "unknown WPILib version: $version (see: wpilib versions)"

  if [ "$action" = tool ]; then
    version_tools "$versions" "$version" | cut -f1 | grep -qxF -- "${1:-}" ||
      die "WPILib $version has no tool '${1:-}'; it has: $(version_tools "$versions" "$version" | cut -f1 | paste -sd ' ')"
  elif [ -n "$pin_tools" ]; then
    pin_jdk=$(version_jdk "$versions" "$pin_tools")
    if [ "$pin_jdk" != "$jdk" ]; then
      local warning="${project##*/} is pinned to WPILib $pin (JDK $pin_jdk), but $version uses JDK $jdk. Builds will probably fail."
      say "warning: $warning"
      if [ -n "$gui" ]; then zenity --warning --title=WPILib --no-markup --text="$warning" || true; fi
    fi
  fi

  if [ -n "$is_project" ]; then remember_recent "$state/recent" "$project"; fi
  if [ "$action" = tool ]; then
    local tool=$1
    shift
    prepare_tool "$version" "$tool"
    cd "$project"
    exec "$state/tools/$version/$tool/bin/$tool" "$@"
  fi
  if [ -n "$gui" ] && [ "$action" != code ] && [ "$action" != tool ]; then
    exec kgx --title="WPILib: $action ${project##*/}" --working-directory="$project" -- \
      "$self" "$action" "$project" --version "$version" --hold
  fi
  prepare "$version"
  nix_develop "$state/$version" --command "$self" __inside "$action" "$project" "$version" "$@"
}

# pick_tool_version COMMAND [PREFERRED]: asks which version of the tool COMMAND
# to start, newest first - PREFERRED (the project's version) at the top. Prints
# the version; fails if nothing was picked.
pick_tool_version() {
  local command=$1 preferred=${2:-} name version tool_version line
  local -a rows=() lines=()
  gui=1
  mapfile -t lines < <(tool_versions "$versions" "$command")
  [ -n "${lines[0]:-}" ] || die "no WPILib version has a tool '$command'"
  name=$(cut -f3 <<<"${lines[0]}")
  for line in "${lines[@]}"; do
    IFS=$'\t' read -r version tool_version _ <<<"$line"
    if [ "$version" = "$preferred" ]; then
      rows=("$version" "$version (this project)" "$tool_version" "${rows[@]}")
    else
      rows+=("$version" "$version" "$tool_version")
    fi
  done
  version=$(zenity --list --title="$name" --text="Which WPILib version of $name?" \
    --width=420 --height=440 --column=version --column="WPILib version" --column="$name version" \
    --hide-column=1 --print-column=1 "${rows[@]}") || return 1
  [ -n "$version" ] || return 1
  echo "$version"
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
    --add-combo="Action" --combo-values="Open in VS Code|Simulate|Build|Deploy to robot|Terminal|Open a tool") || exit 0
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
    "Open a tool") action=tool ;;
    *) die "unexpected choice: $choice" ;;
  esac
  if [ "$action" = tool ]; then
    local tools_version=${version:-${match:-$(newest_version "$versions")}} tool
    local -a tool_rows=()
    mapfile -t tool_rows < <(version_tools "$versions" "$tools_version" | tr '\t' '\n')
    [ -n "${tool_rows[0]:-}" ] || die "WPILib $tools_version has no tools"
    tool=$(zenity --list --title=WPILib --text="Which tool, from WPILib $tools_version?" \
      --width=420 --height=420 --column=command --column=Tool --column=Version \
      --hide-column=1 --print-column=1 "${tool_rows[@]}") || exit 0
    [ -n "$tool" ] || exit 0
    launch tool "$project" "$version" "$tool"
    return
  fi
  launch "$action" "$project" "$version"
}

# list_tools [PROJECT] [--version V]: a version's tools, by default those of
# the version PROJECT (or the current directory) pins, or else the newest.
list_tools() {
  local project=. version="" pin
  while [ $# -gt 0 ]; do
    case "$1" in
      --version) [ $# -ge 2 ] || die "--version needs a value"; version=$2; shift ;;
      --version=*) version=${1#*=} ;;
      -*) usage >&2; exit 2 ;;
      *) project=$1 ;;
    esac
    shift
  done
  if [ -z "$version" ]; then
    if pin=$(project_pin "$project"); then version=$(resolve_version "$versions" "$pin") || version=; fi
    if [ -z "$version" ]; then version=$(newest_version "$versions"); fi
  fi
  version_jdk "$versions" "$version" >/dev/null || die "unknown WPILib version: $version (see: wpilib versions)"
  say "tools of WPILib $version (start one with: wpilib tool COMMAND)"
  version_tools "$versions" "$version" | while IFS=$'\t' read -r command name tool_version; do
    printf '%-24s %-24s %s\n' "$command" "$name" "$tool_version"
  done
}

main() {
  local action=${1:-} project="" version="" hold="" status=0
  local -a gradle_args=() extra=()
  if [ "$action" = __inside ]; then
    shift
    inside "$@"
    return
  fi
  case "$action" in -h | --help | help) usage; return ;; esac
  case "$action" in
    "") pick; return ;;
    versions) jq -r 'to_entries[] | "\(.key)\tJDK \(.value.jdk)"' "$versions"; return ;;
    tools) shift; list_tools "$@"; return ;;
    projects)
      find_projects "$WPILIB_SEARCH_ROOT" | while IFS= read -r project; do
        printf '%s\t%s\n' "$(project_pin "$project" || echo unknown)" "$project"
      done
      return
      ;;
    code | sim | build | deploy | shell) shift ;;
    tool)
      shift
      if [ $# -eq 0 ] || [[ $1 == -* ]]; then usage >&2; exit 2; fi
      extra=("$(tr '[:upper:]' '[:lower:]' <<<"$1")")
      shift
      ;;
    *) usage >&2; exit 2 ;;
  esac
  while [ $# -gt 0 ]; do
    case "$1" in
      --version) [ $# -ge 2 ] || die "--version needs a value"; version=$2; shift ;;
      --version=*) version=${1#*=} ;;
      --hold) hold=1 ;; # set by the picker: keep the terminal open at the end
      --pick) [ "$action" = tool ] || { usage >&2; exit 2; }; tool_pick=1 ;; # ask which version
      --) shift; gradle_args=("$@"); break ;;
      -*) usage >&2; exit 2 ;;
      *) [ -z "$project" ] || { usage >&2; exit 2; }; project=$1 ;;
    esac
    shift
  done
  if [ ${#gradle_args[@]} -gt 0 ]; then
    case "$action" in code | shell) die "'$action' doesn't take Gradle arguments" ;; esac
  fi
  if [ -z "$hold" ] || [ "$action" = shell ] || [ "$action" = tool ]; then
    launch "$action" "${project:-.}" "$version" "${extra[@]}" "${gradle_args[@]}"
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
