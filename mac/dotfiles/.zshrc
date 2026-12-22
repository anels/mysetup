#!/usr/bin/env zsh
# Zsh Profile Configuration for macOS

# Duplicate-load guard. Never exported: an inherited flag would make child
# processes (VS Code terminals, nested shells) skip this file entirely, so an
# exported value can only be a stale copy from an older profile.
[[ -n ${MY_PROFILE_LOADED:-} && ${(t)MY_PROFILE_LOADED} != *export* ]] && return
typeset -g MY_PROFILE_LOADED=1

zmodload zsh/datetime
zmodload -F zsh/stat b:zstat
PROFILE_LOAD_START=$EPOCHREALTIME

# Dedupe PATH and FPATH
typeset -U path PATH fpath FPATH

#----------------------------------------------------------------------
# Section: Initial Configuration
#----------------------------------------------------------------------

# Homebrew setup (Apple Silicon vs Intel)
if [[ -f /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -f /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
fi

# uv tool install puts executables here. Appended, so Homebrew commands win a name clash.
path+=(~/.local/bin)

# Cache brew prefix (set by brew shellenv above)
_brew_prefix="${HOMEBREW_PREFIX:-}"

#----------------------------------------------------------------------
# Section: Core Functions
#----------------------------------------------------------------------

reload() {
    exec zsh
}

#----------------------------------------------------------------------
# Section: Load Local Configuration
#----------------------------------------------------------------------

if [[ -f ~/.zshrc.local ]]; then
    source ~/.zshrc.local
else
    echo "Warning: ~/.zshrc.local not found. Module imports may be unavailable."
    echo "Create this file in your home directory to customize module imports."
    LOAD_GIT_TOOLS="${LOAD_GIT_TOOLS:-true}"
    LOAD_UTILITY_TOOLS="${LOAD_UTILITY_TOOLS:-true}"
fi

#----------------------------------------------------------------------
# Section: Load Shell Modules
#----------------------------------------------------------------------

MODULES_DIR="$HOME/.config/shell/modules"

if [[ -d "$MODULES_DIR" ]]; then
    if [[ "${LOAD_GIT_TOOLS:-true}" == "true" && -f "$MODULES_DIR/git-tools.sh" ]]; then
        source "$MODULES_DIR/git-tools.sh"
    fi
    if [[ "${LOAD_UTILITY_TOOLS:-true}" == "true" && -f "$MODULES_DIR/utility-tools.sh" ]]; then
        source "$MODULES_DIR/utility-tools.sh"
    fi
fi

#----------------------------------------------------------------------
# Section: Zsh Options & Plugins
#----------------------------------------------------------------------

# History configuration
HISTFILE=~/.zsh_history
HISTSIZE=50000
SAVEHIST=50000
setopt HIST_IGNORE_DUPS
setopt HIST_IGNORE_ALL_DUPS
setopt HIST_FIND_NO_DUPS
setopt HIST_IGNORE_SPACE
setopt HIST_REDUCE_BLANKS
setopt HIST_VERIFY
setopt SHARE_HISTORY
setopt APPEND_HISTORY
setopt INC_APPEND_HISTORY
setopt EXTENDED_HISTORY

# Directory navigation
setopt AUTO_CD
setopt AUTO_PUSHD
setopt PUSHD_IGNORE_DUPS
setopt PUSHD_SILENT

# Docker CLI completions. fpath must be set before compinit runs.
fpath=(~/.docker/completions $fpath)

# Enable completion. Only regenerate .zcompdump once a day.
autoload -Uz compinit
_zcompdump="${ZDOTDIR:-$HOME}/.zcompdump"
zstat -A _zcompdump_mtime +mtime "$_zcompdump" 2>/dev/null || _zcompdump_mtime=(0)
if (( _zcompdump_mtime[1] > EPOCHSECONDS - 86400 )); then
    compinit -C -d "$_zcompdump"
else
    compinit -d "$_zcompdump"
    # compinit only rewrites the dump when the completion set changed, so stamp it
    # here to keep the once-a-day check meaningful.
    touch "$_zcompdump"
fi
unset _zcompdump _zcompdump_mtime

# Case-insensitive completion
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'

# Load zsh plugins (installed via Homebrew)
if [[ -n "$_brew_prefix" && -f "$_brew_prefix/share/zsh-autosuggestions/zsh-autosuggestions.zsh" ]]; then
    source "$_brew_prefix/share/zsh-autosuggestions/zsh-autosuggestions.zsh"
fi
# zsh-syntax-highlighting is sourced at the end of this file, after every widget is bound.

# z - directory jumping
if command -v zoxide &>/dev/null; then
    eval "$(zoxide init zsh)"
elif [[ -n "$_brew_prefix" && -f "$_brew_prefix/etc/profile.d/z.sh" ]]; then
    source "$_brew_prefix/etc/profile.d/z.sh"
fi

# fzf shell integration (zsh keybindings + completion)
if command -v fzf &>/dev/null; then
    _fzf_init=$(fzf --zsh 2>/dev/null)
    if [[ -n "$_fzf_init" ]]; then
        source <(printf '%s\n' "$_fzf_init")
    elif [[ -f ~/.fzf.zsh ]]; then
        source ~/.fzf.zsh
    fi
    unset _fzf_init
fi

#----------------------------------------------------------------------
# Section: Oh-My-Posh Theme Configuration
#----------------------------------------------------------------------

# Set POSH_THEMES_PATH for Homebrew installation
if [[ -z "$POSH_THEMES_PATH" ]]; then
    if command -v oh-my-posh &>/dev/null && [[ -n "$_brew_prefix" ]]; then
        POSH_THEMES_PATH="$_brew_prefix/opt/oh-my-posh/themes"
    fi
fi

MY_THEMES=(
    "avit" "peru" "wopian"
    "amro" "catppuccin_mocha" "catppuccin" "cobalt2" "dracula"
    "emodipt" "gruvbox" "half-life"
    "hotstick.minimal" "huvix" "json" "lambda" "larserikfinholt"
    "marcduiker" "material" "montys" "multiverse-neon"
    "pararussel" "powerline" "probua.minimal"
    "pure" "robbyrussell" "sorin" "space" "spaceship" "star"
    "stelbent-compact.minimal" "the-unnamed" "tokyonight_storm"
    "tonybaloney" "wholespace" "ys" "zash"
)

# Returns 1 when this oh-my-posh version does not ship the theme
set_omp_theme() {
    local theme_file="$POSH_THEMES_PATH/$1.omp.json"
    [[ -f "$theme_file" ]] || return 1
    eval "$(oh-my-posh init zsh --config "$theme_file")"
    return 0
}

# Start at a random theme and walk the list until one exists, otherwise a theme
# removed by an oh-my-posh upgrade would leave the default prompt.
if command -v oh-my-posh &>/dev/null && [[ -d "$POSH_THEMES_PATH" ]]; then
    _n=${#MY_THEMES[@]}
    _start=$((RANDOM % _n))
    for ((_i = 0; _i < _n; _i++)); do
        _t=${MY_THEMES[$(((_start + _i) % _n + 1))]}
        if set_omp_theme "$_t"; then
            echo "Theme: $_t"
            break
        fi
    done
    unset _n _start _i _t
fi

#----------------------------------------------------------------------
# Section: Aliases
#----------------------------------------------------------------------

# Git aliases (from modules)
if [[ "${LOAD_GIT_TOOLS:-true}" == "true" ]]; then
    alias cugb='clear_git_branch'
    alias ccppr='cherry_pick_pr'
fi

# Utility aliases (from modules)
if [[ "${LOAD_UTILITY_TOOLS:-true}" == "true" ]]; then
    alias upall='update_all'
    alias ohis='open_shell_history'
    alias chst='check_website_status'
    alias wimi='get_public_ip'
    alias spath='show_path'
fi

# General aliases
alias ll='ls -lah'
alias la='ls -la'
alias l='ls -l'

# Modern CLI replacements
if command -v eza &>/dev/null; then
    alias ls='eza --icons --git'
fi
command -v bat &>/dev/null && alias cat='bat --paging=never'
command -v kubectl &>/dev/null && alias k='kubectl'

# Plain printenv when given a name, sorted dump otherwise
printenv() {
    if (( $# )); then command printenv "$@"; else env | sort; fi
}

#----------------------------------------------------------------------
# Section: Syntax Highlighting
#----------------------------------------------------------------------

# Must be the last plugin sourced so it wraps every widget bound above
if [[ -n "$_brew_prefix" && -f "$_brew_prefix/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]]; then
    source "$_brew_prefix/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
fi

#----------------------------------------------------------------------
# Section: Finalization
#----------------------------------------------------------------------

# Display load time
PROFILE_LOAD_END=$EPOCHREALTIME
if [[ -n "$PROFILE_LOAD_START" && -n "$PROFILE_LOAD_END" ]]; then
    LOAD_TIME_MS=$(( (PROFILE_LOAD_END - PROFILE_LOAD_START) * 1000 ))
    printf "Profile loaded in %.0fms\n" "$LOAD_TIME_MS"
fi

# Show system info (10% chance, large terminal only)
if command -v fastfetch &>/dev/null; then
    if (( RANDOM % 10 == 0 )) && (( COLUMNS >= 120 )) && (( LINES >= 32 )); then
        fastfetch
    fi
fi
# Extra bin directories, prepended only when they exist
for _extra_bin in "$_brew_prefix/opt/openjdk/bin" "$HOME/.dotnet/tools"; do
    [[ -d "$_extra_bin" ]] && path=("$_extra_bin" $path)
done
unset _extra_bin
