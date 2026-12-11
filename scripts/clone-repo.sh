#!/usr/bin/env bash
# Clone an existing GitHub repo bare and open its workspace. Bound to `prefix + O`.
# Owner picks the folder as in new-repo.sh: your login is personal, any org is work.
set -euo pipefail
me=$(gh api user --jq .login)
owner=$({ echo "$me"; gh org list; } | fzf --reverse --prompt 'owner> ') || exit 0
repo=$(gh repo list "$owner" --limit 1000 --json nameWithOwner --jq '.[].nameWithOwner' \
       | fzf --reverse --prompt 'repo> ') || exit 0
[ "$owner" = "$me" ] && scope=personal || scope=work
dir="$HOME/git/$scope/${repo#*/}"
(cd "$HOME/git/$scope" && "$HOME"/.scripts/clone-bare.sh "git@github.com:$repo.git")
cd "$dir/$(git -C "$dir" symbolic-ref --short HEAD)" && exec "$HOME"/.scripts/workspace.sh
