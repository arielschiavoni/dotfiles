function _clone_session -a repo_full_name -d 'Create (or reuse) a Rex session that clones org/repo as a bare repo with worktrees'
    set -l url "https://github.com/$repo_full_name"
    echo $url

    set -l sid (_rex_session_id $repo_full_name)
    if test -z "$sid"
        # A tab named fish that clones, then stays as a shell in the
        # default branch's worktree (git_clone_bare cds there)
        set sid (rex new $repo_full_name -c $HOME/repos --window fish --json -- \
            fish -c "git_clone_bare $(string escape -- $url); and exec fish" | jq -r .session_id)
        or return 1
    end
    _rex_switch $sid
end
