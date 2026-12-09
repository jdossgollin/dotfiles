#!/usr/bin/env bash

# Setup logging
mkdir -p ~/.dotfiles/logs
LOG_FILE="$HOME/.dotfiles/logs/install_$(date '+%Y%m%d_%H%M%S').log"
exec 1> >(tee "${LOG_FILE}")
exec 2> >(tee "${LOG_FILE}" >&2)
echo "Installation started at $(date '+%Y-%m-%d %H:%M:%S')"

# Error handling
set -e
trap 'echo "[$(date "+%Y-%m-%d %H:%M:%S")] Error on line $LINENO. Exit code: $?" | tee -a "${LOG_FILE}"' ERR

# Get current dir (so we can run this script from anywhere)
export DOTFILES_DIR DOTFILES_CACHE
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTFILES_CACHE="$DOTFILES_DIR/.cache.sh"

# Get access to platform detection functions
. "$DOTFILES_DIR/system/.function"

# Platform-specific initialization
if is-macos; then
    echo "Detected macOS"
    BREW_PREFIX="$(get-brew-prefix)"

    # Initialize Homebrew if installed
    if [[ -x "${BREW_PREFIX}/bin/brew" ]]; then
        eval "$("${BREW_PREFIX}/bin/brew" shellenv)"
        # Only add to .zprofile if not already present
        if ! grep -q 'brew shellenv' ~/.zprofile 2>/dev/null; then
            echo "eval \"\$(${BREW_PREFIX}/bin/brew shellenv)\"" >> ~/.zprofile
        fi
    fi
elif is-linux; then
    echo "Detected Linux"
    # Ensure apt is up to date
    if is-apt-available; then
        sudo apt-get update
    fi
fi

# Platform-specific package installation
if is-macos; then
    . "$DOTFILES_DIR/install/install-brew.sh"
    . "$DOTFILES_DIR/install/install-zsh.sh"
    . "$DOTFILES_DIR/install/install-brew-cask.sh"
    . "$DOTFILES_DIR/install/install-fonts.sh"
elif is-linux; then
    . "$DOTFILES_DIR/install/install-apt.sh"
    . "$DOTFILES_DIR/install/install-zsh.sh"
    . "$DOTFILES_DIR/install/install-fonts.sh"
fi

# Cross-platform installations
. "$DOTFILES_DIR/install/install-pixi.sh"
. "$DOTFILES_DIR/install/install-conda.sh"
. "$DOTFILES_DIR/install/install-node.sh"
. "$DOTFILES_DIR/install/install-julia.sh"
. "$DOTFILES_DIR/install/install-claude-code.sh"
. "$DOTFILES_DIR/install/install-agent-skills.sh"
. "$DOTFILES_DIR/install/install-playwright.sh"

# Symbolic links for shell, git, etc (same for all platforms)
ln -sfv "$DOTFILES_DIR/runcom/.zshenv" ~
ln -sfv "$DOTFILES_DIR/runcom/.zshrc" ~
ln -sfv "$DOTFILES_DIR/runcom/.latexmkrc" ~
ln -sfv "$DOTFILES_DIR/runcom/.p10k.zsh" ~
ln -sfv "$DOTFILES_DIR/apps/git/.gitconfig" ~
ln -sfv "$DOTFILES_DIR/apps/git/.gitignore_global" ~
ln -sfv "$DOTFILES_DIR/apps/wezterm/wezterm.lua" ~/.wezterm.lua
mkdir -p ~/.config/zed
ln -sfv "$DOTFILES_DIR/apps/zed/settings.json" ~/.config/zed/settings.json

# Per-machine path anchors (GITHUB_REPOS, GDRIVE_*) -> ~/.dotfiles/.paths
. "$DOTFILES_DIR/install/install-paths.sh"
# Load it so the rest of install can use the anchors ($CLAUDE_SKILLS_DIR etc).
[[ -f "$DOTFILES_DIR/.paths" ]] && source "$DOTFILES_DIR/.paths"

# VSCodium settings (platform-specific paths)
if is-macos; then
    VSCODIUM_USER_DIR="$HOME/Library/Application Support/VSCodium/User"
elif is-linux; then
    VSCODIUM_USER_DIR="$HOME/.config/VSCodium/User"
fi
if [[ -n "$VSCODIUM_USER_DIR" ]]; then
    mkdir -p "$VSCODIUM_USER_DIR"
    ln -sfv "$DOTFILES_DIR/apps/.vscode/settings.json" "$VSCODIUM_USER_DIR/settings.json"
fi
. "$DOTFILES_DIR/install/install-codium.sh"

# Harper (spelling and grammar checker in Zed) user dictionary (platform-specific paths)
if is-macos; then
    HARPER_DICT_DIR="$HOME/Library/Application Support/harper-ls"
