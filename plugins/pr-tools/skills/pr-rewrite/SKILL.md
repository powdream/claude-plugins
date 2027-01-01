---
name: pr-rewrite
description: Write or rewrite a GitHub pull request title and body so that an engineer new to the repository understands what changes in behaviour, why, and how — in the repository's own PR template or merged-PR skeleton, within a character budget, with diagrams and tables before text, and without Claude attribution lines. Use when the user asks to write, shorten, tidy, or restructure a PR title or body, to remove Claude attribution from a PR body, or says the PR is too long, hard to understand, unstructured, or not following convention. Trigger phrases: "PR 본문 간결하게", "pr 제목 너무 길어", "본문 정리해줘", "구조적으로 작성해", "소설 쓰지 마", "diff 내용 옮기지 마", "repo 관습에 맞춰서", "make the PR body concise", "shorten this PR description", "diff 보면 아는 건 빼", "배경만 남겨", "없는 것부터 쓰지 마", "write only what the diff cannot show", "리포 템플릿 따라서", "기존 PR 패턴대로", "follow the repo's PR template", "비전문가도 이해하게", "표나 도식으로", "attribution 지워줘".
argument-hint: '[PR number ...]'
---

# PR Rewrite

Rewrites a PR title and body so that an engineer new to the repository
understands, in one read, what changes in behaviour, why, and how. The body is
short, prefers a diagram or a table to text, and carries no Claude attribution.

## Target

- **No argument** → the current branch's PR:
  `gh pr view --json number,title,body,url`.
- **One or more PR numbers** → each in turn. Rewriting a whole stack in one pass
  is a normal request.
- **No PR yet** → `gh pr view` exits non-zero. Produce the title and body, write
  the body to `/tmp/pr-body-new.md`, run the `count` and `check` commands from
  steps 3 and 6 on it, show both, and ask before running
  `gh pr create --title "<title>" --body-file /tmp/pr-body-new.md`. Never create
  a PR unprompted. Do not derive that filename from the branch — a branch name
  with a `/` in it points at a directory that does not exist.

**Before touching any existing PR — every one of them, including each number of
a multi-PR run — save its current body:**

```bash
gh pr view <N> --json body -q .body > /tmp/pr-body-<N>.orig.md
```

`gh pr edit --body-file` replaces the whole body, so anything not carried over
from that file is gone. Skipping this step across an open stack destroys the
merged-ancestor history that `pr-stack` reads back out of the bodies.

## 1. Derive the repo's convention

The repository's own skeleton wins. Why / What / How is the fallback for a
repository that has none.

Derive these in order, and stop at the first source that answers each:

1. **A repo-supplied PR skill or agent** — `.claude/skills/*pr*/`,
   `.agents/skills/*pr*/`, or a PR-writing rule named in `AGENTS.md` /
   `CLAUDE.md`. When one exists it governs the title and the body: run it, and
   use this skill only for what it leaves open.
2. **Body skeleton** — the section headings and their order, from the first of:
   - a PR template at any location GitHub reads:
     `.github/pull_request_template.md`, `.github/PULL_REQUEST_TEMPLATE/*.md`,
     `pull_request_template.md` at the root or under `docs/`, then the org
     default in the `<owner>/.github` repository
     (`gh api repos/<owner>/.github/contents/<the same paths>`)
   - a written rule in `CONTRIBUTING.md`, `CLAUDE.md`, or `AGENTS.md`
   - the merged PRs: `gh pr list --state merged --limit 15 --json title,body`.
     The headings that appear in a majority of those bodies, in the order they
     appear, are the skeleton.
3. **Title format** — prefix, scope, ticket-ID placement: a written rule in the
   files above; otherwise the majority form of the merged titles.
4. **Language** — the template's; otherwise the merged PRs'.

An absent `.github/pull_request_template.md` says nothing about the org
template or the merged PRs; both still answer.

State what you derived in **one line**, naming the source of each field, e.g.
`title "[<ticket>] <desc>" ja, from merged PRs; body 背景/変更点/動作確認 ja, from merged PRs (no template, no CONTRIBUTING)`.

## 2. Title

