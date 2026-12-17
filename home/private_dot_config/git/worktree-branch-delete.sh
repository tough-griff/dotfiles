#!/bin/sh
# Usage: git worktree-branch-delete [-f|--force] <branch|worktree-path>
# Removes the worktree, then deletes its branch (only if merged, unless forced).
set -eu

# Git runs aliases from the repo top level; resolve relative paths from where the user was.
cd "${GIT_PREFIX:-.}"

force=
case ${1-} in
  -f | --force)
    force=--force
    shift
    ;;
esac
: "${1:?usage: git worktree-branch-delete [-f|--force] <branch|worktree-path>}"

if git show-ref --verify --quiet "refs/heads/$1"; then
  branch=$1
  worktree=$(git worktree list --porcelain | awk -v ref="branch refs/heads/$1" '
    /^worktree / { path = substr($0, 10) }
    $0 == ref { print path }
  ')
  if [ -z "$worktree" ]; then
    echo "no worktree for branch $branch" >&2
    exit 1
  fi
elif [ -d "$1" ]; then
  worktree=$(cd "$1" && pwd -P)
  branch=$(git -C "$worktree" branch --show-current)
  if [ -z "$branch" ]; then
    echo "worktree $1 has no branch checked out" >&2
    exit 1
  fi
else
  echo "no branch or worktree named $1" >&2
  exit 1
fi

# Leave the worktree first so removing it doesn't delete our cwd.
cd "$(git worktree list --porcelain | awk '/^worktree / { print substr($0, 10); exit }')"
unset GIT_DIR GIT_WORK_TREE

if [ -n "$force" ]; then
  delete=-D
else
  delete=-d
  # Mirror `git branch -d`: merged into its upstream if set, else HEAD.
  target=$(git rev-parse --verify --quiet "$branch@{upstream}") || target=HEAD
  if ! git merge-base --is-ancestor "$branch" "$target"; then
    echo "branch $branch is not fully merged; use --force to delete anyway" >&2
    exit 1
  fi
fi

git worktree remove $force "$worktree"
git branch "$delete" "$branch"
