# Kira Linux: activate the nearest .venv when entering a project, leave it when going out.
# Sourced by Alpine's /etc/zsh/zshrc for every interactive zsh. Opt out per user with
# `zshrcd_blacklist=(kira-autovenv)` in ~/.zshenv.
#
# Nothing in the venv is sourced: activating by `source .venv/bin/activate` would run
# code from whatever repo you just cd'd into. We only set VIRTUAL_ENV and PATH, and only
# for a .venv that looks like a real venv (pyvenv.cfg) and belongs to the current user.
# A venv you activated by hand is never touched.

export VIRTUAL_ENV_DISABLE_PROMPT=1   # the prompt theme draws the venv segment itself

typeset -g _KIRA_AUTOVENV=""

_kira_autovenv() {
  local dir=$PWD found=""
  while [[ -n $dir ]]; do
    if [[ -f $dir/.venv/pyvenv.cfg && -x $dir/.venv/bin/python && -O $dir/.venv ]]; then
      found=$dir/.venv
      break
    fi
    [[ $dir == / ]] && break
    dir=${dir:h}
  done

  [[ $found == $_KIRA_AUTOVENV ]] && { _kira_autovenv_path; return }

  if [[ -n $_KIRA_AUTOVENV ]]; then
    path=(${path:#$_KIRA_AUTOVENV/bin})
    unset VIRTUAL_ENV
    _KIRA_AUTOVENV=""
  fi

  # a venv the user activated themselves wins
  [[ -n $VIRTUAL_ENV ]] && return

  if [[ -n $found ]]; then
    export VIRTUAL_ENV=$found
    _KIRA_AUTOVENV=$found
    unset PYTHONHOME
    _kira_autovenv_path
  fi
}

# the venv's bin first on PATH; also repairs it when ~/.zshrc re-exports PATH after us
_kira_autovenv_path() {
  [[ -n $_KIRA_AUTOVENV && ${path[1]} != $_KIRA_AUTOVENV/bin ]] &&
    path=($_KIRA_AUTOVENV/bin ${path:#$_KIRA_AUTOVENV/bin})
}

autoload -Uz add-zsh-hook
add-zsh-hook chpwd _kira_autovenv
# first prompt of a new shell (after ~/.zshrc has set PATH) and a safety net after each command
add-zsh-hook precmd _kira_autovenv
