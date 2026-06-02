---
name: pr-comments
description: Use when reviewing/resolving GitHub PR review comments — fetches all review threads into an editable MD, then posts status replies and resolves threads. Auto-resolves only bot threads; never resolves human-reviewer threads.
trigger: /pr-comments
---

# PR Comments — fetch, triage, reply, resolve

Packages the repeatable workflow for working through PR review comments. Scripts live in `scripts/`; the editable file lands at `~/.claude/pr-review/pr-<num>.md` (outside any repo, so it never gets committed).

**Hard rule:** only logins in `bots.txt` (default: `vision-housing`) are treated as automated and may be auto-resolved. **Every other reviewer is human → reply only, never resolve.** This is enforced in `post_replies.sh`, not just here — a human thread marked `reply-resolve` is force-downgraded to reply-only with a warning.

---

## Workflow

### 1. Fetch
```
bash ~/.claude/skills/pr-comments/scripts/fetch_comments.sh [pr_number]
```
- PR number optional — defaults to the current branch's PR.
- Writes `~/.claude/pr-review/pr-<num>.md`: a summary table + one editable block per thread, plus a read-only list of general (non-thread) comments.
- Each block is pre-filled with a default `action`: bot → `reply-resolve`, human → `reply-only`, already-resolved → `skip`.

### 2. Triage (do NOT skip the verification)
For each thread, **verify the claim against the actual code before agreeing** — follow `superpowers:receiving-code-review`: check the file, push back with technical reasoning when the comment is wrong or stale, no performative agreement. Bots often review an older diff and flag things already fixed or plain incorrect.

For each block in the MD:
- Set `action`: `reply-resolve` | `reply-only` | `skip`.
- Write the reply between `<!-- REPLY:START -->` and `<!-- REPLY:END -->`.
- Reply tone: **technical, terse, no "thanks"/"great catch".** State the fix ("Done — …"), the rationale for keeping ("Intentional — …"), or the pushback ("Not reproducible — …"). Empty reply = treated as skip.

### 3. Post
```
bash ~/.claude/skills/pr-comments/scripts/post_replies.sh [pr_number]          # live
bash ~/.claude/skills/pr-comments/scripts/post_replies.sh [pr_number] --dry-run # preview, no API writes
```
- Posts each non-empty reply.
- Resolves a thread only when `action == reply-resolve` AND the author is a bot.
- Prints a per-thread status line + a final tally.
- Always `--dry-run` first if unsure — it prints exactly what would be replied/resolved without calling the write APIs.

---

## Configuring bots
Edit `~/.claude/skills/pr-comments/bots.txt` — one login per line, `#` for comments. Adding a login there makes that account's threads eligible for auto-resolve. Removing all logins = nothing is ever auto-resolved (reply-only for everyone).

## Notes
- Requires `gh` (authenticated) and `jq`.
- Reply API: `gh api repos/<owner>/<repo>/pulls/<pr>/comments/<comment_id>/replies -f body=...`
- Resolve API: GraphQL `resolveReviewThread(input:{threadId})`.
- The MD is regenerated each fetch — re-running `fetch` overwrites your edits, so post before re-fetching.
