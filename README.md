English | [繁體中文](README.zh-TW.md)

# skills

A collection of Agent Skills (in the `SKILL.md` format). They target Claude Code for now; the layout follows the open [Agent Skills](https://agentskills.io) spec, so each skill can later be marked as supporting other tools.

## Install

With the [skills CLI](https://github.com/vercel-labs/skills), which lists the skills for you to pick and asks which agents to install them for:

```bash
npx skills add Youmenomi/skills -g
```

Without Node, or to install for Claude Code only:

```bash
git clone https://github.com/Youmenomi/skills.git && cd skills && ./install.sh
```

Both copy `skills/<name>/` to `~/.claude/skills/<name>/`. To update, run the same command again, then follow the skill's own update steps.

## Skills

| Skill | What it does |
|---|---|
| [autoloop](skills/autoloop/README.md) | An autonomous development loop: each round a separate headless worker does one slice of work, decisions that need you are set aside without stopping the loop, and `resolve` / `audit` help you decide and review the architecture |

## Contributing

How the repo is laid out, how changes are tested and how releases are made: [CONTRIBUTING.md](CONTRIBUTING.md) (in Traditional Chinese).

## License

[LICENSE](LICENSE)
