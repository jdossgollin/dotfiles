#!/usr/bin/env bash

# One-time move from the claude-skills layout to agent-skills with gh skill.
# Before: the personal clone at $GITHUB_REPOS/jdossgollin/claude-skills,
# ~/.claude/skills a symlink to its skills/ folder (holding links to the lab
# clone and to npx copies), CLI links into its bin/, and opencode's skills
# linked from ~/.agents/skills. Each step checks its own condition, so the
# script is safe to run again, and it changes nothing until the renamed repo
# answers on GitHub. Delete this script once both Macs have run it.
# Only links are removed; the clone is moved with mv, never copied or deleted.

MIGRATE_ANCHOR="${GITHUB_REPOS:-$HOME/Documents/Github}/jdossgollin"
MIGRATE_OLD="$MIGRATE_ANCHOR/claude-skills"
MIGRATE_NEW="${AGENT_SKILLS_DIR:-$MIGRATE_ANCHOR/agent-skills}"

if ! git ls-remote -q https://github.com/jdossgollin/agent-skills >/dev/null 2>&1; then
    echo "migrate: jdossgollin/agent-skills not reachable yet (the GitHub rename, or a login); nothing changed."
    return 2>/dev/null || exit 0
fi

# The clone, with any local work, moves into place.
if [[ -d "$MIGRATE_OLD/.git" ]] && [[ ! -e "$MIGRATE_NEW" ]]; then
    mv "$MIGRATE_OLD" "$MIGRATE_NEW" && git -C "$MIGRATE_NEW" remote set-url origin https://github.com/jdossgollin/agent-skills \
        && echo "migrate: moved $MIGRATE_OLD to $MIGRATE_NEW"
fi

# Links its skills/ folder held while ~/.claude/skills pointed there
# (humanizer, impeccable, and the lab's zotero, pdf-extract and mdtidy).
if [[ -d "$MIGRATE_NEW/skills" ]]; then
    for link in "$MIGRATE_NEW"/skills/*; do
        [[ -L "$link" ]] && rm "$link" && echo "migrate: removed link $link"
    done
fi

# ~/.claude/skills becomes a plain folder for gh skill.
if [[ -L "$HOME/.claude/skills" ]]; then
    rm "$HOME/.claude/skills" && echo "migrate: replaced the ~/.claude/skills link with a folder"
fi
mkdir -p "$HOME/.claude/skills"

# Links into the old clone: CLIs and ~/.claude's links (CLAUDE.md, rules,
# agents) are repointed; retired CLIs and the skills opencode read through
# ~/.agents/skills are removed.
for link in "$HOME"/.local/bin/* "$HOME"/.claude/* "$HOME"/.agents/skills/*; do
    [[ -L "$link" ]] || continue
    target="$(readlink "$link")"
    [[ "$target" == "$MIGRATE_OLD"/* ]] || continue
    rel="${target#"$MIGRATE_OLD"/}"
    if [[ "$link" != "$HOME"/.agents/skills/* ]] && [[ -e "$MIGRATE_NEW/$rel" ]]; then
        ln -sfn "$MIGRATE_NEW/$rel" "$link" && echo "migrate: repointed $link"
    else
        rm "$link" && echo "migrate: removed old link $link"
    fi
done

true
