#!/usr/bin/env bash
set -euo pipefail

# Logs gcloud or AWS SSO in with a browser on another device (a phone).
# The CLI login runs detached, so the URL can be relayed to the user and,
# for gcloud, the verification code can be fed back later.
#
# Usage:
#   remote-login.sh start gcloud [gcloud auth login args...]
#   remote-login.sh start gcloud-adc [application-default login args...]
#   remote-login.sh start aws <sso-session>
#   remote-login.sh code <verification-code> [gcloud|gcloud-adc]
#   remote-login.sh status <gcloud|gcloud-adc|aws>
#   remote-login.sh cancel <gcloud|gcloud-adc|aws>

STATE_ROOT="${REMOTE_LOGIN_STATE_DIR:-${TMPDIR:-/tmp}/remote-login-${UID}}"
URL_TIMEOUT_SECONDS=30
FINISH_TIMEOUT_SECONDS=60

# Main entry point
#
# Arguments:
#   $@: subcommand and its arguments
main() {
  local action=${1:-}
  [[ $# -gt 0 ]] && shift
  case "$action" in
    start) start_login "$@" ;;
    code) submit_code "$@" ;;
    status) print_status "$@" ;;
    cancel) cancel_login "$@" ;;
    *) die "usage: remote-login.sh start|code|status|cancel ..." ;;
  esac
}

# Prints a message to stderr and exits with status 1.
#
# Arguments:
#   $1: message
die() {
  echo "ABORT: $1" >&2
  exit 1
}

# Starts a detached login and prints the URL to open.
#
# Arguments:
#   $1: provider, gcloud, gcloud-adc, or aws
#   $@: gcloud extra arguments, or the AWS sso-session name
#
# Outputs:
#   The CLI output up to and including the URL (and the AWS user code)
start_login() {
  local provider=${1:-}
  local dir command=()
  [[ $# -gt 0 ]] && shift
  case "$provider" in
    gcloud) command=(gcloud auth login --no-launch-browser "$@") ;;
    gcloud-adc) command=(gcloud auth application-default login --no-launch-browser "$@") ;;
    aws)
      [[ $# -eq 1 ]] || die "usage: remote-login.sh start aws <sso-session>"
      command=(aws sso login --sso-session "$1" --use-device-code --no-browser)
      ;;
    *) die "provider must be gcloud, gcloud-adc, or aws" ;;
  esac
  dir="$STATE_ROOT/$provider"
  if is_running "$dir"; then
    die "a $provider login is already waiting; finish it or run: cancel $provider"
  fi
  rm -rf "${dir:?}"
  mkdir -p "$dir"
  chmod 700 "$STATE_ROOT" "$dir"
  mkfifo "$dir/input"

  run_detached "$dir" "${command[@]}"

  if ! wait_for has_url "$dir"; then
    cat "$dir/output" >&2
    stop_process "$dir"
    die "no URL within ${URL_TIMEOUT_SECONDS}s"
  fi
  # The AWS user code is printed just after the URL.
  sleep 1
  cat "$dir/output"
}

# Runs a command in the background with its stdin on the state directory's
# pipe, recording its output, pid, and exit status.
#
# Arguments:
#   $1: state directory
#   $@: command and its arguments
run_detached() {
  local dir=$1
  shift
  # Opening the pipe read-write keeps the child from blocking until a writer
  # appears.
  # The single-quoted script expands in the child shell, on purpose.
  # shellcheck disable=SC2016
  nohup bash -c '
    dir=$1
    shift
    exec 3<>"$dir/input"
    "$@" <&3 >"$dir/output" 2>&1 &
    echo $! >"$dir/pid"
    status=0
    wait $! || status=$?
    echo "$status" >"$dir/exit"
  ' remote-login "$dir" "$@" >/dev/null 2>&1 &
  wait_for has_pid "$dir" || die "the login process did not start"
}

