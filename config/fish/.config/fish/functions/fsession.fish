function fsession -d 'Pick a zoxide directory with fzf and open the Rex session named after it'
    # The session is named after the directory's last two components
    # (repo/main, as fworktree names worktrees). When no session has the
    # name, it is created in that directory with an nvim tab and a fish tab,
    # nvim active. Directories under $HOME show as ~.
    #
    # Runs in a Rex popup with hold, so a cancel returns 0 (popup closes) and
    # only real errors return 1 (popup stays open with the message).
    set -l pick (zoxide query --list | string replace -r -- "^$(string escape --style=regex $HOME)" '~' \
        | fzf --scheme=path --no-sort --prompt 'session> ')
    or return 0 # fzf cancelled
    test -n "$pick"; or return 0

    set -l dir (string replace -r -- '^~' $HOME $pick)
    # -n drops the empty parts of leading and trailing slashes; the range keeps
    # the last two, or the only one for a directory right under /
    set -l parts (string split -n / -- $dir)
    set -l name (string join / -- $parts[-2..-1])

    set -l sid (_rex_session_id $name)
    if test -z "$sid"
        set sid (rex new $name -c $dir --window nvim --json -- nvim . | jq -r .session_id)
        or return 1
        rex window new fish -s $sid -c $dir --focus=false >/dev/null
        or return 1
    end
    _rex_switch $sid
end
