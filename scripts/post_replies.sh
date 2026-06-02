#!/usr/bin/env bash
# Post replies + resolve threads based on the edited MD.
# Usage: post_replies.sh [pr_number] [--dry-run]
#   Reads ~/.claude/pr-review/pr-<num>.md
#   Posts the reply for each thread; resolves ONLY bot threads marked reply-resolve.
#   Human threads are NEVER resolved (enforced here regardless of action).
set -euo pipefail

OUT_DIR="$HOME/.claude/pr-review"
DRY=0
ARGS=()
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    *) ARGS+=("$a") ;;
  esac
done

command -v gh >/dev/null || { echo "gh CLI not found" >&2; exit 1; }

NWO="$(gh repo view --json nameWithOwner -q .nameWithOwner)"
OWNER="${NWO%%/*}"
NAME="${NWO##*/}"
PR="${ARGS[0]:-$(gh pr view --json number -q .number)}"
MD="$OUT_DIR/pr-$PR.md"
[ -f "$MD" ] || { echo "MD not found: $MD (run fetch_comments.sh $PR first)" >&2; exit 1; }

fail=0
total=0; replied=0; resolved=0; skipped=0; humanforced=0

# Acts on one fully-parsed thread block.
handle() {
  local tid="$1" cid="$2" isbot="$3" action="$4" reply="$5"
  [ -n "$tid" ] || return 0
  total=$((total+1))
  # trim leading/trailing whitespace + blank lines
  reply="$(printf '%s' "$reply" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"

  if [ "$action" = "skip" ] || [ -z "$reply" ]; then
    local why="action=$action"; [ -z "$reply" ] && why="$why, empty reply"
    echo "• thread $cid: skipped ($why)"
    skipped=$((skipped+1)); return 0
  fi

  if [ "$DRY" = "1" ]; then
    echo "• thread $cid: [dry-run] would reply (${#reply} chars)"
  else
    if ! gh api "repos/$OWNER/$NAME/pulls/$PR/comments/$cid/replies" -f body="$reply" --jq '.id' >/dev/null; then
      echo "  ✗ reply FAILED for $cid" >&2; fail=1; return 0
    fi
  fi
  replied=$((replied+1))

  if [ "$action" = "reply-resolve" ]; then
    if [ "$isbot" = "yes" ]; then
      if [ "$DRY" = "1" ]; then
        echo "• thread $cid: [dry-run] would resolve (bot)"; resolved=$((resolved+1))
      elif gh api graphql -f query="mutation { resolveReviewThread(input:{threadId:\"$tid\"}) { thread { isResolved } } }" --jq '.data.resolveReviewThread.thread.isResolved' >/dev/null; then
        echo "• thread $cid: replied + resolved (bot)"; resolved=$((resolved+1))
      else
        echo "  ✗ resolve FAILED for $cid" >&2; fail=1
      fi
    else
      # Enforce the rule: never resolve a human reviewer's thread.
      echo "⚠ thread $cid: replied — RESOLVE SKIPPED (human reviewer; never auto-resolved)"
      humanforced=$((humanforced+1))
    fi
  else
    echo "• thread $cid: replied (action=$action)"
  fi
}

meta_get() { # field, line -> value
  printf '%s' "$2" | sed -n "s/.*$1=\\([^ |]*\\).*/\\1/p"
}

tid=""; cid=""; isbot=""; action=""; reply=""; inreply=0
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in
    "## thread "*)
      handle "$tid" "$cid" "$isbot" "$action" "$reply"
      tid=""; cid=""; isbot=""; action=""; reply=""; inreply=0
      ;;
    *"<!-- meta:"*)
      tid="$(meta_get thread_id "$line")"
      cid="$(meta_get comment_id "$line")"
      isbot="$(meta_get is_bot "$line")"
      ;;
    "- action:"*)
      action="$(printf '%s' "${line#- action:}" | sed 's/#.*//' | tr -d '[:space:]')"
      ;;
    *"<!-- REPLY:START -->"*) inreply=1 ;;
    *"<!-- REPLY:END -->"*) inreply=0 ;;
    *)
      [ "$inreply" = "1" ] && reply="$reply$line"$'\n'
      ;;
  esac
done < "$MD"
handle "$tid" "$cid" "$isbot" "$action" "$reply"

echo
echo "Done. threads=$total replied=$replied resolved=$resolved skipped=$skipped human-resolve-blocked=$humanforced"
exit $fail