- One core change only.
- No decorative tags, qualifiers, or parenthetical filler.
- The issue ID sits where the repo's form puts it — `[<ticket>]` in front or
  `(<ticket>)` at the end — and a trailing `(...)` holds nothing else.
- Keep the derived form (`prefix(scope):`, `[<ticket>]`, …) and its language.

**"Concise" never means dropping the issue ID or the prefix.** Shortening the
description is the job; deleting required structure is not.

## 3. Body — explain the change in behaviour to a newcomer

**The reader is an engineer who has never worked in this repository.** They
know programming in general. They have not read the ticket, and they do not know
this repository's names, tools, or history. After one read they can say what
changes, why, and how.

### Write it in this order

1. **Pick the level.** Find who notices the change, and describe it in the terms
   that person uses:

   | Who notices | Describe the change as |
   |---|---|
   | A user of the product | the screen, what they do, what they now see |
   | A caller of an API or a library | the request, the response, the error |
   | A developer or an operator | the command, job, or alert, and its result |

2. **What** — state the behaviour before and after the change, at that level.
3. **Why** — state the need the change serves: who needs what, and what the old
   behaviour cost them, with the number if there is one.
4. **How** — state the idea that makes the new behaviour work, in one pass from
   trigger to result, at the level picked in 1. It answers "how can this work at
   all?". Return values, validation, and error branches inside one function stay
   in the diff. Add a constraint or a measured number when it decided the
   approach.
5. **Put every name into plain words.** Say what the thing does, and add the
   name in parentheses only when the reader needs it to search or to run
   something: `a fingerprint of each file's content (git blob id)`.

### Place it in the skeleton

Use the skeleton from step 1: its headings, in its order. Its sections hold the
material above under their own names — `背景` / `変更の背景` / `概要` holds Why,
`変更点` / `変更内容` holds What, `動作確認` / `確認方法` holds the verification
steps. Material with no section of its own goes under the first section. A
section the skeleton requires stays even when it holds one line. With no
skeleton, use `## Why`, `## What`, `## How`. Each section opens with its
conclusion.

### Choose the form of each section

Go down this list and take the first form that fits the material:

1. **Diagram** (a `mermaid` block) — steps in order, a branch, a state change,
   or parts that pass something to each other. Draw the change across time and
   across parts: the first node is the event that starts it in the real world (a
   user updates the app, a job starts), the last node is the result named in
   What. Each node is a person, an app, a service, a job, or a stored thing,
   with what it does in plain words. Up to 8 nodes. A node for what one function
   returns belongs to the diff. Keep a diagram or image the body already has.
2. **Table** — before and after, or two or more items described by the same
   attributes.
3. **Bullets** — separate facts. One fact per bullet, one sentence each.
4. **Prose** — one sentence that introduces a diagram or a table.

A diagram or a table replaces the sentences it shows.

### Keep the line that helps the newcomer

Test per line: _"does the newcomer need this to understand what changes, why, or
how?"_ The diff already holds the function names, file names, call-site counts,
default values, test names, and added packages, so the body holds the behaviour
they produce.

Write each line as what happens: `以降は端末のキャッシュから表示する`, in place
of `再取得しない`. Keep the sentence style of the old body (である or です・ます).
A rejected alternative lives in the ticket or the ADR. When
the change stops short of something the reader would expect it to cover, one line
at the end of What names that boundary.

### Budget: characters

**A Japanese, Korean, or Chinese body has up to 600 characters; any other
language has up to 1200.** Measure with the script next to this `SKILL.md`:

```bash
python3 <skill-dir>/pr_body.py count /tmp/pr-body-<N>.md
```

It leaves out headings, URLs, images, diagrams, and the stack section. When it
reports `over by`, remove the facts the newcomer needs least, or move sentences
into a diagram or a table, and measure again. Joining two lines into one leaves
the count the same.

## 4. Extra sections

Add a section outside the skeleton when it carries information the reader needs
and cannot get elsewhere: `## スタック（PR シリーズ）`, screenshots or video for
a UI change, or verification steps the reviewer must run.

