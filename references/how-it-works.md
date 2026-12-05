# How homedir works, and why it is built this way

Read this when a situation does not fit the steps in SKILL.md, or when the person
asks why something is done the way it is.

Contents: the store · links · copies · link or copy? · aliases · backups · the startup hook · macOS
behaviours it depends on · Linux · several machines · secrets · undoing ·
migrating · troubleshooting

## The store

```
<store>/                 ~/Documents/homedir, iCloud Drive/homedir, or any synced folder
  README.homedir.md      the full description, in text
  AGENTS.md              a few-line note for coding agents, pointing to it
  guide.html             the illustrated guide for the person
  manifest.tsv           the single list of what is tracked
  homedir.conf           settings
  _homedir/              the script, catalog, page templates, perms.tsv, machines.tsv
  copies/<machine name>/ each machine's own snapshots (and its Brewfile)
  backups/               dated tars
  zshrc  config/fish ... the linked items themselves
```

`manifest.tsv` has one row per tracked item, tab-separated: mode (`link`, `copy`
or `alias`), path under the home folder, and a third field: the path under the
store for `link` and `copy`, the link text for `alias`. Everything the script
does is driven by it, and on a new machine it is all that `restore` needs.

Paths in the store drop the leading dot of each component (`~/.config/fish` is
`config/fish`), so the files are visible in Finder and in the service's web view.

The script finds the store from its own location, never from a fixed path. That
is why the same store works for a person whose user name differs between machines.

## Links

The real file lives in the store; the home folder has an absolute symlink to it.
Programs open the old path and get the file in the store. The sync service syncs
the store, so the other machines' links lead to the same content. There is no sync step to run
and nothing to go stale.

Two limits:

- **A link can be replaced.** A program that saves by "write a new file, rename
  it over the old one" replaces the symlink with a plain file. From then on the
  home folder has its own copy and the store's file no longer changes. `status`
  shows "not a symlink", and the next `sync` repairs it (see "Link or copy?").
  The same rule applies to people and agents: write through a symlink (open the
  file and save), never over it (create a new file and move it into place).
- **A link is the same everywhere.** A file that must differ between machines
  cannot be a link, unless the file itself branches on the host name.

Folders can be linked whole, and usually should be when they hold only
hand-edited config (`~/.config/fish`). Do not link a folder that also holds
sockets, caches, logs or login state: sockets cannot be synced, caches churn
and waste upload, and login state from one machine can break another.

## Copies

For files a program rewrites, the original stays in the home folder and `sync`
copies it to `copies/<machine name>/<path>` whenever its content has changed
(compared byte for byte, so an unchanged file causes no upload). The manifest row
says `copies/<path>` for every machine; each reads and writes only its own folder.
`<machine name>` (the Mac's Computer Name, or the host name on Linux) is the name in `_homedir/machines.tsv` with every character other
than letters, digits, dot, dash and underscore replaced by `_`.

What a copy is and is not:

- It is a backup of the file as of the last sync, at most a few hours old if a
  terminal has been opened.
- It is not live. Editing the snapshot changes nothing; edit the original.
- It does not flow back. `restore` copies a snapshot into the home folder only
  when nothing exists there yet.
- Each Mac keeps its own snapshot, so one Mac never changes another Mac's
  snapshot or file. A new Mac is seeded from this Mac's own snapshot if there is
  one, else from the most recently changed snapshot of the other Macs.
- `remove` drops the row for every Mac, so it deletes that file's snapshot in
  every Mac's folder.
- Stores made before this change have one flat snapshot at `copies/<path>`. The
  first sync that has this Mac's own snapshot deletes that flat file (it stays in
  the daily backups); a restore can still use it as a source.

The Homebrew package list (`copies/<Mac name>/Brewfile`, from `brew bundle dump`)
is handled the same way when `BREWFILE=1`.

## Link or copy?

For a hand-edited file there is nothing to weigh: link it. For a file its program
rewrites, both modes work and they mean different things, so the person chooses:

