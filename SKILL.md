---
name: synced-home
description: Set up and maintain a synced, backed-up home for someone's configuration files (dotfiles) on macOS or Linux - shell, git, editor, terminal, SSH config, AI agent instructions and similar - by moving them into one synced folder (iCloud Drive by default on a Mac; Dropbox, Google Drive, Box, OneDrive, Syncthing or any other folder a sync service keeps on every machine, or a plain local folder), leaving symlinks in the home folder, snapshotting files that programs rewrite, and taking daily tar backups with retention. Includes an interactive HTML page where the user picks what to sync, and a final HTML guide to how their system works. Use this skill whenever someone wants their dotfiles or settings synced between Macs, Linux machines or both, backed up, "the same on every machine", restored on a new machine, or asks to sync config with iCloud, Dropbox, Google Drive or Syncthing, to symlink dotfiles into a synced folder, to set up a second machine like the first, to check whether a config file is synced or backed up, to add or remove a file from such a setup, to undo such a setup, or to move from an older dotfiles setup to this one - even if they never say "dotfiles" or "symlink".
---

# synced-home: Your homedir conf, on every Mac, backed up.

> **Reading this from the web?** This file is one part of a folder: it needs the
> script, catalog and page templates beside it. Get the whole folder first
> (`git clone https://github.com/PseudoAICoder/synced-home`, into a scratch
> folder or your skills folder) and run every `scripts/...` command from there.

This skill builds one system out of four mechanisms. Keep them straight, because
every decision below follows from them:

- **Links.** A config file or folder is moved into one synced folder (the
  *store*: on a Mac by default `~/Documents/homedir` in iCloud, but the person chooses, see
  step 1b) and a symlink is left where it was.
  One real file, reachable under its old name. The sync service carries it to
  every machine that syncs the folder, so an edit on one appears on the others.
  Nothing has to run for this to work.
- **Copies.** Some programs save their settings by writing a new file and
  renaming it over the old one. That would replace a symlink with a plain file and
  silently end the sync. Those files stay in the home folder and a *snapshot* is
  copied into `copies/<machine name>/` in the store every few hours. Each machine
  keeps its own snapshot, so no machine ever changes another one's file. A
  snapshot is a backup of the file, not a live link; a new machine is seeded from
  the most recent one.
  Whether such a file is linked anyway (it follows them, and a broken link is
  repaired at the next sync) or copied (it stays separate on each machine) is a
  trade-off only the person can make; see step 3.
- **Aliases.** A second name in the home folder for a file that is already
  tracked: a symlink to another home path, such as `~/.codex/AGENTS.md` pointing
  at `../.claude/CLAUDE.md` so two coding agents share one instruction file.
  Nothing is stored for an alias; the manifest only records that it should exist.
- **Backups.** A sync service keeps the latest version of a file, so a bad edit
  or a deletion reaches every machine too. Once a day the whole store is written to a tar
  file in `backups/`, and old tars are thinned out (the newest 7, plus one each
  within 14, 30, 60 and 90 days).

The work is done by one script, `scripts/homedir`. It runs on macOS (bash 3.2 and
the tools that ship with it) and on Linux (Debian/Ubuntu, or Alpine with bash
installed). It is copied into the store at `<store>/_homedir/homedir` so that it
travels with the files to the next machine. macOS-only parts: iCloud detection
and the Keep Downloaded pin, the login-shell startup files bash reads there, and
the Files and Folders permission described below. Run `scripts/homedir help` for the exact
usage; this file tells you what to do with it and why.

The person's login shell can be bash, zsh, fish or anything else. The script
itself always runs under `/bin/bash`; only the small startup hook is written in
the user's own shell's dialect, and `hook install` picks the right one.

## Ground rules

These exist because the skill moves a person's real configuration.

- **Nothing moves until the person has chosen.** The selection page (step 3) is
  how they choose. Do not link or copy anything they did not select, and do not
  quietly add "obvious" extras.
- **Use the script for every change.** It checks for sockets, credential stores,
  collisions and half-finished moves, and it never overwrites. Hand-rolled `mv`
  and `ln -s` skip those checks.
- **Dry-run first.** Every changing command takes `-n`. Run the whole plan with
  `-n`, read the output, then run it for real.
