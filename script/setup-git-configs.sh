#!/usr/bin/env bash
# setup-git-configs.sh - manage profile-based Git identities.
#
# Each profile is a small Git config file holding user.name and user.email.
# The global Git config includes it with includeIf rules that match a folder
# (gitdir:) or a remote URL (hasconfig:remote.*.url:). All changes go through
# `git config`; the script never overwrites the global config, never installs
# software, and never sets anything but the identity and the include paths.
#
# Runs under bash 3.2 (macOS default) and bash 5.

set -euo pipefail

PROG="${0##*/}"
MIN_REMOTE_GIT_MAJOR=2
MIN_REMOTE_GIT_MINOR=36
DRY_RUN=0
BACKUP_DONE=0

usage() {
  cat <<EOF
Usage:
  $PROG add <profile> [--name <name>] [--email <email>]
                      [--dir <folder>]... [--remote <pattern>]... [--dry-run]
  $PROG list
  $PROG remove <profile> [--dry-run]
  $PROG help | -h | --help

Commands:
  add       Create or update a profile and include it for each rule.
  list      Show every managed profile with its identity and rules.
  remove    Delete a profile's include rules and its profile file.
  help      Show this help.

Options:
  --name <name>       user.name for the profile.
  --email <email>     user.email for the profile (must contain @).
  --dir <folder>      Use the profile in every repository below <folder>.
                      Absolute or starting with ~/; a trailing / is added.
                      Repeatable.
  --remote <pattern>  Use the profile in every repository with a remote URL
                      matching <pattern>, e.g. 'git@github.com:acme/**'.
                      Needs Git ${MIN_REMOTE_GIT_MAJOR}.${MIN_REMOTE_GIT_MINOR} or newer. Repeatable.
  --dry-run           Print the planned changes and write nothing.
  -h, --help          Show this help.

Profiles are stored in \${XDG_CONFIG_HOME:-~/.config}/git/profiles/<profile>.gitconfig.
Missing values are prompted for when stdin is a terminal; otherwise they
are an error.
EOF
}

die() {
  printf '%s: error: %s\n' "$PROG" "$*" >&2
  exit 1
}

usage_error() {
  printf '%s: error: %s\n' "$PROG" "$*" >&2
  printf "Run '%s help' for usage.\n" "$PROG" >&2
  exit 1
}

# Fail unless git is on PATH.
require_git() {
  command -v git >/dev/null 2>&1 ||
    die "git was not found on PATH. Install Git first; this script does not install software."
}

# Fail unless git is new enough for remote rules (hasconfig:remote.*.url:).
require_remote_git() {
  local version major minor
  version="$(git --version 2>/dev/null || true)"
  major="$(printf '%s\n' "$version" | sed -n 's/^git version \([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1/p')"
  minor="$(printf '%s\n' "$version" | sed -n 's/^git version \([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\2/p')"
  if [ -z "$major" ] || [ -z "$minor" ]; then
    die "cannot read the Git version from '$version'; remote rules need Git $MIN_REMOTE_GIT_MAJOR.$MIN_REMOTE_GIT_MINOR or newer"
  fi
  if [ "$major" -lt "$MIN_REMOTE_GIT_MAJOR" ] ||
    { [ "$major" -eq "$MIN_REMOTE_GIT_MAJOR" ] && [ "$minor" -lt "$MIN_REMOTE_GIT_MINOR" ]; }; then
    die "remote rules need Git $MIN_REMOTE_GIT_MAJOR.$MIN_REMOTE_GIT_MINOR or newer; found $major.$minor"
  fi
}

# Run a command that changes files, or only print it under --dry-run.
run() {
  if [ "$DRY_RUN" -eq 1 ]; then
    printf 'would run:'
    printf ' %q' "$@"
    printf '\n'
  else
    "$@"
  fi
}

PROFILE_NAME_RE='^[a-z0-9]+(-[a-z0-9]+)*$'

# Folder (gitdir:) and remote (hasconfig:) rules of the profile being added.
# Counters stand in for ${#array[@]} so empty arrays are safe on bash 3.2.
DIRS=()
DIR_COUNT=0
REMOTES=()
REMOTE_COUNT=0

has_newline() {
  case "$1" in
    *$'\n'*) return 0 ;;
  esac
  return 1
}

# Folder holding the managed profile files.
profiles_dir() {
  local base="${XDG_CONFIG_HOME:-}"
  [ -n "$base" ] || base="$HOME/.config"
  printf '%s/git/profiles\n' "$base"
}

