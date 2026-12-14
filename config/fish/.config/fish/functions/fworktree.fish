function fworktree -d 'Select a repo in ~/repos, create a git worktree, and open a Rex session with nvim and fish'
    # Exit codes matter: this runs in a Rex popup with hold, which closes the popup
    # on success and keeps it open on failure. So a deliberate user cancellation
    # returns 0 (popup closes quietly), and only real errors return 1 (popup
    # stays up so the message is readable).

    # List only first-level subdirs (exact depth 2) and pipe to fzf
    set -l repo_dir (fd . --type d --min-depth 2 --max-depth 2 $HOME/repos | fzf)
    or return 0 # fzf cancelled

    test -n "$repo_dir"; or return 0

    set -l base_branch (git -C "$repo_dir" branch --format='%(refname:short)' | fzf --prompt="Select base branch: ")
    or return 0 # fzf cancelled

    test -n "$base_branch"; or return 0

    read -P "Worktree name (also used as branch name): " wt_name
    test -n "$wt_name"; or return 0

    # Fetch latest changes from remote
    git -C "$repo_dir" fetch origin
    or begin
        echo "Error: failed to fetch from origin." >&2
        return 1
    end

    git -C "$repo_dir" worktree add "$wt_name" -b "$wt_name" "$base_branch"
    or begin
        echo "Error: failed to create worktree '$wt_name' from '$base_branch'." >&2
        return 1
    end

    set -l worktree_dir "$repo_dir$wt_name"
    set -l repo_name (basename "$repo_dir")
    set -l session_name "$repo_name/$wt_name"

    # An nvim tab and a fish tab; the nvim tab stays active
    set -l sid (rex new $session_name -c $worktree_dir --window nvim --json -- nvim . | jq -r .session_id)
    or return 1
    rex window new fish -s $sid -c $worktree_dir --focus=false >/dev/null
    or return 1
    _rex_switch $sid; or return 1

    echo "Rex session '$session_name' created in $worktree_dir."
end
