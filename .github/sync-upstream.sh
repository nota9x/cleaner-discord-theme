#!/usr/bin/env bash
set -euo pipefail

branch=$1
upstream=$2
target="refs/heads/$branch"

git fetch --no-tags "$upstream" HEAD
source=$(git rev-parse FETCH_HEAD)

git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'

git fetch --no-tags origin "$target"
for attempt in 1 2 3; do
    base=$(git rev-parse FETCH_HEAD)
    if git merge-base --is-ancestor "$source" "$base"; then
        echo "The fork already contains $source."
        exit 0
    fi

    git -c advice.detachedHead=false switch --detach "$base"
    if ! git merge --no-commit --no-ff "$source"; then
        git rev-parse --verify -q MERGE_HEAD >/dev/null || exit 1
        conflicts=$(git diff --name-only --diff-filter=U -- . \
            ':(exclude)theme.css' ':(exclude)README.md' ':(exclude)update.py')
        if [[ -n "$conflicts" ]]; then
            printf '::error::Upstream conflicts in source files.\n%s\n' "$conflicts"
            git merge --abort
            exit 1
        fi
    fi

    # Retain the fork's build script and regenerate the published files.
    git restore --source="$base" --staged --worktree -- update.py
    python3 update.py "$source"
    git add -- README.md theme.css
    git diff --cached --check -- README.md theme.css
    git commit -m 'chore: sync upstream theme'

    if git push origin "HEAD:$target"; then
        exit 0
    fi

    git fetch --no-tags origin "$target"
    if [[ $(git rev-parse FETCH_HEAD) == "$base" ]]; then
        exit 1
    fi
    echo "Fork branch advanced during sync attempt $attempt. Retrying from its latest commit."
done

echo '::error::The fork branch kept advancing during the upstream sync.'
exit 1
