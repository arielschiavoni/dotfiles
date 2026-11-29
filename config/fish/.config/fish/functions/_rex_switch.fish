function _rex_switch -a session_id -d 'Show a Rex session in the app (tmux switch-client)'
    # session.select is an app action, so the app needs Remote Control on
    # (Settings > General). The popups set REX_CLIENT to the app that pressed
    # the key (config/rex/.config/rex/helpers.lua), which `rex do` then
    # targets; without it, rex picks the only connected app.
    rex do session.select session_id=$session_id >/dev/null
    or begin
        echo "_rex_switch: could not show $session_id - is Remote Control on in Rex's settings?" >&2
        return 1
    end
end
