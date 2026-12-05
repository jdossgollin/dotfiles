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
# - for each skill the CLI's lock file records as from mattpocock/skills: the
#   lock entry, the copy in ~/.agents/skills/<name>, and the links other
#   agents got to it, so `npx skills update` cannot reinstall it and nothing
#   is left dangling. Other skills in ~/.agents/skills may share these names,
#   so nothing is removed there without that lock record.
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
            rm "$link" && echo "agent skill: removed old $skill_dir link (now vendored in claude-skills)" \
                || echo "Warning: could not remove $link; remove it before pulling claude-skills."
        else
            echo "Warning: $link is a symlink to $target; remove it before pulling claude-skills."
        fi
    fi
done
# The CLI keeps its lock under $XDG_STATE_HOME when that is set; an older
# install may have left one in ~/.agents. Clean every lock that exists.
locks=()
[[ -n "${XDG_STATE_HOME:-}" ]] && [[ -f "$XDG_STATE_HOME/skills/.skill-lock.json" ]] \
    && locks+=("$XDG_STATE_HOME/skills/.skill-lock.json")
[[ -f "$HOME/.agents/.skill-lock.json" ]] && locks+=("$HOME/.agents/.skill-lock.json")
if (( ${#locks[@]} )) && ! command -v python3 >/dev/null 2>&1; then
    echo "Warning: python3 not found; old mattpocock entries in ${locks[*]} and their copies in ~/.agents/skills were not removed."
elif (( ${#locks[@]} )); then
    python3 - "$HOME" "${#locks[@]}" "${locks[@]}" "${FORMER_AGENT_SKILLS[@]}" <<'PY' \
        || echo "Warning: could not clean mattpocock entries from ${locks[*]}"
import glob, json, os, shutil, stat, sys, tempfile
home, n_locks = sys.argv[1], int(sys.argv[2])
locks, names = sys.argv[3:3 + n_locks], sys.argv[3 + n_locks:]
copies = os.path.join(home, ".agents", "skills")

def from_pocock(entry):
    return isinstance(entry, dict) and any(
        "mattpocock/skills" in str(entry.get(k, "")) for k in ("source", "sourceUrl"))

def write_atomic(path, data):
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

# Prune every lock first, so a failed removal below cannot leave entries
# that `npx skills update` would reinstall.
gone = set()
for path in locks:
    try:
        with open(path) as f:
            data = json.load(f)
        skills = data["skills"]
        pruned = [n for n in names if from_pocock(skills.get(n))]
        for n in pruned:
            del skills[n]
        if pruned:
            write_atomic(path, data)
            print(f"agent skill: dropped {len(pruned)} mattpocock entries from {path}")
        gone.update(pruned)
    except Exception as e:
        print(f"Warning: could not clean mattpocock entries from {path}: {e}")

for n in sorted(gone):
    target = os.path.join(copies, n)
    # Links other agents got to the copy, in their skill folders
    # (~/.codex/skills, ~/.config/opencode/skills, ~/.gemini/config/skills).
    for pattern in (".*/skills", ".*/*/skills", ".config/*/skills"):
        for link in glob.glob(os.path.join(home, pattern, n)):
            if os.path.islink(link) and os.path.normpath(os.path.join(
                    os.path.dirname(link), os.readlink(link))) == target:
                try:
                    os.unlink(link)
                    print(f"agent skill: removed old link {link}")
                except OSError as e:
                    print(f"Warning: could not remove {link}: {e}")
    if os.path.isdir(target) and not os.path.islink(target):
        try:
            shutil.rmtree(target)
            print(f"agent skill: removed old {n} copy from ~/.agents/skills")
        except OSError as e:
            print(f"Warning: could not remove {target}; delete it by hand: {e}")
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
