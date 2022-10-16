#!/usr/bin/env zsh
# GitTools Module - zsh entry points for the shared git scripts.
# The logic lives in common/git/bin and is registered as git aliases by setup.sh.

cherry_pick_pr() {
    # Usage: cherry_pick_pr <commit_hash> <destination_branch>
    git cherry-pick-pr "$@"
}

clear_git_branch() {
    git clear-branches "$@"
}