# File that `git config --global` writes to: ~/.gitconfig, unless only the
# XDG file ($XDG_CONFIG_HOME/git/config) exists.
global_config_path() {
  local xdg="${XDG_CONFIG_HOME:-}"
  [ -n "$xdg" ] || xdg="$HOME/.config"
  if [ ! -f "$HOME/.gitconfig" ] && [ -f "$xdg/git/config" ]; then
    printf '%s/git/config\n' "$xdg"
  else
    printf '%s/.gitconfig\n' "$HOME"
  fi
}

profile_file() {
  printf '%s/%s.gitconfig\n' "$(profiles_dir)" "$1"
}

validate_profile_name() {
  [[ "$1" =~ $PROFILE_NAME_RE ]] ||
    die "invalid profile name '$1': use lowercase kebab-case, for example acme or my-org"
}

validate_user_name() {
  [ -n "$1" ] || die "invalid name '': the name must not be empty"
  if has_newline "$1"; then
    die "invalid name '$1': the name must be one line"
  fi
}

validate_email() {
  case "$1" in
    *[[:space:]]*) die "invalid email '$1': it must not contain spaces" ;;
    ?*@?*) ;;
    *) die "invalid email '$1': it must contain @" ;;
  esac
}

validate_dir() {
  if has_newline "$1"; then
    die "invalid folder '$1': it must be one line"
  fi
  case "$1" in
    /* | '~/'*) ;;
    *) die "invalid folder '$1': use an absolute path or one starting with ~/" ;;
  esac
}

validate_remote() {
  [ -n "$1" ] || die "invalid remote pattern '': it must not be empty"
  if has_newline "$1"; then
    die "invalid remote pattern '$1': it must be one line"
  fi
}

# Read one line from the terminal; the prompt goes to stderr.
prompt() {
  local reply=""
  read -r -p "$1: " reply || true
  printf '%s' "$reply"
}

# Exit with a usage error unless option $1 has a value.
need_value() {
  [ "$2" -ge 2 ] || usage_error "$1 needs a value"
}

# Set key $2 to $3 in profile file $1 unless it already holds exactly that.
set_profile_value() {
  local file="$1" key="$2" value="$3" current
  current="$(git config --file "$file" --get-all "$key" 2>/dev/null || true)"
  [ "$current" = "$value" ] && return 0
  run git config --file "$file" --replace-all "$key" "$value"
}

# Before the first change to an existing global config in this run, copy
# it to <config>.bak.<timestamp> next to it and print the backup's path.
backup_once() {
  local config backup stamp n
  [ "$BACKUP_DONE" -eq 0 ] || return 0
  BACKUP_DONE=1
  config="$(global_config_path)"
  [ -f "$config" ] || return 0
  stamp="$(date +%Y%m%d-%H%M%S)"
  backup="$config.bak.$stamp"
  n=1
  while [ -e "$backup" ]; do
    backup="$config.bak.$stamp-$n"
    n=$((n + 1))
  done
  run cp -p "$config" "$backup"
  if [ "$DRY_RUN" -eq 1 ]; then
    printf 'Would back up %s to %s\n' "$config" "$backup"
  else
    printf 'Backup: %s\n' "$backup"
  fi
}

# Add includeIf.<condition>.path = <file> to the global config unless present.
ensure_include() {
  local condition="$1" file="$2" key existing
  key="includeIf.$condition.path"
  existing="$(git config --global --get-all "$key" 2>/dev/null || true)"
  if [ -n "$existing" ] && printf '%s\n' "$existing" | grep -Fxq -- "$file"; then
    printf 'Rule already present: %s\n' "$condition"
    return 0
  fi
  backup_once
  run git config --global --add "$key" "$file"
  if [ "$DRY_RUN" -eq 1 ]; then
    printf 'Would add rule: %s (in %s)\n' "$condition" "$(global_config_path)"
  else
    printf 'Added rule: %s (in %s)\n' "$condition" "$(global_config_path)"
  fi
}

cmd_add() {
  local profile="" name="" email="" reply i
  local missing=""

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --name)
        need_value "$1" "$#"
        name="$2"
        shift 2
        ;;
      --name=*)
        name="${1#*=}"
        shift
        ;;
      --email)
        need_value "$1" "$#"
        email="$2"
        shift 2
        ;;
      --email=*)
        email="${1#*=}"
        shift
        ;;
      --dir)
        need_value "$1" "$#"
        DIRS[DIR_COUNT]="$2"
        DIR_COUNT=$((DIR_COUNT + 1))
        shift 2
        ;;
      --dir=*)
        DIRS[DIR_COUNT]="${1#*=}"
        DIR_COUNT=$((DIR_COUNT + 1))
        shift
        ;;
      --remote)
        need_value "$1" "$#"
        REMOTES[REMOTE_COUNT]="$2"
        REMOTE_COUNT=$((REMOTE_COUNT + 1))
        shift 2
        ;;
      --remote=*)
        REMOTES[REMOTE_COUNT]="${1#*=}"
        REMOTE_COUNT=$((REMOTE_COUNT + 1))
        shift
        ;;
      --dry-run)
        DRY_RUN=1
        shift
        ;;
      -h | --help)
        usage
        return 0
        ;;
      -*)
        usage_error "unknown option for add: $1"
        ;;
      *)
        [ -z "$profile" ] || usage_error "unexpected argument: $1"
        profile="$1"
        shift
        ;;
    esac
  done

  # Prompt only for missing values, and only on a terminal.
  if [ -t 0 ]; then
    [ -n "$profile" ] || profile="$(prompt "Profile name (for example acme)")"
    [ -n "$name" ] || name="$(prompt "user.name for '$profile'")"
    [ -n "$email" ] || email="$(prompt "user.email for '$profile'")"
    if [ $((DIR_COUNT + REMOTE_COUNT)) -eq 0 ]; then
      reply="$(prompt "Folder for '$profile' (absolute or ~/..., empty to skip)")"
      if [ -n "$reply" ]; then
        DIRS[DIR_COUNT]="$reply"
        DIR_COUNT=$((DIR_COUNT + 1))
      fi
      reply="$(prompt "Remote URL pattern for '$profile' (empty to skip)")"
      if [ -n "$reply" ]; then
        REMOTES[REMOTE_COUNT]="$reply"
        REMOTE_COUNT=$((REMOTE_COUNT + 1))
      fi
    fi
  fi

  [ -n "$profile" ] || missing="$missing <profile>"
  [ -n "$name" ] || missing="$missing --name"
  [ -n "$email" ] || missing="$missing --email"
  [ $((DIR_COUNT + REMOTE_COUNT)) -gt 0 ] || missing="$missing --dir/--remote"
  if [ -n "$missing" ]; then
    die "missing value(s):$missing. Give them as arguments, or run in a terminal to be prompted."
  fi

  # Validate everything before the first write.
  validate_profile_name "$profile"
  validate_user_name "$name"
  validate_email "$email"
  i=0
  while [ "$i" -lt "$DIR_COUNT" ]; do
    validate_dir "${DIRS[i]}"
    case "${DIRS[i]}" in
      */) ;;
      *) DIRS[i]="${DIRS[i]}/" ;;
    esac
    i=$((i + 1))
  done
  i=0
  while [ "$i" -lt "$REMOTE_COUNT" ]; do
    validate_remote "${REMOTES[i]}"
    i=$((i + 1))
  done
  [ "$REMOTE_COUNT" -eq 0 ] || require_remote_git

  local file dir
  file="$(profile_file "$profile")"
  dir="$(profiles_dir)"
  [ -d "$dir" ] || run mkdir -p "$dir"
  set_profile_value "$file" user.name "$name"
  set_profile_value "$file" user.email "$email"
  i=0
  while [ "$i" -lt "$DIR_COUNT" ]; do
    ensure_include "gitdir:${DIRS[i]}" "$file"
    i=$((i + 1))
  done
  i=0
  while [ "$i" -lt "$REMOTE_COUNT" ]; do
    ensure_include "hasconfig:remote.*.url:${REMOTES[i]}" "$file"
    i=$((i + 1))
  done
  if [ "$DRY_RUN" -eq 1 ]; then
    printf "Dry run: profile '%s' would be stored in %s; nothing was written.\n" "$profile" "$file"
  else
    printf "Profile '%s' is stored in %s\n" "$profile" "$file"
  fi
}

