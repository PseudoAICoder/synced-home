# synced-home

**Your homedir conf, on every Mac, backed up.**

Copy and paste this instruction to your agent:

```
Set up my homedir sync according to https://github.com/PseudoAICoder/synced-home/blob/main/SKILL.md
```

[![Watch the 55-second explainer](demo/poster.png)](https://github.com/PseudoAICoder/synced-home/raw/main/demo/how-it-works.mp4)

*Click the picture to watch the 55-second explainer ([`demo/how-it-works.mp4`](demo/how-it-works.mp4)).*

An agent skill (for Claude Code and other agents that read `SKILL.md`) that
keeps your configuration files (shell, git, editor, terminal, SSH config, AI
agent instructions and the like) in one synced folder, linked into your home
folder and backed up daily. It runs on macOS and Linux.

## What it does

Your config moves into one folder that a sync service keeps on every machine
(the *store*), and four mechanisms do the rest:

- **Links.** A file or folder you edit by hand is moved into the store, and a
  symlink is left where it was. One real file, so a change on one machine is on
  all of them.
- **Copies.** A file that its program rewrites stays where it is, and a snapshot
  is kept in the store. Each machine keeps its own snapshots, so machines never
  overwrite each other. Copies are backed up but do not flow between machines.
- **Aliases.** A second name for a file you already sync, so two programs read
  the same file.
- **Backups.** Once a day the whole store is written to a tar, with retention
  (dense recent history, a few older ones, nothing older than 90 days).

The store can live in iCloud Drive (the default on a Mac, as
`~/Documents/homedir`), Dropbox, Google Drive, Box, OneDrive, Syncthing, or a
plain local folder. The skill asks you where.

## How a setup goes

1. The agent scans your home folder (read-only) and builds a selection page.
2. You choose Link, Copy, Alias or Don't sync for every item, add comments, and
   paste the result back to the agent. Nothing moves before that.
3. The agent applies your choices with the bundled script, installs a small
   shell startup hook (bash, zsh or fish) that syncs and backs up in the
   background, and leaves a short note for coding agents.
4. You get a guide page describing your own setup.

On the next machine, one `restore` command rebuilds everything. `uninstall` puts
every file back as it was.

## Install

The line at the top is all you need: the agent fetches the skill and follows it.
To install it as a skill instead:

```sh
pnpm dlx skills add PseudoAICoder/synced-home     # or: npx skills add PseudoAICoder/synced-home
# or by hand, for Claude Code:
git clone https://github.com/PseudoAICoder/synced-home ~/.claude/skills/synced-home
```

## What is in here

| Path | What it is |
|---|---|
| `SKILL.md` | The instructions the agent follows |
| `scripts/homedir` | The engine: one bash script (bash 3.2 and later), no dependencies |
| `scripts/catalog.tsv` | Known config files and how to treat them |
| `scripts/test.sh` | The test suite |
| `assets/` | Templates for the selection page and the guide, with sample data |
| `references/how-it-works.md` | Background for the agent: why it is built this way, troubleshooting |
| `demo/` | The explainer video and its source |

## Status

New. The test suite passes on macOS (bash 3.2), Debian and Alpine, and the whole
flow has been run end to end in Docker and on one real Mac with iCloud. It has
not yet been tried with a real Dropbox, Google Drive, Box or OneDrive folder, or
on a second real machine. The explainer video predates Linux support and shows
iCloud only.

Things to know before you use it:

- Secrets are your call. Private keys, password stores and login tokens are
  refused, but config files that contain tokens can be synced if you choose to,
  and every backup tar holds whatever was in the store that day.
- A sync service keeps only the latest version, which is why the daily backups
  exist. They live in the same store, so they protect against mistakes, not
  against losing the sync account.

## Tests

```sh
bash scripts/test.sh /tmp/synced-home-sandbox
```

The suite runs in a sandbox home folder and never touches your own.

## License

MIT