- **Link or copy is the person's call for files that programs rewrite.** Do not
  decide it for them and do not let a default decide it. Linked, the setting
  follows them to every machine, with a delay of up to one sync interval each
  time the program saves over the link. Copied, each machine keeps its own, and
  the store holds each machine's own backup snapshot.
- **Secrets are the person's call, made with open eyes.** The store is as
  private as the service that syncs it (iCloud Drive is end-to-end encrypted only
  when Advanced Data Protection is on), and every backup tar holds a copy of
  whatever was in the store that day. Private keys, password
  stores and login tokens are refused by the script; do not work around a refusal.
  For anything else marked secret, say plainly what it is before syncing it.
- **Never link a whole folder that holds sockets, caches, logs or login state**
  (`~/.ssh`, `~/.claude`, `~/.codex`, `~/.config/gcloud`, `~/.gnupg`, `~/.aws`).
  Link or copy the individual files inside that are worth keeping.
- **Leave what is already there alone.** If the store exists, this machine or another
  has been set up before: read `manifest.tsv` and go to "A second machine" or
  "Changing the setup later" instead of starting over.

## Setting up the first machine

### 1. Look at the machine

```sh
scripts/homedir scan --json > /tmp/homedir-scan.json   # read-only
```

Read the top of the result before anything else:

- `store.icloud` is `documents` (the Documents folder is in iCloud; the default
  store is `~/Documents/homedir`), `drive` (iCloud Drive is on but Documents is
  not synced; the default is a `homedir` folder in iCloud Drive itself) or
  `none` (no default: `init` refuses to guess). `store.service` names the sync
  service that keeps the store folder, from where it is ("" when none is
  recognised), and `store.in_icloud` says whether that is iCloud Drive.
- **Linux:** there is no iCloud and no default store (`store.icloud` is `none`),
  so step 1b is always a real choice, and `--store DIR` is required for `scan`
  and `init`. The bash hook goes in `~/.bashrc`, and the log is
  `~/.local/state/homedir/sync.log`.
  The store must be on the same filesystem as the home folder: `add link` moves
  files with a rename and refuses ("on a different disk") when the store is on
  another mount or disk. If that happens, tell the person; the choices are a store
  folder on the home disk, or `copy` for single files.
- `store.exists` true means a store is already there: stop and read "A second machine".
- `shell` is the login shell the hook will be written for.

Also check, because these are the two things that most often go wrong later:

- On macOS, the terminal app in use can read the folder the store is in (`ls`
  the parent of the store); Documents, iCloud Drive and the cloud folders under
  `~/Library/CloudStorage` are protected. If macOS has denied it, a shell whose
  startup file is a link will start with no config. Fix it under System Settings
  > Privacy & Security > Files and Folders before linking any shell startup file.
- The person is not about to lose access to the sync account (a work account
  that will be closed, for instance).

### 1b. Ask where the store should live

The store does not need iCloud. Any folder that a sync service keeps on every
machine works the same way: iCloud Drive, Dropbox, Google Drive, Box, OneDrive,
Syncthing. So this is the person's choice, and you ask it in the conversation
before the selection page is built (the page only shows the answer):

- Name the default from the scan and offer it first: with `documents`,
  "`~/Documents/homedir`, which iCloud already syncs"; with `drive`, the
  `homedir` folder in iCloud Drive. With `none` (always on Linux), say there is
  no default.
- Offer the alternatives you can see on this machine. Look for other synced folders
  (`ls ~/Library/CloudStorage 2>/dev/null`, `~/Dropbox`, `~/Sync`) and name the
  ones that exist (on Linux: `~/Dropbox`, `~/Sync`, `~/Nextcloud` and the like);
  they can also give any other path.
- A plain local folder is allowed too. Say plainly what it means: links and
  daily backups on this machine, nothing carried to another one.
- Wait for their answer. Do not pick for them, even when the default is obvious.

If they choose anything but the default, pass `--store DIR` to `scan` (run it
again so the page shows the right folder) and to `init`. After `init`, every
later command uses the store's own copy of the script, which knows where it is.

