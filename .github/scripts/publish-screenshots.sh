#!/usr/bin/env bash
# Publishes the tester's screenshots so the issue author can see the result without running
# the code. Usage: publish-screenshots.sh <screenshot-dir>
#
# GitHub has no API to upload images to comments, so the images are committed to the
# `squadron-screenshots` branch (an orphan branch holding only screenshots, never merged),
# under issue-<n>/pr-<n>-<sha>-run-<id>/, and the issue gets a comment embedding them by
# commit-pinned URL (they render for everyone who can read the repository, private ones
# included). Only real image files under 5 MB are published, at most 10.
#
# Environment: GH_TOKEN (contents and issues write), ISSUE_NUMBER, PR_NUMBER, HEAD_SHA (tested
# commit), TEST_OUTCOME (success|failure|...), RUN_URL. Writes count=<n> and comment-url=<url>
# to $GITHUB_OUTPUT.
set -euo pipefail

dir="$1"
branch=squadron-screenshots
max_files=10
max_bytes=$((5 * 1024 * 1024))

output() { echo "$1" >> "${GITHUB_OUTPUT:-/dev/null}"; }

# Without screenshots, says why. The tester writes <dir>/skipped.json, {"reason": "no-ui" |
# "cannot-start", "details": "..."}, when it takes none. Writes status=no-ui|missing and a
# one-line note for the tester's pull request comment; for a UI change without screenshots
# (missing), also comments the reason on the issue, once until screenshots are published again.
# When no screenshot session ran (SESSION_RAN is not true), the PREVIOUS_STATUS carries over.
report_missing_screenshots() {
  if [[ "${SESSION_RAN:-true}" != 'true' ]]; then
    [[ -n "${PREVIOUS_STATUS:-}" ]] && output "status=$PREVIOUS_STATUS"
    return 0
  fi
  local skipped="$dir/skipped.json" reason='' details=''
  if jq -e 'type == "object"' "$skipped" > /dev/null 2>&1; then
    reason="$(jq -r '.reason // "" | tostring' "$skipped")"
    details="$(jq -r '.details // "" | tostring' "$skipped")"
  fi
  # Details come from the agent: keep one short line of plain text.
  details="$(tr -d '\r<>[]`|' <<< "$details" | tr '\n' ' ' | cut -c 1-300 | sed -E 's/[[:space:]]+$//')"
  if [[ "$reason" == 'no-ui' ]]; then
    output 'status=no-ui'
    output "note=No screenshots: the tester found that this issue changes no user interface${details:+ ($details)}."
    return 0
  fi
  case "$reason" in
    cannot-start) why="it could not start the application or reach the screens${details:+: $details}" ;;
    *) why="${details:-the screenshot session did not take any and gave no reason}" ;;
  esac
  output 'status=missing'
  output "note=No screenshots: $why. The tester will try again on its next run of this pull request."

  local marker='<!-- squadron-screenshots-missing -->' login last
  login="$(gh api user --jq '.login')"
  last="$(gh api --paginate "repos/$GITHUB_REPOSITORY/issues/$ISSUE_NUMBER/comments" \
    --jq ".[] | select(.user.login == \"$login\") | select(.body | contains(\"<!-- squadron-screenshots\")) | .body | @json" \
    | tail -n 1)"
  if [[ "$last" == *"$marker"* ]]; then
    echo '::notice::The issue already says why screenshots are missing.'
    return 0
  fi
  gh issue comment "$ISSUE_NUMBER" --repo "$GITHUB_REPOSITORY" --body \
    "Squadron tester took no screenshots of pull request #$PR_NUMBER: $why.

