#!/usr/bin/env bash
set -euo pipefail

# Restarts one running Claude Code session inside Rex with /restart, keeping
# its conversation, and re-attaches Remote Control when it was connected.
#
# /restart refuses to run while Remote Control is connected, so the script
# disconnects Remote Control first, restarts, then connects it again.
# An old, large session asks how to resume after /restart; the script answers
# "Resume full session as-is", which keeps the conversation unchanged.
# The claude.ai address of the session changes on reconnect.
#
# Usage: restart-session.sh [--dry-run] <session-name>
# Arguments:
#   --dry-run:     resolve the target and check the guards; send nothing
#   session-name:  the session's name (the `name` in ~/.claude/sessions/<pid>.json)

SESSIONS_DIR="${CLAUDE_SESSIONS_DIR:-$HOME/.claude/sessions}"
TIMEOUT_SECONDS=30
# Seconds the session must stay idle before /restart counts as finished.
SETTLE_SECONDS=5

dry_run=false
target_name=""
target_pid=""
rex_session=""
block_id=""
had_remote_control=false

# Main entry point
#
# Arguments:
#   $@: command line arguments
main() {
  parse_args "$@"
  resolve_session
  find_block
  echo "target: $target_name pid=$target_pid block=$block_id"

  local guard_error=""
  if ! guard_error=$(check_guards); then
    echo "guard failed: $guard_error" >&2
    if [[ "$dry_run" == false ]]; then
      exit 1
    fi
  fi
  if [[ "$dry_run" == true ]]; then
    echo "dry-run: remote_control=$had_remote_control version=$(read_field version)"
    exit 0
  fi

  local old_version
  old_version=$(read_field version)

  if [[ "$had_remote_control" == true ]]; then
    disconnect_remote_control
  fi

  local restart_ok=true
  restart_session || restart_ok=false
  wait_until_settled || restart_ok=false

  if [[ "$had_remote_control" == true ]]; then
    connect_remote_control
  fi

  echo "version: $old_version -> $(read_field version)"
  [[ "$restart_ok" == true ]] || exit 1
}

# Parses the command line into global variables.
#
# Arguments:
#   $@: command line arguments
parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run) dry_run=true ;;
      -*) die "unknown option: $1" ;;
      *) target_name=$1 ;;
    esac
    shift
  done
  [[ -n "$target_name" ]] || die "usage: restart-session.sh [--dry-run] <session-name>"
}

# Prints a message to stderr and exits with status 1.
#
# Arguments:
#   $1: message
die() {
  echo "ABORT: $1" >&2
  exit 1
}

