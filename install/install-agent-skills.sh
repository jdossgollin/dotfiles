#!/usr/bin/env bash

# Third-party Claude Code skills, installed with the `skills` CLI (npx, no
# global npm install). The CLI unpacks each skill into ~/.agents/skills/<name>
# and symlinks it from ~/.claude/skills. That directory symlinks into the
# claude-skills repo, so the link shows up there and is gitignored: these are
# reprovisioned per machine, not vendored.
#
# Run after install-node.sh (needs npx) and install-claude-code.sh.
#
# Skills are pinned, not auto-updated: an installed skill is skipped below, and
# the CLI copies files rather than tracking a repo. Update deliberately with
# `npx --yes skills update <name> --global`. See .claude/MAINTENANCE.md.

# Skip in CI (avoids network install in headless test runs)
if [[ -n "${CI:-}" ]]; then
    echo "Skipped: agent skills (CI environment)"
    return 2>/dev/null || exit 0
fi

# The mattpocock/skills set was vendored into claude-skills/skills on
# 2026-12-04. Remove what this script used to install for it:
# - the ~/.claude/skills/<name> symlink, which sits where the vendored folder
#   now goes and would block `git pull` there. Only a symlink into
#   ~/.agents/skills is removed; a real folder is the vendored copy.
# - the copy in ~/.agents/skills/<name> and its entry in the skills CLI's lock
#   file, so `npx skills update` cannot reinstall it. A copy is removed only
#   when the lock records it as from mattpocock/skills, since other skills in
#   ~/.agents/skills may share these names.
# Never use `npx skills remove` for these: it also deletes the vendored
# folder at ~/.claude/skills/<name>.
FORMER_AGENT_SKILLS=(
    grill-me grilling teach wayfinder grill-with-docs domain-modeling research
    prototype to-spec to-tickets handoff wait-what to-questionnaire
    setup-matt-pocock-skills diagnosing-bugs tdd codebase-design implement
    wizard writing-for-agents
)
for skill_dir in "${FORMER_AGENT_SKILLS[@]}"; do
    link="$HOME/.claude/skills/$skill_dir"
    if [[ -L "$link" ]]; then
        target="$(readlink "$link")"
        if [[ "${target%/}" == *".agents/skills/$skill_dir" ]]; then
            rm "$link"
            echo "agent skill: removed old $skill_dir link (now vendored in claude-skills)"
        else
            echo "Warning: $link is a symlink to $target; remove it before pulling claude-skills."
        fi
    fi
done
# Other agents the skills CLI detected got their own links into
# ~/.agents/skills/<name>; remove those too, so none is left dangling.
name_args=()
for skill_dir in "${FORMER_AGENT_SKILLS[@]}"; do name_args+=(-o -name "$skill_dir"); done
while IFS= read -r other; do
    target="$(readlink "$other")"
    if [[ "${target%/}" == *".agents/skills/$(basename "$other")" ]]; then
        rm "$other"
        echo "agent skill: removed old link $other"
    fi
done < <(find "$HOME"/.[!.]* -maxdepth 4 -type l \( "${name_args[@]:1}" \) 2>/dev/null)
# The CLI keeps its lock under $XDG_STATE_HOME when that is set.
if [[ -n "${XDG_STATE_HOME:-}" ]]; then
    lock="$XDG_STATE_HOME/skills/.skill-lock.json"
else
    lock="$HOME/.agents/.skill-lock.json"
fi
if [[ -f "$lock" ]] && ! command -v python3 >/dev/null 2>&1; then
    echo "Warning: python3 not found; old mattpocock entries in $lock and their copies in ~/.agents/skills were not removed."
elif [[ -f "$lock" ]]; then
    python3 - "$lock" "$HOME/.agents/skills" "${FORMER_AGENT_SKILLS[@]}" <<'PY' \
        || echo "Warning: could not clean mattpocock entries from $lock"
import json, os, shutil, stat, sys, tempfile
path, copies, names = sys.argv[1], sys.argv[2], sys.argv[3:]
with open(path) as f:
    data = json.load(f)
skills = data["skills"]
def from_pocock(entry):
    return isinstance(entry, dict) and any(
        "mattpocock/skills" in str(entry.get(k, "")) for k in ("source", "sourceUrl"))
gone = [n for n in names if from_pocock(skills.get(n))]
if gone:
    # Write the pruned lock first, so a failed copy removal below cannot
    # leave entries that `npx skills update` would reinstall.
    for n in gone:
        del skills[n]
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(data, f, indent=2)
            f.write("\n")
        os.chmod(tmp, stat.S_IMODE(os.stat(path).st_mode))
        os.replace(tmp, path)
    except BaseException:
        os.unlink(tmp)
        raise
    print(f"agent skill: dropped {len(gone)} mattpocock entries from {path}")
for n in gone:
    copy = os.path.join(copies, n)
    if os.path.isdir(copy) and not os.path.islink(copy):
        try:
            shutil.rmtree(copy)
            print(f"agent skill: removed old {n} copy from ~/.agents/skills")
        except OSError as e:
            print(f"Warning: could not remove {copy}: {e}")
PY
fi

if ! command -v npx >/dev/null 2>&1; then
    echo "Warning: npx not found; skipping agent skills."
    return 2>/dev/null || exit 0
fi

# <repo>:<installed skill directory name>
AGENT_SKILLS=(
    # Strips AI-writing tells (inflated symbolism, em-dash overuse, rule of
    # three) from prose. Based on Wikipedia's "Signs of AI writing" guide.
    "blader/humanizer:humanizer"
    # Designs, critiques, and polishes frontend UI. Downloads a checksummed
    # program on first use; telemetry is off via IMPECCABLE_NO_TELEMETRY in
    # claude-skills/settings.shared.json.
    "pbakaus/impeccable:impeccable"
)

for entry in "${AGENT_SKILLS[@]}"; do
    repo="${entry%%:*}"
    skill_dir="${entry##*:}"
    link="$HOME/.claude/skills/$skill_dir"
    target="$HOME/.agents/skills/$skill_dir"

    # -e follows symlinks, so a broken link fails this test and gets rebuilt.
    if [[ -e "$link/SKILL.md" ]]; then
        echo "agent skill: $skill_dir already installed"
        continue
    fi

    echo "Installing agent skill: $repo..."
    # --skill takes only the named skill from a repo that holds several.
    npx --yes skills add "$repo" --skill "$skill_dir" --global --yes \
        || echo "Warning: could not install agent skill $repo"

    # The CLI writes a symlink relative to ~/.claude/skills, but that path is
    # itself a symlink into the claude-skills repo, so the relative target
    # resolves against the repo and dangles. Rebuild it as an absolute link.
    if [[ -d "$target" ]] && [[ ! -e "$link/SKILL.md" ]]; then
        ln -sfn "$target" "$link"
    fi

    if [[ -e "$link/SKILL.md" ]]; then
        echo "agent skill: $skill_dir ready"
    else
        echo "Warning: agent skill $skill_dir did not resolve at $link"
    fi
done
