English | [繁體中文](README.zh-TW.md)

# autoloop — an autonomous development loop

Lets Claude Code develop a repo round after round on its own: each round starts a separate headless worker that does one slice of work. Anything that needs a human decision is set aside, and the rest of the loop keeps going.

> The skill's prompts, and the progress files it writes into your repo (PLAN, STATUS, NEEDS-USER, slice logs), are in Traditional Chinese. Markers such as `[核准]` (approve) and `- 里程碑：` (milestone) below are written exactly as the files use them.

## Subcommands

| Subcommand | What it does |
|---|---|
| `/autoloop init` | Prepares the repo. A new repo gets a harness built from scratch (instruction file, PLAN/STATUS/NEEDS-USER, acceptance checklist, subagents, settings); a repo that already has one gets its instruction file slimmed down. Then it writes the permission rules, ignore entries, the repo's loop settings `.autoloop.json` (tracked) and this machine's install state `.autoloop/install.json` (not tracked). Run it once per repo, and again after every reinstall of the skill |
| `/autoloop run` | Makes this session the main loop. Each round it calls the skill's `run-round.sh` to start a separate `claude -p` worker (a decision round if NEEDS-USER has an OPEN item, otherwise an implementation round), cleans up, writes a one-line summary and starts the next round. Decision rounds sort out what needs you (and mark which items it blocks); the loop carries on with the unaffected items and shows what is waiting for you in the title and notifications. It stops only when everything is blocked, when there is uncommitted half-done work, or when the context is too large |
| `/autoloop resolve` | Call it in another session when the loop stops or something is waiting for you. It explains why the loop stopped, what needs deciding, and the consequences of each option, with a recommendation. Once you decide, it waits for the gap between two rounds (the main session starts no new round meanwhile), writes the decision into the repo following the supervisor flow, and the main session carries on by itself. Adding work, approving or shelving proposals while the loop runs also goes through it. It writes documents only; its model is checked against the decision round's settings |
| `/autoloop audit` | Call it by hand when you want to know whether the architecture itself is wrong (at a milestone, or when the direction feels off). It does not read the developer's design reasoning; it judges again from the requirements, constraints, code and dependencies, writes its report to `.autoloop/audit/`, and states conclusions only as proposals, which you take to `resolve` if you adopt them. Read-only; its model is checked against the decision round's settings |

Two more features that need no command:
- **Milestone acceptance**: when a PLAN item marked `- 里程碑：<name>｜完成後：驗收` is done, the main session starts an acceptance round on its own. It gets only the spec and your decisions, uses the product as a user would, then compares with PLAN to find acceptance criteria that were missed, and writes a report and proposals.
- **Profiles**: `LOOP_PROFILE=strict` (for real development) or `explore` (for experiments and prototypes) in `.autoloop.json`. Explore mode only trims each round's quality steps (only the fastest gate tier, one-line criteria, and so on); the safety mechanisms (a single writer, STOP, stall detection) stay the same.

## Two rules that keep the loop on track

- **New work the agent finds can only be proposed.** It goes into the slice log and an `[核准]` (approve) line in your waiting list, and enters PLAN only once you approve it. A proposal stays on the list until you deal with it; if it waits too long it is only marked overdue, never removed. At init you can choose to drop the approval step.
- **Proposals must be falsifiable.** Acceptance criteria, plans and proposals each come with "how to tell it worked / what not working looks like" and "where it is most likely wrong". Anything that cannot say what failure looks like is kept as a record only.

The main session's summary shows the product / non-product ratio of recent slices, and reminds you once after three non-product slices in a row.

## Where it is installed, and the version check

Every executable piece (the round launcher, prompts, context measurement, version, platform adapters and their specs) lives in `skills/autoloop/assets/`; no script is placed in your repo. The skill can be installed per user (`~/.claude/skills/`, `npx skills add -g`) or per repo (`<repo>/.claude/skills/`, without `-g`); `init` writes the path it finds into `.autoloop/install.json` and the permission rules.

`/autoloop run` refuses to start unless the version and build in `.autoloop/install.json` both match the installed skill, and only tells you to rerun `/autoloop init`; it never fixes this itself. So after every reinstall a running loop stops at the end of its current round, and each repo needs `/autoloop init` again before it can continue.

## Requirements and limits

- **Claude Code on macOS only.** The runner uses only the system's `bash` (macOS's built-in 3.2 is enough) and `perl`; nothing else to install. The Linux adapter is written but not verified yet; native Windows and other agents (Codex) are planned, see [TODO.md](../../TODO.md).
- **Workers are separate Claude Code CLI processes**, which you install and sign in to separately: `curl -fsSL https://claude.ai/install.sh | bash`, then run `claude` to sign in. Workers started from the Claude desktop app use your subscription by default, not `ANTHROPIC_API_KEY`; to bill an API key, choose `LOOP_WORKER_AUTH=api-key` at init. Each round's summary says which one was actually used.
- **No model is prescribed.** `assets/init.md` describes what each role (init, the run main session, implementation rounds, decision rounds) does and what it needs. At the start, `/autoloop init` looks up the platform's official model and effort documentation, suggests combinations, and lets you choose the model and effort for implementation rounds, decision rounds and the run main session (or type your own); they are written to the repo's `.autoloop.json` (`LOOP_MODEL_*`, `LOOP_EFFORT_*`). `run` checks at the start that the main session matches the settings and asks you to confirm if not.
- **Settings**: timeouts, budget, the leftover-process list, context thresholds and the notification command are `LOOP_*` settings too. Repo rules go in `.autoloop.json` (tracked), anything specific to this machine in `.autoloop/local.json` (not tracked), and environment variables override both. `bash <assets>/run-round.sh settings` lists every setting's current value and where it came from; they are explained in `assets/init.md` and `assets/RUNNER.md`.
- **Several repos on one machine**: implementation rounds queue automatically (a machine-wide slot in `~/.cache/autoloop`, using flock, released by the kernel when a process dies). By default the slot is shared (implementation rounds of different repos run in parallel). An item whose acceptance includes load-sensitive checks such as performance measurements gets `[獨占]` (exclusive) in its PLAN title (or the field `- 獨占：是`), and its round has the whole machine to itself. An item that needs a device other repos on the machine also use (a real phone, a simulator) gets `[獨占:手機]` (or the field `- 獨占：手機`): only that device is locked, and the machine stays shared. `/autoloop init` finds such items and suggests the marks; no environment variable is needed (`LOOP_QUEUE_MODE=off` takes a repo out of the queue). Decision rounds do not queue.
- **Platform adapters**: the runner (`run-round.sh`) is a platform-free core. Which agent runs the workers and on which OS is decided by two kinds of adapter, `assets/agents/<name>.sh` and `assets/os/<name>.sh`; the tool mapping for interactive sessions is in `assets/hosts/<name>.md`. Today there are only Claude Code and POSIX (verified on macOS only). To add a platform, write adapters to the function contract in section 0 of `assets/RUNNER.md` and run its acceptance checklist. `LOOP_AGENT_IMPLEMENT` / `LOOP_AGENT_DECIDE` choose the agent.
- **Outside the desktop app** you lose the title, the sidebar's blue dot and phone notifications; everything else is the same (`assets/run.md` has the fallback rules).

## Updating

Reinstall (see the [root README](../../README.md#install)), then rerun `/autoloop init` in every repo. What changed in each version is in [CHANGELOG.md](../../CHANGELOG.md).
