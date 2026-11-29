function _rex_worktree_session -a session_name worktree_dir -d 'Open a Rex session for a worktree: an nvim tab and a fish tab'
    # Rex twin of the tmux session block at the end of fworktree, which calls
    # this when running in Rex. The nvim tab stays active.
    set -l sid (rex new $session_name -c $worktree_dir --window nvim --json -- nvim . | jq -r .session_id)
    or return 1
    rex window new fish -s $sid -c $worktree_dir --focus=false >/dev/null
    or return 1
    _rex_switch $sid; or return 1

    echo "Rex session '$session_name' created in $worktree_dir."
end
