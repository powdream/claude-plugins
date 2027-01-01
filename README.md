# claude-plugins

Claude Code plugins to boost your development workflow.

## Installation

```bash
/plugin marketplace add powdream/claude-plugins
```

## Available Plugins

### android-tools

Android CLI tools: adb, emulator control, and device management.

```bash
/plugin install android-tools@claude-plugins
```

### worktree-tools

Open the current git worktree in a target environment: a cmux split pane, a new
cmux workspace, or VS Code.

```bash
/plugin install worktree-tools@claude-plugins
```

### cmux-tools

cmux workspace helpers:

- **cmux-new-workspace** (skill): opens a new cmux workspace on a project
  directory, launches Claude Code there, and injects `/rename <name>` and `/rc`
  once the TUI is up — so the session lands named and remote-controllable. With
  no path given, it offers the 10 most recently used directories, ranked by
  Claude Code session recency.
- **cmux-slash** (skill): injects a slash command remote control can't open
  (`/context`, `/status`, `/reload-skills`, …) into an already-running pane —
  this session's own, or broadcast to every Claude pane at once.

```bash
/plugin install cmux-tools@claude-plugins
```

### remote-login

- **remote-login** (skill): logs `gcloud` (`gcloud auth login`, `application-default login`) or AWS SSO
  (`aws sso login --sso-session`) in on this machine while the sign-in happens in
  the browser of another device, such as the phone you use for remote control.

```bash
/plugin install remote-login@claude-plugins
```

### rex-tools

Rex helpers:

- **rex-restart-session** (skill): restarts a named, running Claude Code session
  in Rex with `/restart`, keeping its conversation. `/restart` refuses to run
  while Remote Control is connected, so it disconnects Remote Control first and
  re-attaches it afterwards (the claude.ai address changes). It types only when
  the session is idle and the input box is empty.

```bash
/plugin install rex-tools@claude-plugins
```

### markdown-tools

View or open Markdown files: surface full content over remote control, or open
locally in the macOS default app.

```bash
/plugin install markdown-tools@claude-plugins
```

### pr-tools

GitHub pull request helpers:

- **pr-rewrite** (skill): rewrites a PR title and body so that an engineer new
  to the repository understands what changes in behaviour, why, and how —
  matched to the repo's own title and body convention, within a character
  budget, with diagrams and tables before text, and without Claude attribution
  lines.
- **pr-stack** (skill): maintains the `## スタック（PR シリーズ）` section
  across a chain of stacked PRs, carrying merged ancestors forward and
  preserving the rest of each body.
- **pr-chrome** (skill): opens a PR in Google Chrome.

```bash
/plugin install pr-tools@claude-plugins
```

### review-tools

Review helpers:

- **cross-code-review** (skill): reviews a code change with two independent
  reviewer agents that check each other; a finding only one of them raises must
  survive the other's attempt to refute it before it is reported.
- **cross-doc-review** (skill): the same cross-check for prose artifacts —
  specs, ADRs, PRDs, READMEs, runbooks.
- **comments-cleanup** (skill): removes comments that tell the reader nothing
  beyond what the code itself says from a change, keeping only those that carry
  meaning the code does not.

```bash
/plugin install review-tools@claude-plugins
```

### session-tools

Session-lifecycle helpers:

- **self-check reminder** (hook): re-injects an independent-verification
  (anti-sycophancy) directive after compaction and every N prompts (default 10,
  override with `SESSION_TOOLS_SELF_CHECK_INTERVAL`), to counter attention decay
  in long sessions.
- **write-handoff-prompt** (skill): when you ask for a handoff / continuation
  prompt (e.g. "컴팩션 후 작업 지시 프롬프트 써줘"), authors one that leads with
  the goal to reach and withholds the method, so the next session runs its own
  investigation and brainstorming. Treats documents as intent-only (not ground
  truth — verify against code) and separates 확정 / 관측된 사실 / 열린 질문 /
  작성자 경고. Picks `resume` mode only when an agreed plan file actually
  exists; otherwise `goal` mode.

```bash
/plugin install session-tools@claude-plugins
```

## License

MIT