For a folder outside iCloud, check one thing with them, because the script
cannot: the service keeps the folder fully on disk (turn on its "available
offline" setting for the folder), since a shell must never wait for a download
to read its startup file. The other machines must use the same service, and
there you run `restore` by the store's path (see "A second machine").

### 2. Review the candidates yourself

The scan combines a catalog of well-known config (`scripts/catalog.tsv`) with
whatever else it finds. Its recommendations are a starting point. Before showing
them, apply judgement the script cannot:

- For items it could not classify (`group` "Other"), look at them: a folder full
  of caches or a database is not configuration. Fix the recommendation and the
  reason in the JSON, in plain words the person will understand.
- If you know a program rewrites its settings file by rename (many apps and CLIs
  that have a "save settings" action do), recommend `copy` and set
  `"decide": true`, so the page asks the person instead of preselecting.
- Where two files are, or should be, the same (instruction files for different
  coding agents are the common case: `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`,
  `~/.gemini/GEMINI.md`), the scan proposes an alias when their content is
  identical. When they differ, do not alias them silently: one would replace the
  other. Mention it to the person as something they could merge.
- Machine-specific files (a config that names this machine's paths or hardware)
  are poor candidates for `link`: on the second machine the same file would be
  wrong. The same goes for files whose format differs between macOS and Linux
  when one store serves both.
  Recommend `copy`, or `skip`, and say why.

If you changed the JSON, rebuild the page from it; otherwise let the script write
the page directly:

```sh
scripts/homedir scan --html /tmp/homedir-select.html
```

### 3. Let the person choose (the selection page)

Show `/tmp/homedir-select.html` to the person. If you have a tool that publishes
an HTML page as an artifact, publish it (it is private to them) and give them the
link; otherwise open it in their browser (`open /tmp/homedir-select.html`, or
`xdg-open` on Linux). The page works both ways.

On the page they set each item to Link, Copy, Alias or Don't sync (only the
choices that make sense for the item are offered), can leave a comment on any item
and an overall comment, can add paths the scan missed, and choose whether to
snapshot the Homebrew package list, install the startup hook, and leave a short
note for coding agents.

Every item must carry a choice before the page hands anything back. Items with
a clear answer arrive already set to it, Don't sync included. Items that a
program rewrites arrive undecided: the suggested option is outlined but not
chosen, the page shows what Link and Copy each mean for that file, and the
person has to click one. There are no "select all" shortcuts, on purpose. If the person asks you which to pick, give them the trade-off for that
file in one or two sentences (does it hold anything specific to this Mac? would
they want a change on one Mac to show up on the other?) rather than a blanket rule. The "Copy
selection" button gives them a short block of text: a lead line beginning
`homedir selection:` and a fenced `json` block holding one JSON object (if the
clipboard is refused, the same text is in the box under the button). Ask them to
paste it into the chat, and wait for it. In the object, `items` is the complete list
of what to sync, each as `{"path", "mode", "comment"}` (alias items also carry
`target`, paths they typed in carry `custom`). Anything not in `items` is not
synced; do not add it. `not_synced_comments` holds `{"path", "comment"}` for
left-out items the person wrote a note on, then come `options` (`brewfile`,
`hook`, `agents_doc`) and an overall `comment`.

Read the selection carefully. Comments are instructions or questions: answer the
questions, and where a comment changes the plan ("only the themes folder, not the
whole thing"), adjust and say what you did. Custom paths have not been through
the catalog, so check them the way you checked the candidates in step 2. If
something they chose is unwise (a secret set to Link, a folder you know is rewritten),
say so once, briefly, and then do what they decide.

### 4. Apply

Tell the person in a sentence or two what is about to happen ("moving 14 items
into ~/Documents/homedir and leaving links, snapshotting 5"), then:

```sh
scripts/homedir init                       # creates the store; prints its path
                                           # (add --store DIR if they chose another folder)
H="<store>/_homedir/homedir"               # from here on, use the store's copy
"$H" add -n link .zshrc                    # dry run of every item first
"$H" add link .zshrc                       # then for real, one item per call
"$H" add copy .gitconfig
"$H" add alias .codex/AGENTS.md ../.claude/CLAUDE.md   # after the links
```

Add items one at a time and read each result. A refusal is information, not an
obstacle: report it and offer the alternative the message suggests (usually
"copy instead of link" or "pick the files inside"). If the person turned the
Brewfile option off, run `"$H" config BREWFILE 0`. Items the scan could not
classify are recommended as Don't sync; `add` accepts them if the person chose
them, after the same safety checks.

Order matters in one case: link the shell startup files (`.zshrc`,
`.config/fish`, `.bashrc`) before installing the hook, so the hook lands in the
synced file and reaches the other machines with it.

### 5. Note for agents, hook, first sync, check

```sh
"$H" agents-doc install  # if they chose it
"$H" hook install        # unless they turned it off
"$H" sync                # first snapshots, first backup, writes guide.html
"$H" status
```

`init` wrote two files into the store, and they have different jobs:

- `README.homedir.md` is the full description: the row types, the rules, the
  commands. Nothing loads it automatically.
- `AGENTS.md` is a few lines only: this home folder's hidden config files are
  symlinks into a synced, backed-up folder, so change them with care (write
  through a symlink, never over it; a change reaches every machine), and read
  `~/README.homedir.md` before adding, moving or deleting them.

`agents-doc install` links both into the home folder (`~/README.homedir.md`,
`~/AGENTS.md`) and makes `~/CLAUDE.md` an alias of `~/AGENTS.md`. Coding agents
read `AGENTS.md` and `CLAUDE.md` on their own, in every session started anywhere
under the home folder, which is nearly every session. That is why the note is
there, and also why it must stay a few lines: whatever those files contain is
paid for in every session. Never put the full description there, and do not
let the note grow; detail belongs in the README, which an agent opens on demand.

If the person already has a `~/AGENTS.md` or `~/CLAUDE.md`, the command links
only the README and names the file that was in the way. With their agreement,
add the note to their existing file by hand (`agents-doc print` gives the text),
writing through the file if it is itself a link. The same goes for a user-level
instruction file they would rather use (`~/.claude/CLAUDE.md`): the note, not
the README.

The hook makes each new interactive shell call `homedir auto`, which returns
immediately and, at most every 6 hours, starts a sync in the background. It is a
shell hook rather than a scheduled background job because macOS refuses
background jobs access to the Documents, iCloud Drive and cloud storage folders
(on Linux the same hook is used, so both behave alike). If they
declined the hook, be clear that snapshots and backups will then only happen when
they run `sync` themselves.

Verify rather than assume: `status` should show every row healthy; open a new
shell of their kind and confirm it starts normally and prints nothing extra; and
for one linked file, check that `ls -l` shows the link.

### 6. The guide

`sync` has written `<store>/guide.html`, a page that explains this person's own
setup: what is linked, what is copied, the commands they will use, how to recover
a file, how to set up the next machine, and the rules that are easy to break. Show it
the same way as the selection page (publish it as an artifact if you can,
otherwise `open` it), and tell them it lives in the store, so it is on every
machine.

Finish with a short summary in the chat: what is now synced, what was left out
and why, and the one command for a new machine. Do not repeat the guide.

## A second machine

When the store already exists (the person signed in to iCloud, or to the sync
service they chose, on another machine, Mac or Linux; ask where the store is if
it is not in a default place):

1. Make sure the folder has finished downloading (`status` reports what is still
   in the cloud; Finder shows a cloud icon). Do not restore from a half-arrived folder.
2. Try it without touching the home folder, and read the output:
   `bash "<store>/_homedir/homedir" restore /tmp/homedir-trial`
   (The trial links point at the real store: delete `/tmp/homedir-trial`
   afterwards without editing anything through it.)
3. Run it for real: `bash "<store>/_homedir/homedir" restore`. In iCloud Drive it pins
   the folder so it stays downloaded, reapplies file permissions, creates the links (anything
   in the way is renamed `<name>.pre-homedir`, never deleted), copies each
   snapshot into place only where nothing exists yet (from this machine's own
   snapshot, else the most recent one), and installs the hook for
   this machine's shell.
4. Tell the person what was set aside as `.pre-homedir` so they can compare or
   delete, and what the store does not carry: the programs themselves (offer
   `brew bundle --file="<store>/copies/<machine name>/Brewfile"` if there is one), logins, and
   SSH keys.

This machine may have config of its own that the first one lacked. Offer to run the
scan and selection page again for the items that are not yet tracked.

## Changing the setup later

- **Is X synced? backed up?** `status` and `manifest.tsv` answer the first; for
  the second, list the newest tar (`tar -tzf`) and compare dates: a file edited
  after today's backup is in the synced folder but not yet in a tar.
- **Add or remove an item:** `add link|copy <path>`, `add alias <path> <link
  text>` / `remove <path>`.
- **A linked file stopped syncing:** `status` shows "not a symlink". Something
  saved over the link. The next `sync` repairs it (or run `relink <path>` now):
  if the file in the home folder is the newer one its content goes into the
  store and the store's previous version is kept under `_homedir/replaced/`; if
  the store's is newer, the home file is set aside as `.pre-homedir`. If this
  keeps happening and the person does not need the file on their other machines,
  offer to switch it to `copy` (`remove`, then `add copy`).
- **Settings:** `config` lists them; `config KEY VALUE` changes one
  (`SYNC_INTERVAL_HOURS`, `RELINK`, `BREWFILE`, the retention numbers).
- **Switch a file between link and copy:** `remove <path>`, then `add` it in the
  other mode. Say what changes for their other machines when you do.
- **Recover a file:** extract a backup somewhere else and copy the one file back.
  Never extract over the store: that would roll everything back, on every
  machine.

  ```sh
  mkdir /tmp/hd && tar -xzf "<store>/backups/<name>.tar.gz" -C /tmp/hd
  ```
- **Stop using it:** see "Undoing everything".

## Undoing everything

`"$H" uninstall` undoes the setup on this machine (dry-run it with `-n` first).
Every linked item is copied out of the store back into the home folder, checked
to be identical, and swapped in for its link, so the home path is never missing.
Anything it cannot restore stays linked and is reported, and the command exits
non-zero. Paths that are not links into this store are left alone and named.
Copies need nothing. Aliases stay while they still lead somewhere. The hook and
the agents note links go; a note the person pasted into their own file is
reported, not edited. The store itself is left whole, as a complete copy, because
other machines may still use it: say so, and that it can be deleted or renamed
once nothing does. Run it on each machine that should stop. A later `restore`
links everything again.

## Migrating from an earlier setup

When the person already syncs dotfiles another way (an older store of this
skill, or one built by hand with a `manifest.tsv` of the same three columns):

1. Keep a copy of the old store and of its `manifest.tsv` somewhere outside it
   (for example `cp -Rp <old store> ~/old-homedir.bak`).
2. Undo the old setup: `"<old store>/_homedir/homedir" uninstall`, or, for a
   hand-built store, `scripts/homedir --store "<old store>" uninstall` from this
   skill. Dry-run it first; every linked file must come back.
3. Move the old store aside (rename it), so nothing links into it any more and
   it cannot be mistaken for the new one.
4. Run the normal first-machine steps, with
   `scripts/homedir scan --previous <saved manifest.tsv> --html ...`: the
   selection page arrives with the old choices filled in, marked "Before", and
   asks the person to review them. Items whose old choice is no longer allowed
   arrive undecided with the reason.
   The old manifest lists only what was synced, so something the person once
   left out is not remembered: such an item arrives with the scan's own default
   (it may be preselected as Link), and the person should look at those too.
   The old setup's `README.homedir.md`, `AGENTS.md` and `CLAUDE.md` rows are not
   offered; `agents-doc install` makes the new ones. The old store's `backups/`
   and per-machine snapshots are not carried over: they stay in the renamed old
   store (or the `.bak` copy) until the person deletes it.
5. Remove the old setup's own startup hook and scripts by hand (the lines in
   `.zshrc` or similar that ran the old engine), after showing the person what
   you will delete.
   A fish hook with the same file name as the new one
   (`~/.config/fish/conf.d/homedir-sync.fish`) is simply overwritten by
   `hook install`; check that no other old hook line or script call is left.

## When something does not fit

Read `references/how-it-works.md` for the reasoning behind each mechanism, the
macOS and sync-service behaviours it depends on (privacy permissions, Keep
Downloaded, how permissions and conflicts are handled) and a troubleshooting table. Read it before
improvising, and prefer telling the person about a limit over engineering around it.

## Files in this skill

- `scripts/homedir` - the engine. `scripts/catalog.tsv` - what scan knows.
  `scripts/test.sh` - its test suite (runs in a sandbox home; never against a real one).
- `assets/select.template.html`, `assets/guide.template.html` - the two pages; the
  engine fills them. `assets/preview.sh` and the sample JSON files show them with
  sample data.
- `references/how-it-works.md` - background and troubleshooting.
- `demo/how-it-works.mp4` - a 45-second silent explainer you can show the person
  before they choose, if they ask how this works.
