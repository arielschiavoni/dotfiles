function _rex_gh_pr_review_window -d "Prepare the PR worktree, then hand the Rex tab over to nvim"
    # Rex twin of _gh_pr_review_window. Runs as the first tab's command of the
    # session gh_pr_review creates in Rex. The inputs arrive as environment
    # variables set with `env` in that command, the counterpart of `tmux -e`.

    function _fail -a message
        echo "" >&2
        echo "  ── PR SETUP FAILED ──────────────────────────────" >&2
        echo "  $message" >&2
        echo "  $GH_PR_REPO#$GH_PR_NUMBER  ($GH_PR_BRANCH)" >&2
        echo "  ─────────────────────────────────────────────────" >&2
        echo "" >&2
        # The tab name shows the failure from the sidebar
        rex window rename "SETUP FAILED" >/dev/null 2>&1
        # Leave a usable shell with the error still on screen.
        cd "$GH_PR_REPO_PATH"
        exec fish
    end

    if not test -d "$GH_PR_WORKTREE"
        git -C "$GH_PR_REPO_PATH/main" pull --ff-only
        or echo "Warning: could not fast-forward main; continuing." >&2

        # Also performs `fetch --all --prune`, so origin/* refs are fresh below.
        git_branch_cleanup "$GH_PR_REPO_PATH"

        set -l wt (basename "$GH_PR_WORKTREE")
        git -C "$GH_PR_REPO_PATH" worktree add $wt -b "$GH_PR_BRANCH" "origin/$GH_PR_BRANCH"
        or git -C "$GH_PR_REPO_PATH" worktree add $wt "$GH_PR_BRANCH" # branch already local
        or _fail "git worktree add failed (see output above)."
    end

    cd "$GH_PR_WORKTREE"; or _fail "worktree directory missing after creation."

    # The worktree exists now, so the second tab cannot race its creation.
    # rex commands without -s act on this terminal's session (REX_BLOCK).
    if test "$GH_PR_MODE" = review
        rex window new tuicr -c "$GH_PR_WORKTREE" --focus=false -- \
            fish -c "tuicr pr $(string escape -- "$GH_PR_REPO#$GH_PR_NUMBER"); exec fish" >/dev/null
        and rex window focus tuicr
    end

    switch "$GH_PR_MODE"
        case review
            nvim .
        case '*'
            # Prefer the local base branch (just fast-forwarded); fall back to the
            # remote ref for PRs stacked on a branch not checked out locally.
            set -l base "$GH_PR_BASE"
            git rev-parse --verify --quiet "refs/heads/$base" >/dev/null
            or set base "origin/$GH_PR_BASE"
            nvim -c ":DiffviewOpen $base...$GH_PR_BRANCH --imply-local"
    end

    # nvim exited or crashed — keep the session alive with a shell in the worktree.
    exec fish
end
