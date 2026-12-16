# Kira Linux for fish: the environment /etc/profile gives sh and zsh (fish never reads it), and the aliases of Kira's
# ~/.zshrc. A file of the same name in ~/.config/fish/conf.d replaces this one.

if status is-login
    set -gx PATH /usr/local/sbin /usr/local/bin /usr/bin /bin /usr/sbin /sbin
    set -q LANG; or set -gx LANG C.UTF-8
end
set -gx SVDIR /etc/sv
set -q EDITOR; or set -gx EDITOR vi
set -q VISUAL; or set -gx VISUAL vi

status is-interactive; or return

alias ...='cd ../..'
alias ....='cd ../../..'
alias ll='ls -lh'
alias la='ls -lah'
alias l='ls -CF'
alias cp='cp -i'
alias mv='mv -i'
alias df='df -h'
alias du='du -h'
alias free='free -h'
alias grep='grep --color=auto'

abbr --add gs git status
abbr --add ga git add
abbr --add gc git commit
abbr --add gp git push
abbr --add gl git log --oneline --graph --decorate
abbr --add gd git diff
abbr --add gco git checkout
abbr --add gb git branch
