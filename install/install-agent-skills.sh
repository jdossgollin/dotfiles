#!/usr/bin/env bash

# Agent skills, installed with `gh skill` at user scope for Claude Code and
# opencode. gh copies each skill into the harness's own folder
# (~/.claude/skills, and opencode's), so an edit reaches a session only after
# it is pushed and this script (or `gh skill update --all`) runs again.
#
# Order matters: the lab's set first, then the personal set with --force, so a
# personal skill wins where a name is in both. impeccable is pinned to a tag;
# humanizer is vendored in jdossgollin/agent-skills, since gh skill cannot
# install it (its SKILL.md sits at the repo root). See .claude/MAINTENANCE.md.

# Skip in CI (avoids network install in headless test runs)
if [[ -n "${CI:-}" ]]; then
    echo "Skipped: agent skills (CI environment)"
    return 2>/dev/null || exit 0
fi

if ! command -v gh >/dev/null 2>&1 || ! gh skill --help >/dev/null 2>&1; then
    echo "Warning: gh with the skill command not found; skipping agent skills."
    return 2>/dev/null || exit 0
fi

# The personal repo must answer before anything changes: on a fresh machine gh
# may not be logged in yet, and before the GitHub rename the repo is not there.
if ! gh repo view jdossgollin/agent-skills >/dev/null 2>&1; then
    echo "Warning: jdossgollin/agent-skills not reachable (gh login, or the rename); skipping agent skills."
    return 2>/dev/null || exit 0
fi

# Run install/migrate-claude-skills.sh first on a Mac set up before the rename:
# gh skill must not write through an old ~/.claude/skills link into a clone.
if [[ -L "$HOME/.claude/skills" ]]; then
    echo "Warning: ~/.claude/skills is still a link; run install/migrate-claude-skills.sh first."
    return 2>/dev/null || exit 0
fi
mkdir -p "$HOME/.claude/skills"

for agent in claude-code opencode; do
    gh skill install dossgollin-lab/agent-skills --all --agent "$agent" --scope user --force \
        || echo "Warning: could not install the lab skills for $agent"
    gh skill install jdossgollin/agent-skills --all --agent "$agent" --scope user --force \
        || echo "Warning: could not install the personal skills for $agent"
    # Designs, critiques, and polishes frontend UI. Downloads a checksummed
    # program on first use; telemetry is off via IMPECCABLE_NO_TELEMETRY in
    # agent-skills/settings.shared.json.
    gh skill install pbakaus/impeccable .agents/skills/impeccable --pin skill-v4.11.0 \
        --allow-hidden-dirs --agent "$agent" --scope user --force \
        || echo "Warning: could not install impeccable for $agent"
done

# The opencode background service reads skills at start, so it restarts to see these.
if command -v opencode >/dev/null 2>&1; then
    opencode service restart >/dev/null 2>&1 || echo "Warning: could not restart the opencode service; restart it to see new skills."
fi
