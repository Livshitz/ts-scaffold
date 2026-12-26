#!/usr/bin/env bash
# land.sh <branch> [folder of package.json]
# Pushes the release commit (HEAD, a version bump) and the new tags, also when someone merged since the checkout: the bump goes on top of that.
# Works in a folder of its own, so the files of the release stay as they are for the steps that follow (publish, checks).
set -euo pipefail
branch=$1; file=${2:-.}/package.json; file=${file#./}
released=$(git rev-parse HEAD)
place=$(mktemp -d); trap 'git worktree remove --force "$place/w" 2>/dev/null || true; rm -rf "$place"' EXIT
git worktree add -q --detach "$place/w" "$released"

on_top() { # the release commit on top of what is on the branch now
  git fetch -q origin "$branch"; local now; now=$(git rev-parse FETCH_HEAD)
  cd "$place/w"; git checkout -q --detach "$released"
  if git rebase -q "$now" >/dev/null 2>&1; then return; fi
  # The merge changed the same lines, e.g. the version itself: take the branch as it is and put only our version in, if it is the higher one.
  git rebase --abort 2>/dev/null || true
  git checkout -q --detach "$now"
  if git show "$released:$file" | node -e '
    const fs = require("fs"), file = process.argv[1], text = fs.readFileSync(file, "utf8");
    const ours = JSON.parse(fs.readFileSync(0, "utf8")).version, theirs = JSON.parse(text).version;
    const a = ours.split(/[.-]/).map(Number), b = theirs.split(/[.-]/).map(Number), i = a.findIndex((n, k) => n !== b[k]);
    console.log("version: released " + ours + ", on the branch " + theirs);
    if (i < 0 || a[i] < b[i]) process.exit(3);
    fs.writeFileSync(file, text.replace(/("version"\s*:\s*")[^"]*"/, (_, start) => start + ours + "\""));
  ' "$file"; then git commit -q -C "$released" -- "$file"
  else [ $? = 3 ] || exit 1; echo "the branch is already there: nothing to add"; fi
}

for try in 1 2 3 4 5; do
  if git -C "$place/w" push origin "HEAD:refs/heads/$branch"; then
    git push origin --tags || echo "::warning::the release is on $branch, but its tag was refused"
    exit 0
  fi
  echo "refused, try $try: someone merged since; on top of that"
  (on_top)
done
echo "::error::the version bump could not be pushed to $branch"; exit 1