| | Link | Copy |
|---|---|---|
| Other Macs | get the same file | keep their own; never updated from this one |
| When the program saves | the link is replaced by a plain file; the next sync puts the new content into the store and restores the link | nothing breaks |
| Delay before other Macs see a change | up to one sync interval (6 hours), and only once a terminal is opened | never |
| Two Macs change it in the same period | the newer file wins; the store's replaced version is kept in `_homedir/replaced/`, and a home file that lost is set aside as `.pre-homedir` | each keeps its own, and so does its snapshot |
| Good for | settings that should be the same everywhere | settings that are per-Mac, or files that change constantly |

The repair is the `relink` step of `sync` (`RELINK=1` in `homedir.conf`; set it to
0 to be warned only). It handles files, not folders: a linked folder that was
replaced is reported and left for a person to sort out. It never deletes: the
losing version is always kept, in `_homedir/replaced/` (newest 5 per file) or as
`.pre-homedir`.

## Aliases

An alias row makes `~/<path>` a symlink whose text is the row's third field,
exactly as written. A relative text resolves against the folder holding the link
(`~/.codex/AGENTS.md` with text `../.claude/CLAUDE.md`). It records "these two
names are one file" so that `restore` recreates it on the next Mac. The target
should be a tracked item, or the alias leads nowhere there; `restore` warns but
does not fail. Never keep a `copy` row for a path that is an alias: the sync would
snapshot a duplicate, and a restore would put it back as a separate file that
drifts.

The store's note for coding agents uses this: `~/AGENTS.md` is a link to the
store's `AGENTS.md`, and `~/CLAUDE.md` is an alias of it, because those are the
files coding agents read unprompted. That file holds only a few lines saying
the config here is synced and pointing to `~/README.homedir.md`. Agents load
`AGENTS.md` / `CLAUDE.md` in every session under the home folder, so anything
longer would be carried into all of them; the full description stays in the
README, read on demand.

## Backups

`backup` (run at the end of every `sync`) writes
`backups/YYYY-MM-DD_HHMMSS.tar.gz`, containing the whole store except `backups/`
itself, if no tar exists yet for the calendar day. The tar is verified by listing
it before it is kept, and has mode 600.

Retention, applied after a successful backup: keep the newest 7; then, for each of
14, 30, 60 and 90 days, keep the oldest tar that is no older than that. Everything
else is deleted. The result is dense recent history and a few older anchor
points: at most 11 tars, none older than 90 days. If creating the day's tar
failed, nothing is pruned.

Things to tell the person:

- A day with no terminal opened has no backup.
- The tars are in the synced folder too. They protect against mistakes, not
  against losing the sync account. Anyone who needs that should also copy the store elsewhere.
- A tar holds whatever secrets were in the store that day. A key removed or
  rotated today stays in older tars until they age out.
- To recover, extract into a scratch folder and copy back the one file. Extracting
  over the store would roll back everything, and the service would sync that everywhere.

## The startup hook

`hook install` adds a few lines to the person's shell startup (a file in
`~/.config/fish/conf.d` for fish; a marked block in `~/.zshrc` for zsh or in the
file interactive bash reads for bash). Each new interactive shell runs
`homedir auto`, which:

1. returns at once if the stamp file `~/.local/state/homedir/sync.stamp` is
   younger than `SYNC_INTERVAL_HOURS` (6);
2. otherwise touches the stamp and starts `sync` in the background at low
   priority, appending to `~/Library/Logs/homedir-sync.log` (macOS) or
   `${XDG_STATE_HOME:-~/.local/state}/homedir/sync.log` (Linux, where the stamp
   lives in that folder too).

It prints nothing and does not delay the prompt. Delete the stamp to force a sync
at the next shell start, or run `sync` by hand.

