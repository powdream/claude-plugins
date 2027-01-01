#!/usr/bin/env python3
"""Clean and measure a pull request body.

Usage:
    pr_body.py clean FILE    print FILE without the Claude attribution
    pr_body.py check FILE    list attribution lines; exit 1 when there are any
    pr_body.py count FILE    print the character count and the budget;
                             exit 1 when the count is over the budget

FILE may be ``-`` for stdin. Fenced code blocks are left alone by ``clean``
and ``check``.

``count`` counts the characters a reader reads: whitespace, headings, URLs,
images, HTML comments, table rules, diagrams, and the stack section are left
out.
"""
import re
import sys

BUDGET_CJK = 600
BUDGET_OTHER = 1200

ATTRIBUTION = [re.compile(p, re.IGNORECASE) for p in (
    r"<!--\s*claude[\w-]*attribution\b.*-->",
    r"_?Requested by \*\*.+\*\*.*_?",
    r"(Claude-Session:\s*)?<?https://claude\.ai/code\S*",
    r"[_*]*(🤖\s*)?Generated (by|with) \[?Claude Code\b.*",
    r"Co-Authored-By: Claude\b.*",
)]
FENCE = re.compile(r"^\s*(```|~~~)")
CJK = re.compile(r"[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]")


def find_attribution(lines):
    """Return the indexes of the attribution lines outside code fences."""
    found, fenced = [], False
    for i, line in enumerate(lines):
        if FENCE.match(line):
            fenced = not fenced
        elif not fenced and any(p.fullmatch(line.strip()) for p in ATTRIBUTION):
            found.append(i)
    return found


def clean(text):
    lines = text.replace("\r\n", "\n").split("\n")
    drop = set(find_attribution(lines))
    if drop:
        # A rule that only separated the attribution from the body goes too.
        for i, line in enumerate(lines):
            if line.strip() != "---" or (i and lines[i - 1].strip()
                                         and i - 1 not in drop):
                continue
            after = next((j for j in range(i + 1, len(lines))
                          if lines[j].strip()), None)
            before = next((j for j in range(i - 1, -1, -1)
                           if lines[j].strip()), None)
            if after is None or after in drop or before is None \
                    or (before in drop and all(
                        j in drop or not lines[j].strip()
                        for j in range(before))):
                drop.add(i)
    kept = "\n".join(l for i, l in enumerate(lines) if i not in drop)
    return kept.strip("\n").rstrip() + "\n"


def visible(text):
    text = re.sub(r"<!--.*?-->", "", clean(text), flags=re.DOTALL)
    text = re.sub(r"^\s*(```|~~~)mermaid.*?^\s*\1\s*$", "", text,
                  flags=re.DOTALL | re.MULTILINE)
    text = re.sub(r"^## スタック.*?(?=^## |\Z)", "", text,
                  flags=re.DOTALL | re.MULTILINE)
    text = re.sub(r"^#{1,6} .*$", "", text, flags=re.MULTILINE)
    text = re.sub(r"!\[[^\]]*\]\([^)]*\)|<img\b[^>]*>", "", text)
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text)
    text = re.sub(r"https?://[^\s)>]+", "", text)
    text = re.sub(r"^[\s|:-]+$", "", text, flags=re.MULTILINE)
    return re.sub(r"[\s|]", "", text)


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ("clean", "check", "count"):
        sys.exit(__doc__)
    command, path = sys.argv[1:]
    if path == "-":
        text = sys.stdin.read()
    else:
        with open(path, encoding="utf-8") as f:
            text = f.read()
    if command == "clean":
        sys.stdout.write(clean(text))
    elif command == "check":
        lines = text.replace("\r\n", "\n").split("\n")
        found = find_attribution(lines)
        for i in found:
            print(f"{i + 1}: {lines[i]}")
        sys.exit(1 if found else 0)
    else:
        body = visible(text)
        cjk = len(CJK.findall(body)) >= 0.2 * max(len(body), 1)
        budget = BUDGET_CJK if cjk else BUDGET_OTHER
        over = len(body) - budget
        state = f"over by {over}" if over > 0 else "ok"
        print(f"{len(body)} / {budget} characters: {state}")
        sys.exit(1 if over > 0 else 0)


if __name__ == "__main__":
    main()