# Finds the one running interactive session with the given name and sets
# target_pid and had_remote_control.
resolve_session() {
  local matches="" pid
  local file
  for file in "$SESSIONS_DIR"/*.json; do
    [[ -f "$file" ]] || continue
    pid=$(jq -r --arg n "$target_name" \
      'select(.kind == "interactive" and .name == $n) | .pid' "$file")
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      matches+="$pid"$'\n'
    fi
  done
  matches=${matches%$'\n'}
  [[ -n "$matches" ]] || die "no running session named '$target_name'"
  [[ "$matches" != *$'\n'* ]] || die "several running sessions are named '$target_name': ${matches//$'\n'/ }"
  target_pid=$matches
  if [[ -n "$(read_field bridgeSessionId)" ]]; then
    had_remote_control=true
  fi
}

# Prints one field of the target's session file; empty when null or missing.
#
# Arguments:
#   $1: jq field name
read_field() {
  jq -r --arg f "$1" '.[$f] // empty' "$SESSIONS_DIR/$target_pid.json"
}

# Finds the Rex block whose foreground process is the target claude process
# or one of its first three ancestors (for example a `fish -c claude` wrapper).
# Sets rex_session and block_id.
find_block() {
  local chain=" $target_pid " parent=$target_pid foreground_pid session block _
  for _ in 1 2 3; do
    parent=$(ps -o ppid= -p "$parent" | tr -d ' ')
    [[ -n "$parent" && "$parent" -gt 1 ]] || break
    chain+="$parent "
  done
  while read -r session; do
    while read -r block; do
      foreground_pid=$(rex block call -s "$session" -b "$block" process 2>/dev/null |
        jq -r '.foreground.pid // empty') || continue
      if [[ -n "$foreground_pid" && "$chain" == *" $foreground_pid "* ]]; then
        rex_session=$session
        block_id=$block
        return 0
      fi
    done < <(rex block ls -s "$session" --json | jq -r '.blocks[].block_id')
  done < <(rex ls --json | jq -r '.sessions[].session_id')
  die "pid $target_pid is not in any Rex block"
}

# Checks that typing into the block is safe.
#
# Outputs:
#   Prints the reason on stderr-free stdout when a guard fails
#
# Returns:
#   0 when safe, 1 when a guard failed
check_guards() {
  local status
  if [[ "${REX_BLOCK:-}" == "$block_id" ]]; then
    echo "the target is this script's own pane; type /restart yourself"
    return 1
  fi
  status=$(read_field status)
  if [[ "$status" != "idle" ]]; then
    echo "session status is '$status', not 'idle'; wait for the turn to end"
    return 1
  fi
  if ! is_prompt_empty; then
    echo "the input box holds text the user may be typing, or no prompt is visible"
    return 1
  fi
  return 0
}

# Prints the screen of the target block as plain text.
print_screen() {
  rex block capture -s "$rex_session" -b "$block_id" --trim
}

# Sends text to the target block without pressing Enter.
#
# Arguments:
#   $1: text
rex_type() {
  rex block send -s "$rex_session" -b "$block_id" "$1"
}

# Sends key presses to the target block.
#
# Arguments:
#   $@: keys
rex_key() {
  rex block send-key -s "$rex_session" -b "$block_id" "$@"
}

# Tells whether the input box is empty. Dim text is a suggestion, not input.
#
# Returns:
#   0 when empty, 1 when it holds text or no prompt line is visible
is_prompt_empty() {
  local esc=$'\033' line
  line=$(rex block capture -s "$rex_session" -b "$block_id" --format=vt |
    tail -n 6 | grep '❯' | tail -n 1 || true)
  [[ -n "$line" ]] || return 1
  line=$(sed -E "s/${esc}\\[2m[^${esc}]*${esc}\\[0m//g; s/${esc}\\[[0-9;]*[A-Za-z]//g" <<<"$line")
  line=${line#*❯}
  line=${line//[[:space:]]/}
  [[ -z "$line" ]]
}

# Runs a command until it succeeds or TIMEOUT_SECONDS pass.
#
# Arguments:
#   $@: command and its arguments
#
# Returns:
#   0 when the command succeeded, 1 on timeout
wait_for() {
  local waited=0
  while ! "$@"; do
    if ((waited >= TIMEOUT_SECONDS)); then
      return 1
    fi
    sleep 1
    waited=$((waited + 1))
  done
}

# Tells whether the slash-command menu highlights the given command.
#
# Arguments:
#   $1: command, for example /restart
#
# Returns:
#   0 when the menu highlights the command, 1 otherwise
menu_highlights() {
  print_screen | tail -n 14 | grep -Eq "^ +❯ $1 {2,}"
}

# Types a slash command and presses Enter once the menu highlights it, so
# Enter cannot pick another command.
#
# Arguments:
#   $1: command, for example /restart
send_slash() {
  local command=$1
  rex_type "$command"
  if ! wait_for menu_highlights "$command"; then
    rex_key ctrl+u || true
    die "the menu never highlighted $command; the input box was cleared"
  fi
  rex_key enter
}

# Tells whether the session is idle.
#
# Returns:
#   0 when the status is idle, 1 otherwise
is_idle() {
  [[ "$(read_field status)" == "idle" ]]
}

# Tells whether the Remote Control dialog has the cursor on Disconnect.
#
# Returns:
#   0 when the cursor is on Disconnect, 1 otherwise
is_dialog_on_disconnect() {
  print_screen | tail -n 8 | grep -Eq '^ +❯ Disconnect this session'
}

# Tells whether the target has no Remote Control connection.
#
# Returns:
#   0 when there is no Remote Control connection, 1 otherwise
is_bridge_empty() {
  [[ -z "$(read_field bridgeSessionId)" ]]
}

# Disconnects Remote Control through the /remote-control dialog.
#
# Outputs:
#   Prints "remote control: disconnected" when the connection is gone
disconnect_remote_control() {
  local _
  send_slash /remote-control
  wait_for is_dialog_visible || die "the Remote Control dialog did not appear"
  for _ in 1 2 3; do
    is_dialog_on_disconnect && break
    rex_key up
    sleep 1
  done
  is_dialog_on_disconnect || die "could not move the cursor to Disconnect"
  rex_key enter
  wait_for is_bridge_empty || die "Remote Control is still connected"
  echo "remote control: disconnected"
}

# Tells whether the Remote Control dialog is on screen.
#
# Returns:
#   0 when the dialog is on screen, 1 otherwise
is_dialog_visible() {
  print_screen | tail -n 10 | grep -q 'Disconnect this session'
}

# Connects Remote Control and prints the new claude.ai address.
connect_remote_control() {
  wait_for is_idle || die "session is not idle; run /remote-control by hand"
  send_slash /remote-control
  wait_for has_bridge || die "Remote Control did not connect"
  echo "remote control: https://claude.ai/code/$(read_field bridgeSessionId)"
}

# Tells whether the target holds a Remote Control connection.
#
# Returns:
#   0 when a Remote Control connection exists, 1 otherwise
has_bridge() {
  [[ -n "$(read_field bridgeSessionId)" ]]
}

# Prints the screen lines after the last /restart prompt.
print_restart_output() {
  print_screen | awk '/^❯ \/restart/ { n = 0 } { lines[++n] = $0 } END { for (i = 1; i <= n; i++) print lines[i] }'
}

# Tells whether /restart printed a result line.
#
# Returns:
#   0 when a result line exists, 1 otherwise
has_restart_result() {
  print_restart_output | grep -q '⎿'
}

# Tells whether the "how to resume" dialog is on screen.
#
# Returns:
#   0 when the dialog is on screen, 1 otherwise
is_resume_dialog_visible() {
  local screen
  is_idle && return 1
  screen=$(print_screen | tail -n 8)
  grep -Eq '^ +(❯ )?2\. Resume full session as-is' <<<"$screen" &&
    grep -q 'enter to confirm' <<<"$screen"
}

# Tells whether the resume dialog has the cursor on the full-session option.
#
# Returns:
#   0 when the cursor is on it, 1 otherwise
is_dialog_on_full_resume() {
  print_screen | tail -n 8 | grep -Eq '^ +❯ 2\. Resume full session as-is'
}

# Answers the resume dialog with "Resume full session as-is".
#
# Outputs:
#   Prints "resume dialog: chose the full session" after pressing Enter
choose_full_resume() {
  local _
  for _ in 1 2 3; do
    is_dialog_on_full_resume && break
    rex_key down
    sleep 1
  done
  is_dialog_on_full_resume || die "resume dialog: could not select the full session; answer it by hand"
  rex_key enter
  echo "resume dialog: chose the full session"
}

# Waits until the restarted session stays idle, answering the resume dialog
# when it appears. The dialog can show up shortly after the result line.
#
# Returns:
#   0 when the session settled, 1 on timeout
wait_until_settled() {
  local waited=0 calm=0
  while ((calm < SETTLE_SECONDS)); do
    if is_resume_dialog_visible; then
      choose_full_resume
      calm=0
    elif is_idle; then
      calm=$((calm + 1))
    else
      calm=0
    fi
    if ((waited >= TIMEOUT_SECONDS)); then
      echo "restart: the session did not become idle within ${TIMEOUT_SECONDS}s" >&2
      return 1
    fi
    sleep 1
    waited=$((waited + 1))
  done
}

# Sends /restart and prints its result line.
#
# Returns:
#   0 when the restart ran, 1 when Claude Code refused or gave no answer
restart_session() {
  local result
  wait_for is_idle || die "session is not idle"
  send_slash /restart
  if ! wait_for has_restart_result; then
    echo "restart: no result line within ${TIMEOUT_SECONDS}s" >&2
    return 1
  fi
  result=$(print_restart_output | grep '⎿' | head -n 1)
  echo "restart:${result#*⎿}"
  [[ "$result" != *"Can't restart"* ]]
}

main "$@"