The tester tries again on its next run of this pull request (after a fix or a conflict resolution). To help it, make sure the application can start on a CI runner without secrets (a start, dev, or preview script, and an \`.env.example\` with placeholder values), or describe in the issue body how to start it and which screens to open. See the [workflow run]($RUN_URL).

$marker" > /dev/null
}

files=()
if [[ -d "$dir" ]]; then
  while IFS= read -r file; do
    size="$(stat -c %s "$file")"
    mime="$(file --mime-type -b "$file")"
    if [[ "$mime" != image/png && "$mime" != image/jpeg && "$mime" != image/gif && "$mime" != image/webp ]]; then
      echo "::warning::Skipping $file: not an image ($mime)."
    elif ((size > max_bytes)); then
      echo "::warning::Skipping $file: larger than 5 MB."
    else
      files+=("$file")
    fi
  done < <(find "$dir" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.gif' -o -iname '*.webp' \) | LC_ALL=C sort | head -n "$max_files")
fi
output "count=${#files[@]}"
if ((${#files[@]} == 0)); then
  echo 'No screenshots to publish.'
  report_missing_screenshots
  exit 0
fi
output 'status=taken'

captions="$dir/captions.json"
jq -e 'type == "object"' "$captions" > /dev/null 2>&1 || captions=''

short_sha="${HEAD_SHA:0:7}"
dest="issue-$ISSUE_NUMBER/pr-$PR_NUMBER-$short_sha-run-$GITHUB_RUN_ID-${GITHUB_RUN_ATTEMPT:-1}"
remote="https://x-access-token:${GH_TOKEN}@${GITHUB_SERVER_URL#https://}/${GITHUB_REPOSITORY}.git"
work="$RUNNER_TEMP/squadron-screenshots-branch"

# Copies the screenshots onto the branch tip in $work and commits them.
commit_screenshots() {
  rm -rf "$work"
  git init -q "$work"
  git -C "$work" config user.name 'github-actions[bot]'
  git -C "$work" config user.email '41898282+github-actions[bot]@users.noreply.github.com'
  if git -C "$work" ls-remote --exit-code --heads "$remote" "$branch" > /dev/null 2>&1; then
    git -C "$work" fetch -q --depth 1 "$remote" "$branch"
    git -C "$work" checkout -q -b "$branch" FETCH_HEAD
  else
    git -C "$work" checkout -q --orphan "$branch"
    printf '# Squadron screenshots\n\nScreenshots taken by the Squadron tester, shown in issue comments. This branch is never merged; deleting it breaks the images in those comments.\n' > "$work/README.md"
  fi
  mkdir -p "$work/$dest"
  for file in "${files[@]}"; do
    name="$(basename "$file" | tr -c 'A-Za-z0-9._\n-' '-')"
    cp "$file" "$work/$dest/$name"
  done
  git -C "$work" add -A
  git -C "$work" commit -q -m "Screenshots for issue #$ISSUE_NUMBER (pull request #$PR_NUMBER, $short_sha)"
}

pushed=false
for attempt in 1 2 3; do
  commit_screenshots
  if git -C "$work" push -q "$remote" "HEAD:refs/heads/$branch" 2> /dev/null; then
    pushed=true
    break
  fi
  echo "::notice::Push to $branch was rejected (attempt $attempt); retrying on the new branch tip."
done
if [[ "$pushed" != 'true' ]]; then
  echo "::warning::Could not push the screenshots to the $branch branch (branch protection?). They are still in the workflow artifact."
  exit 1
fi
commit="$(git -C "$work" rev-parse HEAD)"

case "${TEST_OUTCOME:-}" in
  success) result='The test suite passed on this commit.' ;;
  failure) result='The test suite did not pass on this commit; the coder will fix it.' ;;
  *) result='The test suite did not run to completion.' ;;
esac

comment="$RUNNER_TEMP/screenshots-comment.md"
{
  # Not a feedback prefix: the coder never acts on this comment.
  printf 'Squadron tester screenshots of pull request #%s on commit `%s`.\n\n' "$PR_NUMBER" "$short_sha"
  printf '%s See the [workflow run](%s).\n\n<!-- squadron-screenshots -->\n' "$result" "$RUN_URL"
  index=0
  for file in "${files[@]}"; do
    index=$((index + 1))
    original="$(basename "$file")"
    name="$(tr -c 'A-Za-z0-9._\n-' '-' <<< "$original")"
    caption=''
    if [[ -n "$captions" ]]; then
      caption="$(jq -r --arg name "$original" '.[$name] // "" | tostring' "$captions")"
    fi
    # Captions come from the agent: keep one short line of plain text.
    caption="$(tr -d '\r<>[]`|' <<< "$caption" | head -n 1 | cut -c 1-200)"
    if [[ -z "$caption" ]]; then
      caption="$(sed -E 's/\.[a-z]+$//; s/^[0-9]+[-_]?//; s/[-_]+/ /g' <<< "$original")"
    fi
    printf '\n#### %d. %s\n\n![%s](%s/%s/blob/%s/%s/%s?raw=true)\n' \
      "$index" "$caption" "$caption" "$GITHUB_SERVER_URL" "$GITHUB_REPOSITORY" "$commit" "$dest" "$name"
  done
} > "$comment"

url="$(gh issue comment "$ISSUE_NUMBER" --repo "$GITHUB_REPOSITORY" --body-file "$comment")"
output "comment-url=$url"
echo "Published ${#files[@]} screenshots: $url"