elif is-linux; then
    HARPER_DICT_DIR="$HOME/.config/harper-ls"
fi
if [[ -n "$HARPER_DICT_DIR" ]]; then
    mkdir -p "$HARPER_DICT_DIR"
    ln -sfv "$DOTFILES_DIR/apps/harper/dictionary.txt" "$HARPER_DICT_DIR/dictionary.txt"
fi

# Claude Code configuration
mkdir -p ~/.claude

# Install Claude skills repo (includes global/AGENTS.md and skills)
# Location comes from .paths ($CLAUDE_SKILLS_DIR); fall back per-platform.
if [[ -z "${CLAUDE_SKILLS_DIR:-}" ]]; then
    # Convention: repos live at $GITHUB_REPOS/<owner>/<repo> (set in .paths).
    if is-macos; then
        CLAUDE_SKILLS_DIR="${GITHUB_REPOS:-$HOME/Documents/Github}/jdossgollin/claude-skills"
    else
        CLAUDE_SKILLS_DIR="$HOME/.local/share/jdossgollin/claude-skills"
    fi
fi
mkdir -p "$(dirname "$CLAUDE_SKILLS_DIR")"
if [ -d "$CLAUDE_SKILLS_DIR/.git" ]; then
    echo "Updating Claude skills..."
    git -C "$CLAUDE_SKILLS_DIR" pull --quiet
else
    echo "Installing Claude skills..."
    git clone https://github.com/jdossgollin/claude-skills "$CLAUDE_SKILLS_DIR" 2>/dev/null || \
        echo "Note: Could not clone claude-skills (private repo — expected in CI). Clone manually if needed."
fi

# Symlink skills, agents, rules, and config files from claude-skills repo
if [ -d "$CLAUDE_SKILLS_DIR" ]; then
    ln -sfnv "$CLAUDE_SKILLS_DIR/skills" ~/.claude/skills
    ln -sfnv "$CLAUDE_SKILLS_DIR/agents" ~/.claude/agents
    ln -sfnv "$CLAUDE_SKILLS_DIR/rules" ~/.claude/rules
    # Global instructions: global/AGENTS.md since the documentation-layout move;
    # the root CLAUDE.md is the fallback for a clone not yet pulled past it.
    if [ -f "$CLAUDE_SKILLS_DIR/global/AGENTS.md" ]; then
        ln -sfv "$CLAUDE_SKILLS_DIR/global/AGENTS.md" ~/.claude/CLAUDE.md
    elif [ -f "$CLAUDE_SKILLS_DIR/CLAUDE.md" ]; then
        ln -sfv "$CLAUDE_SKILLS_DIR/CLAUDE.md" ~/.claude/CLAUDE.md
    fi
    [ -f "$CLAUDE_SKILLS_DIR/dialogue-rules.md" ] && ln -sfv "$CLAUDE_SKILLS_DIR/dialogue-rules.md" ~/.claude/dialogue-rules.md
    # Claude Code settings. ~/.claude/settings.json is GENERATED, never symlinked:
    # shell/sync-settings.py deep-merges settings.shared.json (repo, source of truth
    # for hooks/plugins/policy) with ~/.claude/settings.machine.json (this machine's
    # model choice and permission paths). Seed the machine file on first install.
    if [ ! -f ~/.claude/settings.machine.json ] && [ -f "$CLAUDE_SKILLS_DIR/settings.machine.template.json" ]; then
        cp -v "$CLAUDE_SKILLS_DIR/settings.machine.template.json" ~/.claude/settings.machine.json
        echo "  Edit ~/.claude/settings.machine.json for this machine's model and permission paths."
    fi
    if [ ! -f "$CLAUDE_SKILLS_DIR/shell/sync-settings.py" ]; then
        echo "Warning: sync-settings.py missing; ~/.claude/settings.json not generated."
    elif ! command -v uv &>/dev/null; then
        echo "Warning: uv not found; run shell/sync-settings.py manually to generate ~/.claude/settings.json."
    else
        uv run "$CLAUDE_SKILLS_DIR/shell/sync-settings.py" || \
            echo "Warning: settings sync failed; run shell/sync-settings.py manually."
    fi

    # Link the skills the vault chat uses into ~/.agents/skills, which opencode and
    # other harnesses read and Claude Code does not. Plain symlinks, so an edit in
    # claude-skills reaches every harness at once.
    mkdir -p ~/.agents/skills
    for skill in todoist zotero lit-search; do
        if [ -e ~/.agents/skills/$skill ] && [ ! -L ~/.agents/skills/$skill ]; then
            echo "Warning: ~/.agents/skills/$skill is not a symlink; leaving it alone."
        else
            ln -sfnv "$CLAUDE_SKILLS_DIR/skills/$skill" ~/.agents/skills/$skill
        fi
    done

    # Link skill CLIs (pdf-extract, zotero, todoist, ...) into ~/.local/bin. These
    # are real executables, not aliases, so they work in the non-interactive shells
    # that agent tooling uses. Idempotent; never clobbers a non-symlink.
    if [ -x "$CLAUDE_SKILLS_DIR/bin/link-clis.sh" ]; then
        "$CLAUDE_SKILLS_DIR/bin/link-clis.sh" || \
            echo "Warning: linking skill CLIs failed; run bin/link-clis.sh manually."
    fi

    # Anthropic's document-skills plugin (docx/pdf/pptx/xlsx). The marketplace and
    # the enabled-plugin flag ride along in settings.shared.json, but the
    # marketplace repo still has to be checked out locally.
    #
    # `claude plugin marketplace add` shells out to git with a stripped PATH — no
    # ssh, sed, basename or uname — so its own clone fails. Pre-clone it here and
    # the add step then finds the existing checkout. Both steps are idempotent.
    if [[ -z "${CI:-}" ]] && command -v claude &>/dev/null; then
        MARKETPLACE_DIR="$HOME/.claude/plugins/marketplaces/anthropics-skills"
        if [ ! -d "$MARKETPLACE_DIR/.git" ]; then
            mkdir -p "$(dirname "$MARKETPLACE_DIR")"
            git clone --quiet https://github.com/anthropics/skills "$MARKETPLACE_DIR" || \
                echo "Warning: could not clone the anthropic-agent-skills marketplace."
        fi
        if [ -d "$MARKETPLACE_DIR/.git" ]; then
            claude plugin marketplace add anthropics/skills >/dev/null || \
                echo "Warning: could not register the anthropic-agent-skills marketplace."
            if ! claude plugin list 2>/dev/null | grep -q "document-skills@anthropic-agent-skills"; then
                claude plugin install document-skills@anthropic-agent-skills || \
                    echo "Warning: could not install document-skills; install it manually."
            fi
        fi
    fi
