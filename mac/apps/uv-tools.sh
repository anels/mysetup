#!/usr/bin/env bash
# Python CLI tools, each in its own environment through uv tool install
# Must be sourced from setup.sh (requires the info, command_exists and error helpers)

info "Installing Python CLI tools with uv..."

# Shared with Windows: one tool per line, extra words are uv tool install arguments
UV_TOOLS_FILE="$SCRIPT_DIR/../common/uv/tools.txt"

if ! command_exists uv; then
    error "uv is not installed. Run: brew install uv"
elif [[ ! -f "$UV_TOOLS_FILE" ]]; then
    error "Shared uv tool list not found: $UV_TOOLS_FILE"
else
    # A failing uv or pipx must not abort setup under set -e
    UV_INSTALLED="$(uv tool list 2>/dev/null || true)"
    # Older setups installed these tools with pipx into ~/.local/bin, where uv refuses to
    # overwrite executables it does not manage
    PIPX_INSTALLED=""
    if command_exists pipx; then
        PIPX_INSTALLED="$(pipx list --short 2>/dev/null || true)"
    fi

    while IFS= read -r line; do
        line="${line%%#*}"
        # Word splitting on purpose: name first, then its uv tool install arguments
        # shellcheck disable=SC2206
        words=($line)
        [[ ${#words[@]} -eq 0 ]] && continue
        pkg="${words[0]}"

        # Tool lines are "<name> v<version>"; executable lines below them start with "-"
        if printf '%s\n' "$UV_INSTALLED" | awk -v p="$pkg" '$1 == p { found = 1 } END { exit !found }'; then
            echo -e "  \033[90m$pkg (already installed)\033[0m"
            continue
        fi

        if printf '%s\n' "$PIPX_INSTALLED" | awk -v p="$pkg" '$1 == p { found = 1 } END { exit !found }'; then
            echo -e "  Removing the pipx copy of $pkg first..."
            pipx uninstall "$pkg" >/dev/null 2>&1 || warn "Could not remove the pipx copy of $pkg"
        fi

        echo -e "  Installing \033[32m$pkg\033[0m..."
        if ! install_output="$(uv tool install "${words[@]}" 2>&1)"; then
            echo -e "  \033[31mFailed to install $pkg\033[0m"
            printf '    %s\n' "$(printf '%s\n' "$install_output" | tail -n 1)"
        fi
    done < "$UV_TOOLS_FILE"
fi

# uv tool install git+https://github.com/beancount/beanprice.git
# uv tool install pricehist
