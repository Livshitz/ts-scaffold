#!/usr/bin/env bash
# Plays land.sh through on repositories made up here. Needs git and node; no network.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); place=$(mktemp -d); trap 'rm -rf "$place"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
is() { [ "$2" = "$3" ] || { echo "WRONG $1: got '$2', wanted '$3'"; exit 1; }; echo "right $1"; }
version() { node -p "require('$1/package.json').version"; }
bump() { sed -i.bak "s/\"version\": \"[^\"]*\"/\"version\": \"$2\"/" "$1/package.json"; rm "$1/package.json.bak"; }

start() { # origin at 1.0.9; "run" released 1.0.10 from a shallow checkout and left a changed file behind; "other" is someone who merges
  c="$place/$1"; mkdir "$c"; git init -q --bare -b main "$c/origin"; git clone -q "$c/origin" "$c/other" 2>/dev/null
  printf '{\n  "name": "x",\n  "version": "1.0.9",\n  "description": "a"\n}\n' > "$c/other/package.json"; echo built > "$c/other/out"
  git -C "$c/other" add -A; git -C "$c/other" commit -qm start; git -C "$c/other" push -q origin HEAD:main
  git clone -q --depth 1 "file://$c/origin" "$c/run"; bump "$c/run" 1.0.10; git -C "$c/run" commit -qam 'release 1.0.10'; git -C "$c/run" tag v1.0.10
  echo rebuilt > "$c/run/out"
}
merge() { git -C "$c/other" add -A; git -C "$c/other" commit -qm "$1"; git -C "$c/other" push -q origin HEAD:main; }
land() { (cd "$c/run" && bash "$here/land.sh" main) > "$c/log" 2>&1 || { cat "$c/log"; echo "WRONG: land.sh failed"; exit 1; }; git -C "$c/other" pull -q --rebase --tags origin main; }

start quiet; land
is 'nobody merged' "$(version "$c/other") $(git -C "$c/other" tag)" '1.0.10 v1.0.10'

start file; echo hi > "$c/other/new"; merge 'a file'; land
is 'a merge in between: both are there' "$(version "$c/other") $(cat "$c/other/new") $(git -C "$c/other" tag)" '1.0.10 hi v1.0.10'
is 'the files of the release are untouched' "$(version "$c/run") $(cat "$c/run/out") $(ls "$c/run" | tr '\n' ' ')" '1.0.10 rebuilt out package.json '
is 'no work folder is left' "$(git -C "$c/run" worktree list | wc -l | tr -d ' ')" 1

start beside; sed -i.bak 's/"a"/"b"/' "$c/other/package.json"; rm "$c/other/package.json.bak"; merge 'the line beside the version'; land
is 'a merge that changed the line beside the version' "$(version "$c/other") $(node -p "require('$c/other/package.json').description")" '1.0.10 b'

start higher; bump "$c/other" 1.1.0; merge 'a higher version by hand'; land
is 'a higher version set by hand stays' "$(version "$c/other") $(git -C "$c/other" log -1 --format=%s)" '1.1.0 a higher version by hand'

start lower; bump "$c/other" 1.0.9-x; merge 'a lower version by hand'; land
is 'a lower one does not' "$(version "$c/other")" 1.0.10

start twice; echo 1 > "$c/other/new"; merge 'first'
cat > "$c/origin/hooks/pre-receive" <<EOF
#!/bin/sh
# the first two pushes of the release meet someone who was quicker
n=\$(cat "$c/n" 2>/dev/null || echo 0); echo \$((n+1)) > "$c/n"; [ \$n -ge 2 ]
EOF
chmod +x "$c/origin/hooks/pre-receive"; land
is 'refused more than once' "$(version "$c/other") $(cat "$c/other/new")" '1.0.10 1'

start closed; printf '#!/bin/sh\nexit 1\n' > "$c/origin/hooks/pre-receive"; chmod +x "$c/origin/hooks/pre-receive"
if (cd "$c/run" && bash "$here/land.sh" main) > "$c/log" 2>&1; then echo 'WRONG: a branch that takes nothing passed'; exit 1; fi
is 'a branch that takes nothing ends the run' "$(grep -c '::error::' "$c/log")" 1