fi

# notes-system's vault chat: its own installer copies the opencode config, adds the
# notes-system block to runcom/.zshenv once, and restarts the opencode service.
NOTES_SYSTEM_DIR="${GITHUB_REPOS:-$HOME/Documents/Github}/jdossgollin/notes-system"
if [ -x "$NOTES_SYSTEM_DIR/_system/scripts/install_opencode.sh" ] && command -v opencode >/dev/null 2>&1; then
    "$NOTES_SYSTEM_DIR/_system/scripts/install_opencode.sh" || \
        echo "Warning: notes-system install_opencode.sh failed; run it manually."
fi

# Set global gitignore
# Generate ~/.gitconfig.local (identity + credential helper, gitignored)
# This is included by .gitconfig via [include] so we never dirty the tracked file.
GITCONFIG_LOCAL="$HOME/.gitconfig.local"

if [[ -f "$DOTFILES_DIR/secrets/.git_identity" ]]; then
    echo "Configuring git identity from secrets..."
    source "$DOTFILES_DIR/secrets/.git_identity"
fi

{
    echo "# Auto-generated by dotfiles install.sh — do not edit manually"
    echo "[core]"
    echo "	excludesfile = ~/.gitignore_global"
    if [[ -n "${GIT_USER_NAME:-}" ]]; then
        echo "[user]"
        echo "	name = $GIT_USER_NAME"
        echo "	email = $GIT_USER_EMAIL"
    fi
    if [[ -n "${GIT_GITHUB_USER:-}" ]]; then
        echo "[github]"
        echo "	user = $GIT_GITHUB_USER"
    fi
    echo "[credential]"
    if is-macos; then
        echo "	helper = osxkeychain"
    elif is-linux; then
        echo "	helper = cache --timeout=3600"
    fi
} > "$GITCONFIG_LOCAL"

if [[ -z "${GIT_USER_NAME:-}" ]]; then
    echo ""
    echo "NOTE: Git identity not configured."
    echo "  1. Copy the template: cp $DOTFILES_DIR/secrets/.git_identity.template $DOTFILES_DIR/secrets/.git_identity"
    echo "  2. Edit with your details"
    echo "  3. Re-run this script"
    echo ""
fi

# Enable permissions for all the binaries in ./bin
find "$DOTFILES_DIR/bin/" -type f -exec chmod +x {} \;

# macOS-specific defaults
if is-macos && command -v dockutil >/dev/null 2>&1; then
    . "$DOTFILES_DIR/macos/dock.sh"
fi

echo ""
echo "Installation complete!"
echo "Log file: ${LOG_FILE}"
echo ""
echo "Next steps:"
echo "  1. Set up git identity (see above if not already done)"
echo "  2. Restart your terminal or run: source ~/.zshrc"
if is-macos; then
    echo "  3. Run 'dotfiles macos' to apply macOS system preferences"
fi
