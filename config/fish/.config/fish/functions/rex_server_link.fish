function rex_server_link -d "Point Rex for Mac's server copy at the bundled server, which this Mac lets run"
    argparse h/help r/restart -- $argv; or return 2

    if set -q _flag_help
        echo 'Usage: rex_server_link [-r|--restart]'
        echo
        echo "Rex for Mac runs its local server from a copy in Application Support,"
        echo 'and this Mac kills binaries outside /Applications. This replaces the'
        echo "copy for the installed build with a symlink to the server bundled in"
        echo '/Applications/Rex.app. Run it after an app update when the ctrl+a'
        echo 'keys and Custom actions stop working. See config/rex/README.md.'
        echo
        echo '  -r, --restart  quit and reopen Rex, which starts the server'
        return 0
    end

    set -l app /Applications/Rex.app
    set -l bundled "$app/Contents/Helpers/Rex Server.rex"
    if not test -x "$bundled/Contents/MacOS/rex"
        echo "rex_server_link: no bundled server at $bundled" >&2
        return 2
    end

    set -l build (/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' $app/Contents/Info.plist)
    or return 2
    set -l dir ~/Library/Application\ Support/com.superlogical.rex/RexServer/Versions/$build
    set -l copy "$dir/Rex Server.app"

    set -l linked
    if test "$(readlink "$copy" 2>/dev/null)" = "$bundled"
        echo "Rex build $build already uses the bundled server."
    else
        set linked 1
        mkdir -p $dir; or return 2
        rm -rf "$copy"; or return 2
        ln -s "$bundled" "$copy"; or return 2
        echo "Rex build $build now uses the bundled server."
    end

    # The killed copy exits with 137; through the link the bundled one runs.
    if not "$copy/Contents/MacOS/rex" version >/dev/null 2>&1
        echo "rex_server_link: the server at $copy does not run" >&2
        return 2
    end

    if set -q _flag_restart
        if pgrep -xq Rex
            osascript -e 'quit app "Rex"'; or return 2
            while pgrep -xq Rex
                sleep 0.2
            end
        end
        open -a $app; or return 2
        echo 'Rex restarted; `rex client ls` lists it once it is connected.'
    else if set -q linked[1]
        echo 'Quit and reopen Rex to start the server (or pass --restart).'
    end
end
