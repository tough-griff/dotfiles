#!/bin/sh
# Runs git worktree-branch-delete against throwaway repos. Usage: sh tests/worktree-branch-delete.sh
set -u

script=$(cd "$(dirname "$0")/../home/private_dot_config/git" && pwd)/worktree-branch-delete.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Keep the user's config (signing, hooks, aliases) out of the test repos.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

n=0
failures=0

# test_case <name>: start a case in a fresh repo with one commit and a sub/ directory.
test_case() {
  name=$1
  n=$((n + 1))
  root=$tmp/$n
  repo=$root/repo
  git init -q -b main "$repo"
  mkdir "$repo/sub"
  touch "$repo/sub/f"
  git -C "$repo" add sub
  git -C "$repo" commit -qm init
}

# worktree <dir> <branch>: add a worktree at $root/<dir> on a new branch.
worktree() {
  git -C "$repo" worktree add -q "$root/$1" -b "$2"
}

# run <dir> [args...]: run the alias from $root/<dir>, saving its output and status.
run() {
  dir=$root/$1
  shift
  out=$(cd "$dir" && git -c "alias.wbd=!sh \"$script\"" wbd "$@" 2>&1 </dev/null)
  status=$?
}

fail() {
  failures=$((failures + 1))
  printf 'FAIL %s: %s\n' "$name" "$1"
  printf '  output: %s\n' "$out"
}

expect_ok() {
  [ "$status" -eq 0 ] || fail "exited $status, expected 0"
}

# expect_error <text>: the run failed and printed <text>.
expect_error() {
  if [ "$status" -eq 0 ]; then
    fail "exited 0, expected an error"
  fi
  case $out in
    *"$1"*) ;;
    *) fail "output lacks '$1'" ;;
  esac
}

expect_branch() {
  git -C "$repo" show-ref --verify --quiet "refs/heads/$1" || fail "branch $1 is gone"
}

expect_no_branch() {
  ! git -C "$repo" show-ref --verify --quiet "refs/heads/$1" || fail "branch $1 still exists"
}

expect_dir() {
  [ -e "$root/$1/sub/f" ] || fail "worktree $1 is gone or emptied"
}

expect_no_dir() {
  [ ! -e "$root/$1" ] || fail "worktree $1 still exists"
}

test_case "merged branch by name"
worktree wt a
run repo a
expect_ok
expect_no_branch a
expect_no_dir wt

test_case "unmerged branch is refused"
worktree wt b
git -C "$root/wt" commit -q --allow-empty -m wip
run repo b
expect_error "not fully merged"
expect_branch b
expect_dir wt

test_case "unmerged branch with --force"
worktree wt b
git -C "$root/wt" commit -q --allow-empty -m wip
run repo --force b
expect_ok
expect_no_branch b
expect_no_dir wt

test_case "merged into upstream but not HEAD"
git -C "$repo" branch base
worktree wt u
git -C "$root/wt" commit -q --allow-empty -m wip
git -C "$repo" branch -f base u
git -C "$repo" branch -q --set-upstream-to=base u
run repo u
expect_ok
expect_no_branch u

test_case "dirty worktree needs -f"
worktree wt d
touch "$root/wt/dirty"
run repo d
expect_error "modified or untracked"
expect_branch d
run repo -f d
expect_ok
expect_no_branch d
expect_no_dir wt

test_case "relative path from a subdirectory"
worktree wt c
run repo/sub ../../wt
expect_ok
expect_no_branch c
expect_no_dir wt

test_case "path with a space"
worktree "wt g" g
run repo "../wt g"
expect_ok
expect_no_branch g
expect_no_dir "wt g"

test_case "from inside the target worktree"
worktree wt d
run wt .
expect_error "cd out of it first"
expect_branch d
expect_dir wt

test_case "from a subdirectory of the target, by branch"
worktree wt d
run wt/sub d
expect_error "cd out of it first"
expect_branch d
expect_dir wt

test_case "from another worktree's subdirectory, by path"
worktree wt-e e
worktree wt-x x
run wt-x/sub ../../wt-e
expect_ok
expect_no_branch e
expect_no_dir wt-e
expect_branch x
expect_dir wt-x

test_case "main worktree is refused"
worktree wt x
run wt main
expect_error "main working tree"
expect_branch main

test_case "detached worktree"
git -C "$repo" worktree add -q --detach "$root/wt"
run repo ../wt
expect_error "has no branch checked out"
expect_dir wt

test_case "branch without a worktree"
git -C "$repo" branch e
run repo e
expect_error "no worktree for branch e"
expect_branch e

test_case "unknown name"
run repo nope
expect_error "no branch or worktree named nope"

test_case "no arguments"
run repo
expect_error "usage"

if [ "$failures" -gt 0 ]; then
  printf '%d failure(s) in %d tests\n' "$failures" "$n"
  exit 1
fi
printf 'all %d tests passed\n' "$n"
