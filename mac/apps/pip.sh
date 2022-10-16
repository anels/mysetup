#!/usr/bin/env bash
# Python package installation script (uses pipx for CLI tools)
# Must be sourced from setup.sh (requires the info, command_exists and error helpers)

info "Installing Applications from pip..."

# CLI tools - installed via pipx (each gets its own venv)
PIPX_PACKAGES=(
    "git-fame"
    "fava"
    "git-playback"  # https://github.com/jianli/git-playback
)

if command_exists pipx; then
    # A failing pipx must not abort setup under set -e
    PIPX_INSTALLED="$(pipx list --short 2>/dev/null || true)"
    for pkg in "${PIPX_PACKAGES[@]}"; do
        # Exact match on the first column, so a "." in a name is not a wildcard
        if printf '%s\n' "$PIPX_INSTALLED" | awk -v p="$pkg" '$1 == p { found = 1 } END { exit !found }'; then
            echo -e "  \033[90m$pkg (already installed)\033[0m"
        else
            echo -e "  Installing \033[32m$pkg\033[0m..."
            if ! install_output="$(pipx install "$pkg" 2>&1)"; then
                echo -e "  \033[31mFailed to install $pkg\033[0m"
                printf '    %s\n' "$(printf '%s\n' "$install_output" | tail -n 1)"
            fi
        fi
    done
else
    error "pipx is not installed. Run: brew install pipx"
fi

# pipx install git+https://github.com/beancount/beanprice.git
# pipx install pricehist