Test: _"if this section were missing, what would the reader get wrong?"_ File
lists, change-volume tables, plan narration, accomplishment summaries, and
local-only paths (`docs/superpowers/specs/...` and the like) fail it.

## 5. Self-check before applying

- [ ] A newcomer can say what changes, why, and how after one read
- [ ] Every name of an internal thing comes with what it does
- [ ] Every section uses the first form in the list that fits: diagram, table,
      bullets, prose
- [ ] The diagram runs from a real-world event to the result named in What
- [ ] Every line states behaviour, a need, or the idea that makes it work
- [ ] `pr_body.py count` prints `ok`
- [ ] Body headings match the derived skeleton, in its order; Why / What / How
      only when step 1 derived none
- [ ] The convention line names a source for the title and for the body
- [ ] The title carries the issue ID and prefix form, if the repo uses one
- [ ] Every fact comes from the old body, the diff, or the ticket

## 6. Apply

Start from the old body without its attribution:

```bash
python3 <skill-dir>/pr_body.py clean /tmp/pr-body-<N>.orig.md > /tmp/pr-body-<N>.clean.md
```

Build the new body in `/tmp/pr-body-<N>.md` — quoting a multi-line body inline
is fragile. **Copy every preserved block out of `/tmp/pr-body-<N>.clean.md`**
rather than retyping it: `## スタック（PR シリーズ）`, pasted `user-attachments`
image lines, template-required sections. `pr-stack` recovers a stack's merged
ancestors only by parsing the bullets already in the body, so a
retyped-from-memory stack section loses that history for good.

**The body carries no Claude attribution, at the top or at the bottom.** The
user chose this for every PR this skill touches, so it takes precedence over a
default instruction to end PR bodies with attribution lines. It covers the
`claude-projects-attribution` comment, `_Requested by …_`, the bare
`https://claude.ai/code/…` line, `Generated with Claude Code`, and
`Co-Authored-By: Claude`.

```bash
python3 <skill-dir>/pr_body.py check /tmp/pr-body-<N>.md   # prints nothing
gh pr edit <N> --title "<title>" --body-file /tmp/pr-body-<N>.md
gh pr view <N> --json body -q .body > /tmp/pr-body-<N>.live.md
python3 <skill-dir>/pr_body.py check /tmp/pr-body-<N>.live.md   # prints nothing
```

When the last check prints lines, the environment added them during the edit.
Apply once more; when they return, tell the user which lines stay and that the
environment adds them.

Then assert the stack section survived — this must print nothing:

```bash
sed -n '/^## スタック/,$p' /tmp/pr-body-<N>.clean.md > /tmp/pr-stack-<N>.before
python3 <skill-dir>/pr_body.py clean /tmp/pr-body-<N>.live.md | sed -n '/^## スタック/,$p' > /tmp/pr-stack-<N>.after
diff /tmp/pr-stack-<N>.before /tmp/pr-stack-<N>.after
```

If it prints anything, restore the original —
`gh pr edit <N> --body-file /tmp/pr-body-<N>.orig.md` — and redo the copy.

Verify the rest: `gh pr view <N> --json title,body`.

## Example

Before — tag-padded title, file-by-file listing, attribution:

```
[FEAT][BE] Refactor the notification pipeline and add retry support (ABC-123)
## Changes
- `notifier.ts`: extracted `sendWithRetry`, +42 lines
The pipeline is much cleaner now.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

After — a newcomer follows it, and the form carries the comparison and the flow:

````
feat(notifier): retry failed sends (ABC-123)

## Why
- Customers miss order updates when the mail provider fails for a moment: 2 reports last month (ABC-101, ABC-117).

## What
| The mail provider… | Before | After |
|---|---|---|
| fails for a moment | the message is lost | the message arrives a few seconds late |
| rejects the address | the message is lost | the order page shows "not delivered" |

## How
```mermaid
flowchart LR
  A[Send message] --> B{Provider answers}
  B -->|accepted| C[Delivered]
  B -->|temporary failure| D[Wait, then send again]
  D --> A
  B -->|address rejected, or retries used up| E["Show: not delivered"]
```
- The first wait is 1 second, because every provider failure in the last month cleared within 2 seconds.
````
