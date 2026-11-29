function _rex_session_id -a label -d 'Print the ID of the Rex session with this exact label'
    # Rex counterpart of `tmux has-session -t =NAME`: prints nothing and
    # returns 1 when no session has the label. Labels are not unique in Rex,
    # so the first match wins.
    rex ls --json | jq -er --arg label "$label" \
        'first(.sessions[] | select(.label == $label) | .session_id)' 2>/dev/null
end