Why a shell hook and not a scheduled job: macOS privacy protection (TCC) denies
launchd jobs access to `~/Documents` and iCloud Drive with "Operation not
permitted", and there is no supported way to grant it to a script. A process
started from a terminal inherits the terminal's permission. Linux has no such
rule, but the same hook is used there so that both behave alike.

The hook block is marked `# >>> synced-home >>>`. Blocks marked with the skill's
old name (`homedir-icloud-sync`) are still recognised: `hook install` replaces
one, `hook remove` and `uninstall` remove it.

The stamp and the log are per Mac and are not in the store.

## macOS behaviours this depends on

The first three apply only to a store in iCloud Drive (or ~/Documents synced by
it); the Files and Folders permission applies to any protected folder.

- **iCloud Drive and "Desktop & Documents Folders".** With that option on,
  `~/Documents` is itself in iCloud and `~/Documents/homedir` is the natural
  place. With it off, the store goes in
  `~/Library/Mobile Documents/com~apple~CloudDocs/homedir`, which Finder shows as
  iCloud Drive > homedir. The path contains a space; the script handles it, and
  the hook refers to it through `$HOME`.
- **Keep Downloaded.** With "Optimise Mac Storage" on, iCloud can evict files
  that have not been used and download them again on demand. A shell reading its
  startup file must never wait on that, so `init` and `restore` pin a store in
  iCloud Drive
  (`xattr -w 'com.apple.fileprovider.pinned#PX' 1 <store>`). Check with
  `fileproviderctl evaluate <path>` and look for `isKeepDownloaded = 1`.
- **Files and Folders permission.** Every app that reads a linked file needs
  access to the folder the store is in (Documents, iCloud Drive, or the cloud
  folders under `~/Library/CloudStorage`): each terminal app, editors,
  and tools started by them. Without it the read fails as if the file did not
  exist, and a shell starts with no configuration.
- **Permissions.** iCloud (like several other services) does not reliably keep
  Unix modes. `sync` records
  every non-default mode in `_homedir/perms.tsv`, and `restore` reapplies them
  (an `ssh/config` that is not 600 is rejected by ssh; scripts lose their
  executable bit).
- **Conflicts.** If the same file is edited on two machines before either has
  synced, iCloud (and most services) keeps one and may save the other beside it with a number or the
  host name in its name. Look for such files in the store when an edit seems to
  have vanished.
- **What iCloud does not sync:** sockets, and files it considers temporary
  (other services also skip sockets). This
  is one more reason not to link whole state folders.

## Several machines

The first machine runs `init` and `add`; every other one runs `restore`. After
that all of them are equal: any can `add` or `remove`, and the manifest change
reaches the others through the sync service. Macs and Linux machines can share a
store; only files that mean the same on both should then be links. A link added on Mac A appears on Mac B at B's next `sync`, which creates a
missing link when nothing is in the way (`status` on B shows the row as
"missing" until then). If B has its own file at that path, `sync` leaves it
alone and says so; `restore` on B sets it aside as `.pre-homedir` and links.
Snapshots are never copied back into the home folder by `sync`.

`_homedir/machines.tsv` records which Macs have used the store and when each last
synced; the guide shows it.

## Linux

The engine is the same script. It picks the BSD or GNU/busybox form of `stat`,
`date`, `tar`, `du` and `mktemp` at run time, reads the host name from
`hostname` or `/etc/hostname` and the login shell from `getent passwd` or
`/etc/passwd`, and skips the iCloud parts (detection, Keep Downloaded). There is
no default store, so `scan` and `init` need `--store DIR`. Interactive bash on
Linux is not a login shell, so the bash hook goes in `~/.bashrc`. `brew` is used
for the Brewfile only when installed. Other services' "available offline"
settings cannot be checked by the script; ask the person.

## Secrets

- Never in the store: SSH private keys, GPG keyrings, password-manager data,
  cloud credential files, login tokens, browser profiles. The script refuses the
  known ones; treat unknown files with the same suspicion.