# Print the condition of every global includeIf entry whose path is $1,
# one per line. Managed entries are recognized by that path (plan D3).
includes_for_file() {
  local entry key value condition
  while IFS= read -r -d '' entry; do
    key="${entry%%$'\n'*}"
    value="${entry#*$'\n'}"
    [ "$value" = "$1" ] || continue
    condition="${key#includeif.}"
    condition="${condition%.path}"
    printf '%s\n' "$condition"
  done < <(git config --global -z --get-regexp '^includeif\..*\.path$' 2>/dev/null || true)
}

# Print the managed profile names whose include exists but whose file is gone.
orphaned_profiles() {
  local dir="$1" entry value name
  while IFS= read -r -d '' entry; do
    value="${entry#*$'\n'}"
    case "$value" in
      "$dir"/*.gitconfig) ;;
      *) continue ;;
    esac
    [ -f "$value" ] && continue
    name="${value#"$dir"/}"
    printf '%s\n' "${name%.gitconfig}"
  done < <(git config --global -z --get-regexp '^includeif\..*\.path$' 2>/dev/null || true) |
    LC_ALL=C sort -u
}

describe_rule() {
  case "$1" in
    gitdir:*) printf 'folder %s\n' "${1#gitdir:}" ;;
    'hasconfig:remote.*.url:'*) printf 'remote %s\n' "${1#hasconfig:remote.\*.url:}" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

print_rules() {
  local rules condition
  rules="$(includes_for_file "$1")"
  if [ -z "$rules" ]; then
    printf '  rule:  (none)\n'
    return 0
  fi
  while IFS= read -r condition; do
    printf '  rule:  %s\n' "$(describe_rule "$condition")"
  done <<<"$rules"
}

cmd_list() {
  local dir file name found=0
  case "${1:-}" in
    -h | --help)
      usage
      return 0
      ;;
  esac
  [ "$#" -eq 0 ] || usage_error "list takes no arguments"
  dir="$(profiles_dir)"
  for file in "$dir"/*.gitconfig; do
    [ -f "$file" ] || continue
    found=1
    name="${file##*/}"
    printf '%s\n' "${name%.gitconfig}"
    printf '  name:  %s\n' "$(git config --file "$file" --get user.name 2>/dev/null || true)"
    printf '  email: %s\n' "$(git config --file "$file" --get user.email 2>/dev/null || true)"
    print_rules "$file"
  done
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    found=1
    printf '%s (profile file missing)\n' "$name"
    print_rules "$dir/$name.gitconfig"
  done < <(orphaned_profiles "$dir")
  [ "$found" -eq 1 ] || printf 'No profiles in %s\n' "$dir"
}

