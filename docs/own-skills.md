# Own skills

- The user's own skills live in `~/Source/Projects/skills` (https://github.com/TheClooneyCollection/skills). `~/.agents/skills/clooney/` is a vendored copy; never edit it.
- Change a skill there and push to `main`. Then always update it in dotfiles (`~`) in the same task, without asking: `.bin/skill-manager update --source clooney` (plus `import --source clooney skills/<name>` and its three `.gitignore` link lines for a new skill), and commit. It tracks latest `main`; do not pin `--ref`.
- `maintain-skills` stays in `~/.agents/skills/local/` because it drives `.bin/skill-manager`.
