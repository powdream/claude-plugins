---
name: rex-restart-session
description: Use when the user wants to restart a specific, already-running Claude Code session that lives in a Rex tab — to apply an installed update with /restart while keeping the conversation — and wants Remote Control re-attached afterwards. Triggers on "restart the <name> session", "rex로 <name> 세션 /restart", "세션 restart 하고 리모트 컨트롤 다시 붙여줘". Not for this session's own pane.
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/scripts/restart-session.sh" *)
---

# rex-restart-session

Restart one running Claude Code session through its Rex tab, then re-attach
Remote Control. The session keeps its conversation, pid, and session id.

`/restart` refuses to run while Remote Control is connected
(`Can't restart while Remote Control is connected`). The script therefore
disconnects Remote Control first, restarts, and connects it again.

## Run it

The target is the session's **name** (what `/rename` set; the `name` field in
`~/.claude/sessions/<pid>.json`).

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/restart-session.sh" --dry-run <session-name>
"${CLAUDE_PLUGIN_ROOT}/scripts/restart-session.sh" <session-name>
```

Run `--dry-run` first when the session is not the one the user just named. It
resolves the Rex block and checks the guards, and sends nothing.

The script takes about 20 seconds. Run it in the background when the harness
requires short foreground calls.

## What the script does

1. Resolves the name to one running interactive session, and its Rex block
   (the block whose foreground process is that claude process or its wrapper).
2. Checks the guards below. Any failure aborts before a key is sent.
3. If Remote Control is connected: types `/remote-control`, moves the cursor to
   `Disconnect this session`, and confirms through the session file
   (`bridgeSessionId` becomes null).
4. Types `/restart` and prints the result line (for example
   `Successfully updated from 2.1.352 to version 2.1.353`).
5. If the session asks how to resume (old, large sessions), picks
   `Resume full session as-is`. It never picks the summary, which replaces the
   conversation and cannot be undone. The full session uses more of the usage
   limit; say so when the script printed `resume dialog:`.
6. If Remote Control was connected before: types `/remote-control` again and
   prints the new `https://claude.ai/code/<id>` address.

## Guards

The script refuses to type when:

- the target block is this session's own pane (`$REX_BLOCK`) — the user types
  `/restart` there;
- the session `status` is not `idle` (a turn is running or a dialog is open);
- the input box holds text. Dim text is a suggestion, not input.

A slash command is submitted only after the command menu highlights it, so
Enter cannot pick another command. If the menu never shows it, the script
clears the input box and aborts.

## Report to the user

State the result lines the script printed: old and new version, whether
Remote Control is connected again, and the new address. Say that the
claude.ai address changed, because an open phone or browser tab still points
at the old one.

## Notes

- Reconnecting creates a new claude.ai session. The old address stops working.
- The pid does not change on `/restart`; the session file is reused.
- The session id can change later when the user runs `/clear`. Do not cache it.
- A session with no conversation has nothing to keep: `/restart` there starts a
  new session (new id, name dropped) and prints no result line, so the script
  exits 1 with `no result line`. Use it on sessions that have talked.
- When Claude Code is already on the newest version, `/restart` still resumes the
  session and prints `Session resumed`.
- Needs the `rex` and `jq` commands. The block is found by walking up at most
  three parent processes from the claude pid.