# Escape $1 for use as an extended regular expression.
regex_escape() {
  printf '%s' "$1" | sed 's/[][\\.*^$+?(){}|]/\\&/g'
}

# True if section includeIf.<$1> holds any key other than path = $2.
section_has_other_keys() {
  local condition="$1" file="$2" entry key value
  while IFS= read -r -d '' entry; do
    case "$entry" in
      *$'\n'*)
        key="${entry%%$'\n'*}"
        value="${entry#*$'\n'}"
        ;;
      *)
        key="$entry"
        value=""
        ;;
    esac
    case "$key" in
      "includeif.$condition."*) ;;
      *) continue ;;
    esac
    if [ "$key" = "includeif.$condition.path" ] && [ "$value" = "$file" ]; then
      continue
    fi
    return 0
  done < <(git config --global -z --list 2>/dev/null || true)
  return 1
}

# Delete the include of $2 under condition $1; drop the section if empty.
remove_include() {
  local condition="$1" file="$2" pattern
  pattern="^$(regex_escape "$file")\$"
  backup_once
  if section_has_other_keys "$condition" "$file"; then
    run git config --global --unset-all "includeIf.$condition.path" "$pattern"
  elif ! run git config --global --remove-section "includeIf.$condition"; then
    # Fallback for Git versions that reject the section name (plan risk).
    run git config --global --unset-all "includeIf.$condition.path" "$pattern"
  fi
  if [ "$DRY_RUN" -eq 1 ]; then
    printf 'Would remove rule: %s\n' "$condition"
  else
    printf 'Removed rule: %s\n' "$condition"
  fi
}

cmd_remove() {
  local profile="" file rules condition
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --dry-run)
        DRY_RUN=1
        shift
        ;;
      -h | --help)
        usage
        return 0
        ;;
      -*)
        usage_error "unknown option for remove: $1"
        ;;
      *)
        [ -z "$profile" ] || usage_error "unexpected argument: $1"
        profile="$1"
        shift
        ;;
    esac
  done
  [ -n "$profile" ] || usage_error "remove needs a profile name"
  validate_profile_name "$profile"

  file="$(profile_file "$profile")"
  rules="$(includes_for_file "$file")"
  if [ -z "$rules" ] && [ ! -e "$file" ]; then
    die "profile '$profile' not found (no $file and no include pointing to it)"
  fi
  if [ -n "$rules" ]; then
    while IFS= read -r condition; do
      remove_include "$condition" "$file"
    done <<<"$rules"
  fi
  if [ -e "$file" ]; then
    run rm -f "$file"
  fi
  if [ "$DRY_RUN" -eq 1 ]; then
    printf "Dry run: profile '%s' would be removed; nothing was written.\n" "$profile"
  else
    printf "Removed profile '%s'\n" "$profile"
  fi
}

main() {
  if [ "$#" -eq 0 ]; then
    usage
    return 0
  fi

  local command="$1"
  shift
  case "$command" in
    help | -h | --help)
      usage
      ;;
    add)
      require_git
      cmd_add "$@"
      ;;
    list)
      require_git
      cmd_list "$@"
      ;;
    remove)
      require_git
      cmd_remove "$@"
      ;;
    *)
      usage_error "unknown command: $command"
      ;;
  esac
}

main "$@"
