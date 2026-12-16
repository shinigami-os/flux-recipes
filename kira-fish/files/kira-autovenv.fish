# Kira Linux: activate the nearest .venv when entering a project, leave it when going out (the fish twin of
# /etc/zsh/zshrc.d/kira-autovenv.zsh). Opt out with an empty ~/.config/fish/conf.d/kira-autovenv.fish.
#
# Nothing in the venv is sourced: activate.fish would run code from whatever repo you just cd'd into. Only VIRTUAL_ENV
# and PATH are set, and only for a .venv that looks like a real venv (pyvenv.cfg) and belongs to the current user.
# A venv you activated by hand is never touched.

status is-interactive; or return

set -gx VIRTUAL_ENV_DISABLE_PROMPT 1
set -g _kira_autovenv_dir ""

# on each cd, and before each prompt (the first one, and after a command that changed PATH)
function _kira_autovenv --on-variable PWD --on-event fish_prompt
    set -l dir $PWD
    set -l found ""
    while true
        if test -f $dir/.venv/pyvenv.cfg -a -x $dir/.venv/bin/python -a -O $dir/.venv
            set found $dir/.venv
            break
        end
        test "$dir" = /; and break
        set dir (path dirname -- $dir)
    end

    if test "$found" = "$_kira_autovenv_dir"
        _kira_autovenv_path
        return
    end

    if test -n "$_kira_autovenv_dir"
        set -l i (contains -i -- $_kira_autovenv_dir/bin $PATH); and set -e PATH[$i]
        set -e VIRTUAL_ENV
        set -g _kira_autovenv_dir ""
    end

    # a venv the user activated themselves wins
    set -q VIRTUAL_ENV; and return

    if test -n "$found"
        set -gx VIRTUAL_ENV $found
        set -g _kira_autovenv_dir $found
        set -e PYTHONHOME
        _kira_autovenv_path
    end
end

# the venv's bin first on PATH
function _kira_autovenv_path
    test -n "$_kira_autovenv_dir"; or return
    test "$PATH[1]" = $_kira_autovenv_dir/bin; and return
    set -l i (contains -i -- $_kira_autovenv_dir/bin $PATH); and set -e PATH[$i]
    set -gx PATH $_kira_autovenv_dir/bin $PATH
end
