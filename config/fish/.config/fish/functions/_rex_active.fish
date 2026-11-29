function _rex_active -d 'True in a Rex terminal that is not inside tmux'
    # The functions shared by the tmux and Rex setups (fworktree, fclone,
    # git_pr_cleanup, gh_pr_review, ...) branch on this. TMUX wins: tmux
    # started inside a Rex terminal inherits REX_BLOCK, and its panes belong
    # to tmux.
    not set -q TMUX; and set -q REX_BLOCK
end
