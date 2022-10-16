#!/usr/bin/env bash
# macOS Setup Script v1.0
# Must run as normal user (not root)
set -euo pipefail

if [[ $EUID -eq 0 ]]; then
    echo "Please run this script as a normal user, not root."
    exit 1
fi

# -P resolves symlinks, so the same repo reached by two paths registers one include.path
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

# Setup logging
LOG_DIR="$SCRIPT_DIR/log"
mkdir -p "$LOG_DIR"
LOG_FILE="$LOG_DIR/setup_$(date +%Y%m%d%H%M%S).log"
exec > >(tee -a "$LOG_FILE") 2>&1

#----------------------------------------------------------------------
# Helper Functions
#----------------------------------------------------------------------

info() {
    echo ""
    echo -e "\033[32m$1\033[0m"
    echo "------------------------------------"
}

warn() {
    echo -e "\033[33m$1\033[0m"
}

error() {
    echo -e "\033[31m$1\033[0m"
}

command_exists() {
    command -v "$1" &>/dev/null
}

create_symlink() {
    local source="$1"
    local target="$2"

    if [[ ! -e "$source" ]]; then
        error "Source path does not exist: $source"
        return 1
    fi

    local target_dir
    target_dir="$(dirname "$target")"
    mkdir -p "$target_dir"

    if [[ -L "$target" ]]; then
        # It's a symlink, just remove it to recreate
        rm -f "$target"
    elif [[ -e "$target" ]]; then
        # It's a real file/dir, back it up
        local backup_time
        backup_time="$(date +%Y%m%d_%H%M%S)"
        local backup_path="${target}.backup_${backup_time}"
        mv "$target" "$backup_path"
        warn "Existing file found at $target. Backed up to $backup_path"
    fi

    ln -s "$source" "$target"
    echo -e "\033[32mCreated symlink: $target -> $source\033[0m"
}

#----------------------------------------------------------------------
# Main Setup
#----------------------------------------------------------------------

info "Starting macOS Setup Script v1.0"

# Install Homebrew
if ! command_exists brew; then
    info "Installing Homebrew..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

    # Add Homebrew to PATH for Apple Silicon or Intel
    if [[ -f /opt/homebrew/bin/brew ]]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [[ -f /usr/local/bin/brew ]]; then
        eval "$(/usr/local/bin/brew shellenv)"
    fi

    if ! command_exists brew; then
        error "Homebrew is not on PATH. Open a new shell and re-run this script."
        exit 1
    fi
fi

# Disable Homebrew analytics
brew analytics off

# Install applications
info "Installing Applications from Homebrew..."
# One failed cask must not stop the dotfile symlinks below
brew bundle --file="$SCRIPT_DIR/Brewfile" || warn "Some Brewfile items failed to install. Continuing. Re-run: brew bundle --file=$SCRIPT_DIR/Brewfile"

source "$SCRIPT_DIR/apps/pip.sh"

# One Python for every uv project: install 3.14 and make it the global default
if command_exists uv; then
    uv python install 3.14 --default || warn "Could not install Python 3.14 through uv"
    uv python pin --global 3.14 || warn "Could not set the global Python pin to 3.14"
fi

# Setup VS Code if installed
if command_exists code; then
    info "Setting up VS Code..."
    source "$SCRIPT_DIR/vscode/vscode.sh"

    # VS Code has no include directive, so the script merges shared and machine settings into a real file
    python3 "$SCRIPT_DIR/../common/vscode/merge_settings.py" || warn "VS Code settings were not generated. Re-run: python3 common/vscode/merge_settings.py"
else
    warn "VS Code 'code' command not found. Install VS Code manually, then re-run to link settings and extensions."
fi

# Git configuration
info "Setting up Git..."

# Includes and shared aliases are registered by one script for both platforms.
# Single quotes inside it keep a path with spaces intact when git hands the alias to sh.
GIT_BIN_DIR="$(cd "$SCRIPT_DIR/../common/git/bin" && pwd -P)"
bash "$GIT_BIN_DIR/git-setup-config" "$SCRIPT_DIR/dotfiles" "$HOME" "$GIT_BIN_DIR"

# Dotfiles setup
info "Setting up dotfiles..."

# Create .zshrc.local if it doesn't exist (machine-specific config)
LOCAL_RC="$HOME/.zshrc.local"
if [[ ! -f "$LOCAL_RC" ]]; then
    cp "$SCRIPT_DIR/dotfiles/zshrc.local.template" "$LOCAL_RC"
    echo -e "\033[32mCreated .zshrc.local at: $LOCAL_RC from template\033[0m"
else
    warn ".zshrc.local already exists at: $LOCAL_RC"
fi

# Symlink .zshrc
create_symlink "$SCRIPT_DIR/dotfiles/.zshrc" "$HOME/.zshrc"

# Claude Code global rules, shared between machines. ~/.claude/CLAUDE.md imports it with @shared.md
create_symlink "$SCRIPT_DIR/../common/claude/shared.md" "$HOME/.claude/shared.md"

# Symlink shell modules
MODULES_DIR="$HOME/.config/shell/modules"
mkdir -p "$MODULES_DIR"
for module_file in "$SCRIPT_DIR/dotfiles/modules/"*.sh; do
    if [[ -f "$module_file" ]]; then
        create_symlink "$module_file" "$MODULES_DIR/$(basename "$module_file")"
    fi
done

info "Setup completed successfully!"