# Sends the verification code to the waiting gcloud login and prints the
# result.
#
# Arguments:
#   $1: verification code
#   $2: gcloud or gcloud-adc; needed only when both are waiting
#
# Returns:
#   The exit status of gcloud
submit_code() {
  local code=${1:-} provider=${2:-}
  local dir lines_before
  [[ -n "$code" ]] || die "usage: remote-login.sh code <verification-code> [gcloud|gcloud-adc]"
  [[ -n "$provider" ]] || provider=$(find_waiting_gcloud)
  [[ "$provider" == gcloud || "$provider" == gcloud-adc ]] || die "provider must be gcloud or gcloud-adc"
  dir="$STATE_ROOT/$provider"
  is_running "$dir" || die "no $provider login is waiting; run: start $provider"
  lines_before=$(wc -l <"$dir/output")
  printf '%s\n' "$code" >"$dir/input"
  wait_for has_exit "$dir" "$FINISH_TIMEOUT_SECONDS" ||
    die "gcloud did not finish within ${FINISH_TIMEOUT_SECONDS}s"
  tail -n "+$((lines_before + 1))" "$dir/output"
  return "$(<"$dir/exit")"
}

# Prints the one gcloud provider that is waiting for a code.
#
# Outputs:
#   gcloud or gcloud-adc
#
# Returns:
#   0 when exactly one is waiting; exits with status 1 otherwise
find_waiting_gcloud() {
  local waiting=() provider
  for provider in gcloud gcloud-adc; do
    if is_running "$STATE_ROOT/$provider"; then
      waiting+=("$provider")
    fi
  done
  [[ ${#waiting[@]} -gt 0 ]] || die "no gcloud login is waiting; run: start gcloud"
  [[ ${#waiting[@]} -eq 1 ]] || die "gcloud and gcloud-adc are both waiting; pass the provider after the code"
  echo "${waiting[0]}"
}

# Prints whether a login is waiting, succeeded, or failed.
#
# Arguments:
#   $1: provider, gcloud, gcloud-adc, or aws
#
# Outputs:
#   "waiting", "finished: exit=<n>" with the last output lines, or "dead: ..."
print_status() {
  local provider=${1:-}
  local dir="$STATE_ROOT/$provider"
  [[ -n "$provider" && -d "$dir" ]] || die "no login was started for '$provider'"
  if has_exit "$dir"; then
    echo "finished: exit=$(<"$dir/exit")"
    tail -n 5 "$dir/output"
  elif is_running "$dir"; then
    echo "waiting"
  else
    echo "dead: the process ended without an exit status"
  fi
}

# Stops a waiting login and removes its state.
#
# Arguments:
#   $1: provider, gcloud, gcloud-adc, or aws
#
# Outputs:
#   Prints "cancelled: <provider>"
cancel_login() {
  local provider=${1:-}
  [[ "$provider" == gcloud || "$provider" == gcloud-adc || "$provider" == aws ]] ||
    die "provider must be gcloud, gcloud-adc, or aws"
  local dir="$STATE_ROOT/$provider"
  stop_process "$dir"
  rm -rf "${dir:?}"
  echo "cancelled: $provider"
}

# Kills the login process when it is still running.
#
# Arguments:
#   $1: state directory
stop_process() {
  local dir=$1
  if is_running "$dir"; then
    kill "$(<"$dir/pid")" 2>/dev/null || true
  fi
}

# Tells whether the login process of a state directory is alive.
#
# Arguments:
#   $1: state directory
#
# Returns:
#   0 when alive, 1 otherwise
is_running() {
  local dir=$1
  [[ -s "$dir/pid" && ! -s "$dir/exit" ]] && kill -0 "$(<"$dir/pid")" 2>/dev/null
}

# Tells whether the process id was recorded.
#
# Arguments:
#   $1: state directory
#
# Returns:
#   0 when recorded, 1 otherwise
has_pid() {
  [[ -s "$1/pid" ]]
}

# Tells whether the CLI printed the URL.
#
# Arguments:
#   $1: state directory
#
# Returns:
#   0 when printed, 1 otherwise
has_url() {
  grep -q 'https://' "$1/output" 2>/dev/null
}

# Tells whether the login process ended.
#
# Arguments:
#   $1: state directory
#
# Returns:
#   0 when ended, 1 otherwise
has_exit() {
  [[ -s "$1/exit" ]]
}

# Runs a check once a second until it succeeds or the time runs out.
#
# Arguments:
#   $1: check function
#   $2: state directory
#   $3: timeout in seconds (optional)
#
# Returns:
#   0 when the check succeeded, 1 on timeout
wait_for() {
  local check=$1 dir=$2 timeout=${3:-"$URL_TIMEOUT_SECONDS"} waited=0
  while ! "$check" "$dir"; do
    if ((waited >= timeout)); then
      return 1
    fi
    sleep 1
    waited=$((waited + 1))
  done
}

main "$@"