- Allowed, with the person's informed agreement: files that are mostly config but
  hold a token (a registry token in `.npmrc`, API keys in a tool's config). The
  selection page marks them. Offer the alternative of keeping the token in the
  Keychain or an environment file that stays local.
- iCloud Drive content is encrypted in transit and at rest, but end to end only
  with Advanced Data Protection turned on. Other services differ; the store is as
  private as the account of the service that syncs it. Say this once when a
  secret is selected; do not lecture.

## Undoing

`uninstall` works per machine and never changes the store. For each link row
whose home path is a symlink into the store it copies the item out (`cp -RPp`),
puts back modes recorded in `perms.tsv` (the service may have dropped them in
the store), compares the copy with the store's item (files byte for byte,
folders name by name, symlinks by text), and only then replaces the link: a
file by one rename, a folder by deleting the link and renaming the copy in its
place. A failure at any step leaves the link and is reported; the command then
exits non-zero. Links of the store's own files (`README.homedir.md`, the
`AGENTS.md` note) and the `CLAUDE.md` alias of the note are removed, not
restored. The hook is removed only where it runs this store's engine and from
files that are no longer links into the store. It needs only `manifest.tsv`, so
it also undoes a hand-built store (`scripts/homedir --store DIR uninstall`).

## Migrating

`scan --previous FILE` reads an earlier `manifest.tsv`. A candidate whose path
is in it gets `"previous"` (the old mode; `alias_to` for an alias). If that mode
is no longer allowed it also gets `"previous_why"`, and the page leaves it
undecided. Old rows that are not candidates are added in the group "From your
previous setup" when the path exists (alias rows always), offered only the modes
`add` would accept. Rows for `README.homedir.md`, the `AGENTS.md` note and its
`CLAUDE.md` alias are skipped. The top-level `"previous"` object gives the file,
the number of rows, how many matched a candidate and the paths that no longer
exist. Run it after `uninstall` of the old setup: a path that is still a symlink
into the old store can only be skipped.


## Troubleshooting

| What the person sees | Likely cause | What to do |
|---|---|---|
| An edit on one Mac never reaches another | The home path is no longer a symlink (a program saved over it), and no sync has repaired it yet | `status`; `relink <path>` or `sync`; if the person does not need it on other Macs, switch the item to `copy` |
| A setting changed "by itself" | Another Mac's newer version won a relink | The losing version is in `_homedir/replaced/` or beside the file as `.pre-homedir`; if the file should differ per Mac, switch it to `copy` |
| Two agent instruction files drift apart | They are separate files, or one is a `copy` row | Merge them, then `add alias` for the second name |
| A new terminal starts with no config or an error about a missing file | The terminal app lacks permission for the store's folder (macOS), or the store has not downloaded | Grant access under Privacy & Security > Files and Folders; check Keep Downloaded (or the service's offline setting) |
| Nothing has synced or backed up lately | No interactive shell was opened, the hook is missing, or the stamp is fresh | `hook status`; read the log; delete the stamp or run `sync` |
| "Operation not permitted" in the log | `sync` was started by something without folder access (a scheduler, another app) | Run it from a terminal that has access; do not schedule it with launchd |
| Shell startup is slow | The store was evicted and is downloading | Pin it (Keep Downloaded) and wait for the download once |
| ssh complains about permissions on its config | The sync service dropped the mode | `restore` again, or `chmod 600` the file in the store |
| A file named like `zshrc 2` appears in the store | A conflict copy made by the sync service | Compare, merge by hand, delete the extra |
| `add link` refuses | The item holds sockets, is a state folder, is a secret, or collides with a name in the store | Follow the message: pick files inside, use `copy`, or pass an explicit store path |
| The second machine has links pointing nowhere | The folder is still downloading, or the user's path differs and `restore` was not run there | Wait for the download, then `restore` on that machine |
| `uninstall` reports FAILED for an item | The store's copy is missing or could not be copied (disk full, permissions) | The link was left; fix the cause and run `uninstall` again |
