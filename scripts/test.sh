#!/bin/bash
#
# Sandbox test suite for the homedir engine (scripts/homedir).
#
#   bash test.sh [SANDBOX-DIR]
#
# Everything happens under SANDBOX-DIR (default: a new folder under $TMPDIR):
# HOME is set to a fake home inside it and the store lives inside it too. The
# real home folder, its startup files and any real store are never touched.
# Prints PASS/FAIL per check and exits non-zero when any check fails.
# Runs the engine with /bin/bash (3.2 on macOS) and, when another bash is on
# the PATH, a smoke pass with that one too.

umask 022                          # the same file modes on every system
HERE=$(cd "$(dirname "$0")" && pwd)
ENGINE_SRC="$HERE/homedir"
CATALOG_SRC="$HERE/catalog.tsv"
REAL_ASSETS="$HERE/../assets"
REAL_HOME=$HOME

SB=${1:-${HOMEDIR_TEST_DIR:-}}
if [ -z "$SB" ]; then
  SB=$(mktemp -d "${TMPDIR:-/tmp}/homedir-test.XXXXXX") || exit 1
else
  mkdir -p "$SB" || exit 1
  SB=$(cd "$SB" && pwd)
  if [ -n "$(ls -A "$SB")" ]; then
    [ -f "$SB/.homedir-test-sandbox" ] || { echo "refusing to use $SB: not empty and not a previous test sandbox" >&2; exit 1; }
    chmod -R u+rwx "$SB" 2>/dev/null
    rm -rf "${SB:?}"/* "$SB"/.[!.]*
  fi
fi
case $REAL_HOME/ in "$SB"/*) echo "refusing: the sandbox contains the real home folder" >&2; exit 1 ;; esac
case $SB in "$REAL_HOME"|/) echo "refusing: bad sandbox $SB" >&2; exit 1 ;; esac
touch "$SB/.homedir-test-sandbox"
echo "Sandbox: $SB"

# ------------------------------------------------------------ environment ---
H="$SB/home"                       # alex's fake home
mkdir -p "$H"
export HOME="$H"
unset ZDOTDIR XDG_CONFIG_HOME BASH_ENV ENV HOMEDIR_NOW
export HOMEDIR_ICLOUD=drive HOMEDIR_SHELL=zsh HOMEDIR_HOST="Alex's MacBook Pro" HOMEDIR_USER=alex HOMEDIR_BREW=none
export BASH_SILENCE_DEPRECATION_WARNING=1
MA=Alex_s_MacBook_Pro               # folder name of "Alex's MacBook Pro" under copies/
STORE="$H/Library/Mobile Documents/com~apple~CloudDocs/homedir"   # path with spaces
if [ "$(uname -s)" = Darwin ]; then LOG="$H/Library/Logs/homedir-sync.log"; LOGREL=Library/Logs/homedir-sync.log
else LOG="$H/.local/state/homedir/sync.log"; LOGREL=.local/state/homedir/sync.log; fi
STAMPF="$H/.local/state/homedir/sync.stamp"

# Skill copy inside the sandbox, with tiny stand-in templates.
SK="$SB/skill"
mkdir -p "$SK/scripts" "$SK/assets"
cp "$ENGINE_SRC" "$CATALOG_SRC" "$SK/scripts/"
ENG="$SK/scripts/homedir"
for t in select guide; do
  cat > "$SK/assets/$t.template.html" <<EOF
<!doctype html>
<title>$t & stand-in < test ></title>
<script type="application/json" id="homedir-data">
__HOMEDIR_DATA__
</script>
<p>__HOMEDIR_DATA__ inside text is left alone</p>
EOF
done

PASS=0 FAIL=0 SKIP=0
ok() { PASS=$((PASS + 1)); echo "PASS  $*"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL  $*"; }
check() { local d=$1; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }
# run CMD...: OUT = stdout+stderr, RC = exit status
run() { OUT=$("$@" 2>&1); RC=$?; }
E() { /bin/bash "$ENG" "$@"; }
ST() { /bin/bash "$STORE/_homedir/homedir" "$@"; }
has() { case $OUT in *"$1"*) return 0 ;; esac; return 1; }
refused() { [ $RC -ne 0 ] && has "$1"; }
# Platform helpers: the suite runs on macOS (BSD tools, /bin/bash 3.2) and on
# Linux (GNU or busybox; needs node for the JSON checks).
case $(uname -s) in Darwin) OS=macos ;; *) OS=linux ;; esac
skip() { SKIP=$((SKIP + 1)); echo "SKIP  $* (not on $OS)"; }
hsh() { cksum | awk '{print $1 $2}'; }
if [ $OS = macos ]; then
  fp() { find "$1" -exec stat -f '%N %Sp %z %m %Y' {} + 2>/dev/null | sort | hsh; }
  mtime() { stat -f %m "$1"; }
  mode() { stat -f %Lp "$1"; }
  inode_mtime() { stat -f '%i %m' "$1"; }
  epoch_of() { date -j -f '%Y-%m-%d %H:%M:%S' "$1" +%s; }
  efmt() { date -r "$1" "+$2"; }
  json_ok() { plutil -convert xml1 -o /dev/null "$1" >/dev/null 2>&1; }
  # jq FILE EXPR [ARGS...]: evaluate a JavaScript expression over d = JSON.parse(file); a = ARGS
  jq() {
    osascript -l JavaScript - "$@" 2>&1 <<'JS'
function run(argv){ var s=$.NSString.stringWithContentsOfFileEncodingError(argv[0],$.NSUTF8StringEncoding,null).js; var d=JSON.parse(s); return String(new Function('d','a','return ('+argv[1]+');')(d, argv.slice(2))); }
JS
  }
else
  fp() { find "$1" -exec stat -c '%n %A %s %Y %N' {} + 2>/dev/null | sort | hsh; }
  mtime() { stat -c %Y "$1"; }
  mode() { stat -c %a "$1"; }
  inode_mtime() { stat -c '%i %Y' "$1"; }
  epoch_of() { date -d "$1" +%s; }
  efmt() { date -d "@$1" "+$2"; }
  json_ok() { node -e 'JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"))' "$1" >/dev/null 2>&1; }
  jq() {
    node -e 'var d = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")); console.log(String(new Function("d", "a", "return (" + process.argv[2] + ");")(d, process.argv.slice(3))));' "$@" 2>&1
  }
fi
sum() { hsh < "$1" 2>/dev/null; }
jtrue() { [ "$(jq "$@")" = true ]; }
sync_count() { local n; n=$(grep -c "sync finished" "$LOG" 2>/dev/null); echo "${n:-0}"; }
wait_sync() { local n=$1 t=0; while [ "$(sync_count)" -lt "$n" ] && [ $t -lt 100 ]; do sleep 0.2; t=$((t + 1)); done; [ "$(sync_count)" -ge "$n" ]; }
ts_lines_ok() { # every line of $1 starts with a timestamp
  [ -s "$1" ] && ! grep -vqE '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} ' "$1"
}

echo "== static checks"
check "engine parses (bash -n, /bin/bash $(/bin/bash -c 'echo $BASH_VERSION'))" /bin/bash -n "$ENG"
check "test suite parses (bash -n)" /bin/bash -n "$HERE/test.sh"
check "catalog: every row has 7 tab-separated columns" test -z "$(awk -F '\t' '!/^#/ && NF && NF != 7' "$CATALOG_SRC")"
check "catalog: treatments are link|copy|never|never-whole|skip" test -z "$(awk -F '\t' '!/^#/ && NF && $2 !~ /^(link|copy|never|never-whole|skip)$/' "$CATALOG_SRC")"
check "catalog: secret column is 0 or 1" test -z "$(awk -F '\t' '!/^#/ && NF && $6 !~ /^[01]$/' "$CATALOG_SRC")"
check "catalog: groups are the agreed ones" test -z "$(awk -F '\t' '!/^#/ && NF && $3 !~ /^(Shell|Git|Editors|Terminal|AI agents|Cloud & DevOps|Languages & packages|SSH & security|Scripts|Other)$/' "$CATALOG_SRC")"
run E help; check "help prints usage" has "add link PATH"
run E bogus; check "unknown command exits non-zero" refused "unknown command"

# ------------------------------------------------------------ fake home -----
echo "== building the fake home"
cd "$H" || exit 1
printf '# zsh\nalias ll="ls -l"\n' > .zshrc
# The file an interactive bash reads in a terminal: login shells on macOS, not on Linux.
if [ $OS = macos ]; then BRC=.bash_profile BASH_I='-l -i'; else BRC=.bashrc BASH_I=-i; fi
printf '# bash\nexport A=1\n' > "$BRC"
printf '[user]\n\tname = alex\n' > .gitconfig
mkdir -p .config/git/backups && printf '*.swp\n' > .config/git/ignore && echo nested > .config/git/backups/keep.txt
touch .config/git/.DS_Store
mkdir -p .config/fish && printf 'set -g fish_greeting\n' > .config/fish/config.fish
mkdir -p .ssh && printf 'Host *\n  AddKeysToAgent yes\n' > .ssh/config && chmod 600 .ssh/config
printf -- '-----BEGIN OPENSSH PRIVATE KEY-----\nfake\n-----END OPENSSH PRIVATE KEY-----\n' > .ssh/id_ed25519 && chmod 600 .ssh/id_ed25519
echo 'ssh-ed25519 AAAA alex@example' > .ssh/id_ed25519.pub
mkdir -p .claude .codex
printf 'Be brief.\n' > .claude/CLAUDE.md
cp .claude/CLAUDE.md .codex/AGENTS.md
echo '{"theme":"dark"}' > .claude/settings.json
mkdir -p .kube && printf 'apiVersion: v1\nusers: []\n' > .kube/config && chmod 600 .kube/config
mkdir -p .aws && printf '[default]\nregion = eu-west-1\n' > .aws/config && printf '[default]\nkey = x\n' > .aws/credentials
printf '//registry.example/:_authToken=abc\n' > .npmrc
mkdir -p "Library/Application Support/Code/User"
echo '{"editor.fontSize": 13}' > "Library/Application Support/Code/User/settings.json"
mkdir -p scripts && printf '#!/bin/sh\necho hi\n' > scripts/hello.sh && chmod 755 scripts/hello.sh
printf '#!/bin/sh\necho secret\n' > scripts/private.sh && chmod 700 scripts/private.sh
mkdir -p ".config/my tool" && echo 'size = 3' > ".config/my tool/settings.conf"
AWK_NAME='we"ird\name <&> é'
mkdir -p ".config/$AWK_NAME" && echo x > ".config/$AWK_NAME/x.conf"
echo 'ls' > .zsh_history
mkdir -p .cache/thing && echo c > .cache/thing/c
mkdir -p .config/karabiner/automatic_backups && echo '{}' > .config/karabiner/karabiner.json && echo b > .config/karabiner/automatic_backups/b.json
mkdir -p .config/sockdir && echo a > .config/sockdir/a.conf
mkdir -p .config/fifodir && mkfifo .config/fifodir/pipe
ln -s /usr/share/dict .elsewhere
echo 'not a dotfile' > zshrc
mkdir -p copies && echo c > copies/x
mkdir -p Documents
# A unix socket (relative path: socket paths are limited to 104 bytes).
(cd "$H/.config/sockdir" && { perl -MIO::Socket::UNIX -e 'IO::Socket::UNIX->new(Type => SOCK_STREAM(), Local => "agent.sock", Listen => 1) or exit 1' 2>/dev/null ||
  python3 -c 'import socket; socket.socket(socket.AF_UNIX).bind("agent.sock")' 2>/dev/null; })
check "fake home has a socket" test -S "$H/.config/sockdir/agent.sock"

# ------------------------------------------------------------- iCloud -------
echo "== iCloud detection"
run env -u HOMEDIR_ICLOUD /bin/bash "$ENG" scan --json
echo "$OUT" > "$SB/ic.json"
check "icloud: no iCloud Drive folder -> none" test "$(jq "$SB/ic.json" 'd.store.icloud')" = none
mkdir -p "$H/Library/Mobile Documents/com~apple~CloudDocs"
run env -u HOMEDIR_ICLOUD /bin/bash "$ENG" scan --json; echo "$OUT" > "$SB/ic.json"
if [ $OS = macos ]; then
  check "icloud: iCloud Drive folder, local Documents -> drive" test "$(jq "$SB/ic.json" 'd.store.icloud')" = drive
  check "icloud: drive -> default store in iCloud Drive" test "$(jq "$SB/ic.json" 'd.store.path + "|" + d.store.in_icloud + "|" + d.store.service')" = "~/Library/Mobile Documents/com~apple~CloudDocs/homedir|true|iCloud Drive"
  ln -s "$H/Documents" "$H/Library/Mobile Documents/com~apple~CloudDocs/Documents"
  run env -u HOMEDIR_ICLOUD /bin/bash "$ENG" scan --json; echo "$OUT" > "$SB/ic.json"
  check "icloud: iCloud Drive Documents is ~/Documents -> documents" test "$(jq "$SB/ic.json" 'd.store.path + d.store.icloud + d.store.in_icloud')" = "~/Documents/homedirdocumentstrue"
  rm "$H/Library/Mobile Documents/com~apple~CloudDocs/Documents"
  check "scan: os is macos" test "$(jq "$SB/ic.json" 'd.os')" = macos
else
  check "icloud: Linux has no iCloud state, even with the folders present" test "$(jq "$SB/ic.json" 'd.store.icloud + "|" + d.store.in_icloud + "|" + d.os')" = "none|false|linux"
  skip "icloud: drive/documents detection (macOS only)"
fi
# The store's sync service, from where it is.
mkdir -p "$H/Dropbox" "$H/Library/CloudStorage/GoogleDrive-a@b.c/My Drive" "$H/plain"
for pair in "Dropbox/homedir|Dropbox|false" "Library/CloudStorage/GoogleDrive-a@b.c/My Drive/homedir|Google Drive|false" "plain/homedir||false" "Library/Mobile Documents/com~apple~CloudDocs/x|iCloud Drive|true"; do
  p=${pair%%|*}; rest=${pair#*|}
  run /bin/bash "$ENG" --store "$H/$p" scan --json; echo "$OUT" > "$SB/svc.json"
  check "scan: store in ~/$p -> service '${rest%|*}', in_icloud ${rest#*|}" test "$(jq "$SB/svc.json" 'd.store.service + "|" + d.store.in_icloud')" = "$rest"
done
check "scan: a secret's warning names no iCloud fact outside iCloud" jtrue "$SB/svc.json" 'true' && test -z "$(HOMEDIR_ICLOUD=documents /bin/bash "$ENG" --store "$H/Dropbox/homedir" scan --json | grep -o 'Advanced Data Protection')"
rmdir "$H/Dropbox" "$H/plain"; rm -rf "$H/Library/CloudStorage"
run env HOMEDIR_ICLOUD=none /bin/bash "$ENG" init
if [ $OS = macos ]; then check "init refuses without iCloud and without --store" refused "iCloud Drive is not on"
else check "init refuses without --store on Linux (no default store)" refused "no default store on Linux"; fi

# --------------------------------------------------------------- scan -------
echo "== scan"
export HOMEDIR_HOST="Alex's \"Mac\" <b>&amp; \\ é	tab"
run E scan --json; echo "$OUT" > "$SB/scan.json"
check "scan --json exit 0" test $RC = 0
check "scan JSON is valid (plutil)" json_ok "$SB/scan.json"
if command -v python3 >/dev/null 2>&1; then
  check "scan JSON is valid (python3, optional)" python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$SB/scan.json"
fi
check "JSON escaping: quotes, backslash, <, &, unicode, tab round-trip" jtrue "$SB/scan.json" 'd.host === a[0]' "$HOMEDIR_HOST"
check "JSON escaping: no raw < > & in output" test -z "$(tr -d '\n' < "$SB/scan.json" | grep '[<>&]')"
check "JSON escaping: awkward folder name round-trips" jtrue "$SB/scan.json" 'd.candidates.some(function(c){return c.path === a[0]})' ".config/$AWK_NAME"
check "scan: path with spaces listed" jtrue "$SB/scan.json" 'd.candidates.some(function(c){return c.path === "Library/Application Support/Code/User/settings.json" && c.decide === true})'
check "scan: .zshrc recommended link, decide false" jtrue "$SB/scan.json" 'd.candidates.some(function(c){return c.path === ".zshrc" && c.recommend === "link" && !c.decide && c.modes.join() === "link,copy,skip"})'
check "scan: .gitconfig decide true (rewritten file)" jtrue "$SB/scan.json" 'd.candidates.some(function(c){return c.path === ".gitconfig" && c.recommend === "copy" && c.decide === true})'
check "scan: private key shown as skip only" jtrue "$SB/scan.json" 'd.candidates.some(function(c){return c.path === ".ssh/id_ed25519" && c.recommend === "skip" && c.modes.join() === "skip" && c.secret})'
check "scan: state folder ~/.ssh shown as skip only" jtrue "$SB/scan.json" 'd.candidates.some(function(c){return c.path === ".ssh" && c.modes.join() === "skip"})'
check "scan: caches are not listed" jtrue "$SB/scan.json" '!d.candidates.some(function(c){return c.path === ".cache"})'
check "scan: identical files proposed as alias" jtrue "$SB/scan.json" 'd.candidates.some(function(c){return c.path === ".codex/AGENTS.md" && c.recommend === "alias" && c.alias_to === "../.claude/CLAUDE.md" && c.modes[0] === "alias"})'
check "scan: folder with a socket -> skip" jtrue "$SB/scan.json" 'd.candidates.some(function(c){return c.path === ".config/sockdir" && c.recommend === "skip"})'
check "scan: npmrc marked secret with a warning" jtrue "$SB/scan.json" 'd.candidates.some(function(c){return c.path === ".npmrc" && c.secret && c.warn.length > 0})'
check "scan: history file skip" jtrue "$SB/scan.json" 'd.candidates.some(function(c){return c.path === ".zsh_history" && c.recommend === "skip"})'
check "scan: unknown .config entry listed as Other" jtrue "$SB/scan.json" 'd.candidates.some(function(c){return c.path === ".config/my tool" && c.group === "Other" && c.type === "dir"})'
check "scan: dir size is a total" jtrue "$SB/scan.json" 'd.candidates.some(function(c){return c.path === ".config/my tool" && c.size > 0})'
check "scan: top-level fields" jtrue "$SB/scan.json" 'd.schema === 1 && d.interval_hours === 6 && d.user === "alex" && d.shell === "zsh" && d.store.exists === false && d.store.icloud === "drive" && d.features.brew === false'
check "scan: agents_doc available" jtrue "$SB/scan.json" 'd.features.agents_doc.available === true && d.features.agents_doc.existing.length === 0'
run E scan; check "scan (text) works" has "candidates"
run E scan --html "$SB/select.html"
check "scan --html writes the page" test $RC = 0 -a -f "$SB/select.html"
grep -F '{"schema":1' "$SB/select.html" > "$SB/select.json"
check "template: data line is valid JSON" json_ok "$SB/select.json"
check "template: token line replaced, everything else unchanged" test "$(sed '4d' "$SB/select.html" | hsh)" = "$(sed '4d' "$SK/assets/select.template.html" | hsh)"
check "template: no raw < in the data line" test -z "$(grep '<' "$SB/select.json")"
export HOMEDIR_HOST="Alex's MacBook Pro"

# --------------------------------------------------------------- init -------
echo "== init"
run E init -n; check "init -n changes nothing" test $RC = 0 -a ! -e "$STORE"
mkdir -p "$SB/foreign" && echo x > "$SB/foreign/file"
run E init --store "$SB/foreign"; check "init refuses a non-empty foreign folder" refused "is not a homedir store"
run E init
check "init creates the store in iCloud Drive (path with spaces)" test $RC = 0 -a -f "$STORE/manifest.tsv"
check "init prints the store path" test "$(echo "$OUT" | tail -n 1)" = "$STORE"
for f in README.homedir.md AGENTS.md homedir.conf manifest.tsv guide.html _homedir/homedir _homedir/catalog.tsv _homedir/guide.template.html _homedir/select.template.html _homedir/machines.tsv; do
  check "init: $f exists" test -f "$STORE/$f"
done
check "init: no README.md" test ! -e "$STORE/README.md"
check "init: copies/ and backups/ exist" test -d "$STORE/copies" -a -d "$STORE/backups"
check "init: backups/ is 700" test "$(mode "$STORE/backups")" = 700
check "init: engine is executable" test -x "$STORE/_homedir/homedir"
check "init: README.homedir.md under 80 lines, with the edit marker" test "$(wc -l < "$STORE/README.homedir.md")" -lt 80 && grep -qxF '<!-- Written by homedir init. Delete this line to keep your own edits. -->' "$STORE/README.homedir.md"
check "init: AGENTS.md is a short note (under 12 lines) naming README.homedir.md" test "$(wc -l < "$STORE/AGENTS.md")" -lt 12 && grep -q 'README.homedir.md' "$STORE/AGENTS.md"
check "init: AGENTS.md has no command or rules list" test -z "$(grep -E '^ *(- |\$|bash )' "$STORE/AGENTS.md")"
check "init: manifest header names README.homedir.md" grep -q 'See README.homedir.md' "$STORE/manifest.tsv"
if [ $OS = macos ]; then check "init: store pinned (Keep Downloaded xattr)" test "$(xattr -p 'com.apple.fileprovider.pinned#PX' "$STORE" 2>/dev/null)" = 1
else skip "init: store pinned (Keep Downloaded xattr)"; fi
check "init: machine recorded" grep -q "^Alex's MacBook Pro	alex	" "$STORE/_homedir/machines.tsv"
before=$(fp "$STORE")
run E init
check "init is idempotent (second run changes nothing)" test $RC = 0 -a "$before" = "$(fp "$STORE")"
run ST init; check "init from the store's own engine is idempotent" test $RC = 0 -a "$before" = "$(fp "$STORE")"

# ---------------------------------------------------------------- add -------
echo "== add"
HOMEFP=$(fp "$H")
run ST add link /etc/hosts;                check "refuse: outside home" refused "outside your home folder"
run ST add link "$SB/foreign/file";        check "refuse: absolute path outside home" refused "outside your home folder"
run ST add link ../x;                      check "refuse: path with .." refused "not supported"
run ST add link .nothing-here;             check "refuse: missing item" refused "does not exist"
run ST add link .ssh;                      check "refuse: never-whole folder (.ssh)" refused "must not be tracked as a whole"
run ST add link .claude;                   check "refuse: never-whole folder (.claude)" refused "must not be tracked as a whole"
run ST add link .ssh/id_ed25519;           check "refuse: private key (never)" refused "must never go into the store"
run ST add copy .aws/credentials;          check "refuse: credentials (never)" refused "must never go into the store"
run ST add link .cache;                    check "refuse: cache (never)" refused "must never go into the store"
run ST add link .config/karabiner;         check "refuse: folder containing a never item" refused "contains ~/.config/karabiner/automatic_backups"
run ST add link .config/sockdir;           check "refuse: folder with a socket" refused "socket or pipe"
run ST add link .config/fifodir;           check "refuse: folder with a FIFO" refused "socket or pipe"
run ST add link .config/fifodir/pipe;      check "refuse: a FIFO itself" refused "not a regular file"
run ST add link .elsewhere;                check "refuse: symlink pointing elsewhere" refused "is a symlink"
run ST add copy ".config/my tool";         check "refuse: copy of a folder" refused "copy works for single files"
run ST add link copies;                    check "refuse: reserved store name" refused "a name the store uses itself"
run ST add link "Library/Mobile Documents"; check "refuse: folder holding the store" refused "holds the store itself"
run ST add link "Library/Mobile Documents/com~apple~CloudDocs/homedir/manifest.tsv"; check "refuse: item inside the store" refused "inside the store"
run ST add link .zshrc -n;                 check "add -n prints the plan" has "would move ~/.zshrc"
run ST add bogus .zshrc;                   check "refuse: unknown add mode" test $RC -ne 0
check "refusals and dry runs changed nothing in ~" test "$HOMEFP" = "$(fp "$H")"
check "refusals left the manifest empty" test -z "$(grep -v '^#' "$STORE/manifest.tsv")"

zsum=$(sum "$H/.zshrc")
run ST add link .zshrc
check "add link: ~/.zshrc is now a symlink" test $RC = 0 -a -L "$H/.zshrc"
check "add link: absolute link target into the store" test "$(readlink "$H/.zshrc")" = "$STORE/zshrc"
check "add link: content preserved" test "$(sum "$STORE/zshrc")" = "$zsum"
check "add link: manifest row" grep -qxF "link	.zshrc	zshrc" "$STORE/manifest.tsv"
run ST add link .zshrc;                    check "refuse: already tracked" refused "already tracked"
run ST add link zshrc;                     check "refuse: store path collision" refused "already used by ~/.zshrc"
run ST add link zshrc home-zshrc;          check "explicit store path resolves the collision" test $RC = 0 -a -L "$H/zshrc" -a -f "$STORE/home-zshrc"
run ST add link copies home-copies;        check "explicit store path for a reserved name" test $RC = 0 -a -d "$STORE/home-copies"
run ST add link .config/git
check "add link folder" test $RC = 0 -a -L "$H/.config/git" -a -f "$STORE/config/git/ignore"
run ST add link .config/git/ignore;        check "refuse: inside a tracked folder" refused "inside ~/.config/git"
run ST add link .ssh/config;               check "add link .ssh/config" test $RC = 0 -a -L "$H/.ssh/config" -a "$(mode "$STORE/ssh/config")" = 600
run ST add link scripts;                   check "add link ~/scripts" test $RC = 0 -a -L "$H/scripts"
run ST add link .config/fish;              check "add link fish folder" test $RC = 0 -a -L "$H/.config/fish"
run ST add link .claude/CLAUDE.md;         check "add link inside a never-whole folder (single item)" test $RC = 0 -a -L "$H/.claude/CLAUDE.md"
run ST add link "Library/Application Support/Code/User/settings.json"
check "add link on a rewritten file is allowed, with a note" test $RC = 0 -a -L "$H/Library/Application Support/Code/User/settings.json"
check "add link on a rewritten file: trade-off note printed" has "follows you to every machine"
check "add link: store path with spaces" test -f "$STORE/Library/Application Support/Code/User/settings.json"
run ST add link "Library/Application Support/Code/User"; check "refuse: folder containing a tracked item" refused "already tracked"
run ST add copy .gitconfig
check "add copy: snapshot taken, file stays" test $RC = 0 -a -f "$H/.gitconfig" -a ! -L "$H/.gitconfig" -a "$(sum "$STORE/copies/$MA/gitconfig")" = "$(sum "$H/.gitconfig")"
run ST add copy .kube/config;              check "add copy with a secret warning" test $RC = 0 && has "may hold secrets"
check "add copy keeps the file mode in the snapshot" test "$(mode "$STORE/copies/$MA/kube/config")" = 600
run ST add copy .npmrc;                    check "add copy .npmrc" test $RC = 0
run ST add copy .claude/settings.json;     check "add copy .claude/settings.json" test $RC = 0

# A move that fails half way leaves the item where it was.
mkdir -p "$STORE/locked" && chmod 555 "$STORE/locked"
run ST add link ".config/my tool" "locked/my tool"
check "failed move: refused" test $RC -ne 0
check "failed move: item still in ~ (not a symlink)" test -d "$H/.config/my tool" -a ! -L "$H/.config/my tool" -a -f "$H/.config/my tool/settings.conf"
check "failed move: no manifest row" test -z "$(grep 'my tool' "$STORE/manifest.tsv")"
chmod 755 "$STORE/locked" 2>/dev/null; rmdir "$STORE/locked" 2>/dev/null
echo 'occupied' > "$STORE/taken"
run ST add link ".config/my tool" taken;   check "never overwrite in the store" refused "already has taken"
check "never overwrite: store file untouched" test "$(cat "$STORE/taken")" = occupied
rm -f "$STORE/taken"

# ------------------------------------------------------------- alias --------
echo "== alias"
run ST add alias .codex/AGENTS.md ../.claude/CLAUDE.md
check "alias: identical file replaced by the symlink" test $RC = 0 -a -L "$H/.codex/AGENTS.md" -a "$(readlink "$H/.codex/AGENTS.md")" = ../.claude/CLAUDE.md
check "alias: prints aliased" has "aliased ~/.codex/AGENTS.md -> ../.claude/CLAUDE.md"
check "alias: resolves to the same content" test "$(cat "$H/.codex/AGENTS.md")" = "Be brief."
mkdir -p .gemini && echo 'different' > .gemini/GEMINI.md
run ST add alias .gemini/GEMINI.md ../.claude/CLAUDE.md; check "alias refused when contents differ" refused "differ; merge them by hand"
check "alias refusal left the file" test -f "$H/.gemini/GEMINI.md" -a ! -L "$H/.gemini/GEMINI.md"
ln -s ../.claude/CLAUDE.md "$H/.gemini/AGENTS.md"
run ST add alias .gemini/AGENTS.md ../.claude/CLAUDE.md; check "alias: existing symlink with the same text recorded" test $RC = 0 && grep -qxF "alias	.gemini/AGENTS.md	../.claude/CLAUDE.md" "$STORE/manifest.tsv"
run ST add alias .gemini/x.md nowhere.md;  check "alias: unresolved link warns, still succeeds" test $RC = 0 -a -L "$H/.gemini/x.md" && has "does not lead anywhere"
check "manifest keeps alias rows after link and copy rows" test "$(awk -F '\t' '!/^#/{ if ($1 == "alias") a = 1; else if (a) bad = 1 } END { print bad + 0 }' "$STORE/manifest.tsv")" = 0
echo 'set number' > "$H/.ideavimrc"; run ST add link .ideavimrc
check "link added after aliases is written before them" test "$(awk -F '\t' '!/^#/{ if ($1 == "alias") a = 1; else if (a) bad = 1 } END { print bad + 0 }' "$STORE/manifest.tsv")" = 0

# ------------------------------------------------------------- sync ---------
echo "== sync"
mkdir -p "$H/bin" && cat > "$H/bin/fakebrew" <<'EOF'
#!/bin/sh
for a in "$@"; do case $a in --file=*) f=${a#--file=} ;; esac; done
printf 'brew "git"\n' > "$f"
EOF
chmod 755 "$H/bin/fakebrew"
export HOMEDIR_BREW="$H/bin/fakebrew"
run ST sync; echo "$OUT" > "$SB/sync1.log"
check "sync exit 0" test $RC = 0
check "sync: every line starts with a timestamp" ts_lines_ok "$SB/sync1.log"
check "sync: Brewfile written (mode 644)" test "$(cat "$STORE/copies/$MA/Brewfile" 2>/dev/null)" = 'brew "git"' -a "$(mode "$STORE/copies/$MA/Brewfile")" = 644
check "sync: backup created" test -n "$(ls "$STORE/backups" | grep '\.tar\.gz$')"
check "sync: guide.html written" test -f "$STORE/guide.html"
check "sync: perms.tsv records ssh/config 600" grep -qxF "600	ssh/config" "$STORE/_homedir/perms.tsv"
check "sync: perms.tsv records scripts/private.sh 700" grep -qxF "700	scripts/private.sh" "$STORE/_homedir/perms.tsv"
check "sync: perms.tsv records the snapshot kube/config 600" grep -qxF "600	copies/$MA/kube/config" "$STORE/_homedir/perms.tsv"
check "sync: perms.tsv skips default modes (644 file, 755 folder)" test -z "$(grep -E "	(zshrc|config/git)$" "$STORE/_homedir/perms.tsv")"
kube_stat=$(inode_mtime "$STORE/copies/$MA/kube/config")
sleep 1
printf '[user]\n\tname = alex\n[core]\n\teditor = vim\n' > "$H/.gitconfig"
run ST sync; echo "$OUT" > "$SB/sync2.log"
check "sync: changed copy refreshed" test "$(sum "$STORE/copies/$MA/gitconfig")" = "$(sum "$H/.gitconfig")"
check "sync: logs the copied file" has "copied ~/.gitconfig"
check "sync: unchanged snapshot not rewritten" test "$(inode_mtime "$STORE/copies/$MA/kube/config")" = "$kube_stat"
check "sync: only changed snapshots logged" test -z "$(grep 'copied ~/.kube' "$SB/sync2.log")"
check "sync: unchanged Brewfile not refreshed" test -z "$(grep 'Brewfile' "$SB/sync2.log")"
check "sync: one backup per day" test "$(ls "$STORE/backups" | grep -c '\.tar\.gz$')" = 1
# iCloud dropping a permission: sync puts the recorded mode back.
chmod 644 "$STORE/ssh/config"
run ST sync
check "sync: recorded mode reapplied after a drop" test "$(mode "$STORE/ssh/config")" = 600
# One failing row does not stop the others.
chmod 000 "$H/.npmrc"; echo '{"theme":"light"}' > "$H/.claude/settings.json"
run ST sync; echo "$OUT" > "$SB/sync3.log"
check "sync: a failing row makes the exit status non-zero" test $RC -ne 0
check "sync: rows after the failure still synced" test "$(sum "$STORE/copies/$MA/claude/settings.json")" = "$(sum "$H/.claude/settings.json")"
check "sync: failure logged with a timestamp" ts_lines_ok "$SB/sync3.log"
check "sync: says finished with errors" has "sync finished with errors"
chmod 600 "$H/.npmrc"
run ST sync -n; check "sync -n exits 0" test $RC = 0
export HOMEDIR_BREW=none

# ------------------------------------------------------------- relink -------
echo "== relink"
VS="Library/Application Support/Code/User/settings.json"
replace_with_plain() { local t; t=$(mktemp "$SB/r.XXXXXX"); cat "$H/$1" > "$t"; rm "$H/$1"; mv "$t" "$H/$1"; }
ST config RELINK 0 >/dev/null
replace_with_plain "$VS"
run ST sync
check "RELINK=0: plain file reported, left alone" test ! -L "$H/$VS" && has "replaced by a plain file"
ST config RELINK 1 >/dev/null
run ST sync
check "relink case 1 (identical): symlink restored" test -L "$H/$VS" -a "$H/$VS" -ef "$STORE/$VS"
check "relink case 1: logged" has "relinked ~/$VS"
# Case 2: the program wrote a newer, different file.
touch -t 202001010000 "$STORE/$VS"
old=$(cat "$STORE/$VS")
replace_with_plain "$VS"; echo '{"editor.fontSize": 15}' > "$H/$VS"
mkdir -p "$STORE/_homedir/replaced/Library/Application Support/Code/User"
for t in 20200101-000001 20200101-000002 20200101-000003 20200101-000004 20200101-000005 20200101-000006; do
  echo "old $t" > "$STORE/_homedir/replaced/$VS.$t"
done
run ST sync; echo "$OUT" > "$SB/relink2.log"
check "relink case 2 (newer): store now has the new content" test "$(cat "$STORE/$VS")" = '{"editor.fontSize": 15}'
check "relink case 2: symlink restored" test -L "$H/$VS" -a "$H/$VS" -ef "$STORE/$VS"
saved=$(ls "$STORE/_homedir/replaced/Library/Application Support/Code/User" | grep -v '^settings.json.2020' | head -n 1)
check "relink case 2: previous store version saved" test -n "$saved" -a "$(cat "$STORE/_homedir/replaced/Library/Application Support/Code/User/$saved" 2>/dev/null)" = "$old"
check "relink case 2: keeps the newest 5 saved versions" test "$(ls "$STORE/_homedir/replaced/Library/Application Support/Code/User" | wc -l | tr -d ' ')" = 5
check "relink case 2: log lines timestamped" ts_lines_ok "$SB/relink2.log"
# Case 3: the local file is older (another Mac changed the store's file).
replace_with_plain "$VS"; echo '{"stale": true}' > "$H/$VS"; touch -t 202001010000 "$H/$VS"
storenow=$(cat "$STORE/$VS")
run ST relink "~/$VS"
check "relink case 3 (older): local file set aside" test "$(cat "$H/$VS.pre-homedir" 2>/dev/null)" = '{"stale": true}'
check "relink case 3: store unchanged, symlink restored" test -L "$H/$VS" -a "$(cat "$STORE/$VS")" = "$storenow"
# Folders are only reported.
rm "$H/.config/git" && mkdir "$H/.config/git" && echo x > "$H/.config/git/ignore"
run ST sync
check "relink: a folder is only reported" test ! -L "$H/.config/git" && has "folders are not relinked"
run ST status; check "status shows not-a-symlink" has "not-a-symlink"
rm -rf "$H/.config/git" && ln -s "$STORE/config/git" "$H/.config/git"

# ------------------------------------------------------------ backup --------
echo "== backup"
newest=$(ls "$STORE/backups" | grep '\.tar\.gz$' | tail -n 1)
check "backup: mode 600" test "$(mode "$STORE/backups/$newest")" = 600
tar -tzf "$STORE/backups/$newest" > "$SB/tarlist"
check "backup: excludes backups/" test -z "$(grep '^homedir/backups' "$SB/tarlist")"
check "backup: excludes .DS_Store" test -z "$(grep 'DS_Store' "$SB/tarlist")"
check "backup: keeps a nested folder named backups" grep -q '^homedir/config/git/backups/keep.txt' "$SB/tarlist"
check "backup: holds manifest and snapshots" grep -q "^homedir/copies/$MA/gitconfig" "$SB/tarlist"
ln -s "$STORE" "$STORE/config/git/loop"
HOMEDIR_NOW=$(( $(date +%s) + 86400 )) ST backup >/dev/null 2>&1
nb=$(ls "$STORE/backups" | grep '\.tar\.gz$' | tail -n 1)
check "backup: a symlink to the store is not followed" test "$(tar -tvzf "$STORE/backups/$nb" | grep 'config/git/loop' | cut -c1)" = l -a -z "$(tar -tzf "$STORE/backups/$nb" | grep 'loop/')"
rm "$STORE/config/git/loop"

# Retention over 120 simulated days, checked against an independent model.
RS="$SB/retention store"
E init --store "$RS" >/dev/null || bad "retention store init"
T0=$(epoch_of '2026-01-01 12:00:00')
mism=0 maxn=0 d=0 model=
while [ $d -lt 120 ]; do
  now=$((T0 + d * 86400))
  HOMEDIR_NOW=$now /bin/bash "$RS/_homedir/homedir" backup >/dev/null 2>&1 || mism=$((mism + 1))
  # Model: keep the newest 7 plus, for each age, the oldest day no older than it.
  model=$(printf '%s\n%s\n' "$model" "$d" | awk -v today=$d 'NF { a[++n] = $1 }
    END { for (i = (n > 7 ? n - 6 : 1); i <= n; i++) k[a[i]] = 1
          split("14 30 60 90", ages, " ")
          for (j = 1; j <= 4; j++) for (i = 1; i <= n; i++) if (today - a[i] <= ages[j]) { k[a[i]] = 1; break }
          for (i = 1; i <= n; i++) if (a[i] in k) print a[i] }')
  expect=$(for x in $model; do efmt $((T0 + x * 86400)) %Y-%m-%d_%H%M%S.tar.gz; done)
  got=$(ls "$RS/backups" | grep '\.tar\.gz$' | sort)
  [ "$expect" = "$got" ] || mism=$((mism + 1))
  n=$(printf '%s\n' "$got" | grep -c .); [ $n -gt $maxn ] && maxn=$n
  d=$((d + 1))
done
check "retention: kept set matches the independent model on all 120 days" test $mism = 0
check "retention: never more than 11 tars" test $maxn -le 11
oldest=$(ls "$RS/backups" | grep '\.tar\.gz$' | head -n 1)
age=$(( (T0 + 119 * 86400 - $(o=${oldest%.tar.gz}; epoch_of "${o%%_*} ${o:11:2}:${o:13:2}:${o:15:2}")) / 86400 ))
check "retention: nothing older than 90 days (oldest is $age days)" test $age -le 90
before=$(ls "$RS/backups")
chmod 000 "$RS/manifest.tsv"
HOMEDIR_NOW=$((T0 + 200 * 86400)) /bin/bash "$RS/_homedir/homedir" backup > "$SB/tarfail.log" 2>&1; rc=$?
chmod 644 "$RS/manifest.tsv"
check "backup: tar failure exits non-zero" test $rc -ne 0
check "backup: tar failure prunes nothing" test "$before" = "$(ls "$RS/backups")"
check "backup: tar failure leaves no partial file" test -z "$(ls -A "$RS/backups" | grep partial)"
check "backup: failure logged with timestamps" ts_lines_ok "$SB/tarfail.log"
HOMEDIR_NOW=$((T0 + 200 * 86400)) /bin/bash "$RS/_homedir/homedir" backup -n > "$SB/dry.log" 2>&1
check "backup -n changes nothing" test "$before" = "$(ls "$RS/backups")" && grep -q 'would create' "$SB/dry.log"
HOMEDIR_NOW=$((T0 + 200 * 86400)) /bin/bash "$RS/_homedir/homedir" backup --prune-only >/dev/null 2>&1
check "backup --prune-only creates nothing" test -z "$(ls "$RS/backups" | grep "$(efmt $((T0 + 200 * 86400)) %Y-%m-%d)")"

# --------------------------------------------------------------- hook -------
echo "== hook"
ZPRE=$(cat "$H/.zshrc")
run ST hook install --shell zsh
check "hook zsh: installed" test $RC = 0 && grep -qxF '# >>> synced-home >>>' "$H/.zshrc"
check "hook zsh: ~/.zshrc (a tracked link) is still a symlink" test -L "$H/.zshrc" -a "$H/.zshrc" -ef "$STORE/zshrc"
check "hook: refers to the store via \$HOME" grep -qF '"$HOME/Library/Mobile Documents/com~apple~CloudDocs/homedir/_homedir/homedir"' "$H/.zshrc"
check "hook: no hard-coded home path" test -z "$(grep -F "$H" "$H/.zshrc")"
s1=$(sum "$STORE/zshrc")
run ST hook install --shell zsh
check "hook zsh: idempotent" test "$(sum "$STORE/zshrc")" = "$s1" -a "$(grep -c '>>> synced-home' "$H/.zshrc")" = 1 && has "already installed"
run ST hook status; check "hook status names the file" has "installed in ~/.zshrc"

# Start each real shell interactively against the sandbox home.
shell_fires() { # name, command...: hook fires (stamp made, sync runs) and adds no output
  local name=$1; shift
  local n0 out
  rm -f "$STAMPF"
  n0=$(sync_count)
  out=$("$@" 2>&1)
  if [ -f "$STAMPF" ] && wait_sync $((n0 + 1)); then ok "hook $name: a real interactive $name ran the sync"; else bad "hook $name: interactive $name did not run the sync"; fi
  BASE_OUT=$out
}
command -v zsh >/dev/null && {
  shell_fires zsh zsh -i -c exit
  with=$BASE_OUT
  rm -f "$STAMPF"; run ST hook remove
  check "hook zsh: removed, file back as before, still a symlink" test -L "$H/.zshrc" -a "$(cat "$H/.zshrc")" = "$ZPRE"
  without=$(zsh -i -c exit 2>&1)
  check "hook zsh: adds no output to shell startup" test "$with" = "$without"
  ST hook install --shell zsh >/dev/null
  touch "$STAMPF"; n0=$(sync_count)
  out=$(zsh -i -c exit 2>&1); sleep 1
  check "hook zsh: fresh stamp -> no sync" test "$(sync_count)" = "$n0" -a "$out" = "$without"
  ST hook remove >/dev/null
}
# bash: on macOS reads the first of .bash_profile/.bash_login/.profile as a
# login shell; on Linux terminals start non-login shells, which read .bashrc.
run ST hook install --shell bash
check "hook bash: goes into ~/$BRC" grep -qxF '# >>> synced-home >>>' "$H/$BRC"
for B in /bin/bash $(type -ap bash 2>/dev/null | grep -v '^/bin/bash$' | head -n 1); do
  shell_fires "bash ($B)" "$B" $BASH_I -c exit
  with=$BASE_OUT
  rm -f "$STAMPF"
  cp "$H/$BRC" "$SB/bp.keep"; ST hook remove >/dev/null
  without=$("$B" $BASH_I -c exit 2>&1)
  check "hook bash ($B): adds no output" test "$with" = "$without"
  cp "$SB/bp.keep" "$H/$BRC"
done
ST hook remove >/dev/null
check "hook bash: removed cleanly" test "$(cat "$H/$BRC")" = "$(printf '# bash\nexport A=1')"
# bash variants in a second fake home: only .profile; nothing at all.
H3="$SB/home3"; mkdir -p "$H3"
if [ $OS = macos ]; then
  echo 'export P=1' > "$H3/.profile"
  HOME="$H3" /bin/bash "$STORE/_homedir/homedir" hook install --shell bash >/dev/null 2>&1
  check "hook bash: uses ~/.profile when it is the only one (no .bash_profile created)" test ! -e "$H3/.bash_profile" && grep -qF 'synced-home' "$H3/.profile"
  rm -f "$H3/.profile"
else
  skip "hook bash: uses ~/.profile when it is the only one (login shells are a macOS case)"
fi
HOME="$H3" /bin/bash "$STORE/_homedir/homedir" hook install --shell bash >/dev/null 2>&1
check "hook bash: creates ~/$BRC when none exists" grep -qF 'synced-home' "$H3/$BRC"
rm -f "$H3/$BRC"
# Legacy marker (before the rename): replaced, never doubled; removed by hook remove.
printf 'export L=1\n\n# >>> homedir-icloud-sync >>>\n# old\n# <<< homedir-icloud-sync <<<\n' > "$H3/$BRC"
HOME="$H3" /bin/bash "$STORE/_homedir/homedir" hook install --shell bash >/dev/null 2>&1
check "hook: an old-name block is replaced by one new block" test "$(grep -c '>>> ' "$H3/$BRC")" = 1 && grep -qxF '# >>> synced-home >>>' "$H3/$BRC"
printf '# >>> homedir-icloud-sync >>>\n# old\n# <<< homedir-icloud-sync <<<\n' >> "$H3/$BRC"
HOME="$H3" /bin/bash "$STORE/_homedir/homedir" hook install --shell bash >/dev/null 2>&1; rc=$?
check "hook: old and new block together count as damaged, file left alone" test $rc -ne 0 && grep -qF 'homedir-icloud-sync' "$H3/$BRC"
printf 'export L=1\n\n# >>> homedir-icloud-sync >>>\n# old\n# <<< homedir-icloud-sync <<<\n' > "$H3/$BRC"
HOME="$H3" /bin/bash "$STORE/_homedir/homedir" hook remove >/dev/null 2>&1
check "hook remove: removes an old-name block" test "$(cat "$H3/$BRC")" = 'export L=1'
rm -f "$H3/$BRC"
# bash startup file that is a tracked link.
mv "$H/$BRC" "$SB/bp.orig"; echo 'export B=2' > "$SB/bp.target"; ln -s "$SB/bp.target" "$H/$BRC"
ST hook install --shell bash >/dev/null 2>&1
check "hook bash: writes through a symlinked startup file" test -L "$H/$BRC" && grep -qF 'synced-home' "$SB/bp.target"
ST hook remove >/dev/null; rm "$H/$BRC"; mv "$SB/bp.orig" "$H/$BRC"
# fish: a conf.d file; ~/.config/fish is a tracked link, so it lands in the store.
run ST hook install --shell fish
FF="$H/.config/fish/conf.d/homedir-sync.fish"
check "hook fish: conf.d file written into the linked folder" test -f "$STORE/config/fish/conf.d/homedir-sync.fish" -a -L "$H/.config/fish"
run ST hook install --shell fish; check "hook fish: idempotent" has "already installed"
command -v fish >/dev/null && {
  shell_fires fish fish -i -c exit
  with=$BASE_OUT; rm -f "$STAMPF"
  ST hook remove >/dev/null
  without=$(fish -i -c exit 2>&1)
  check "hook fish: adds no output" test "$with" = "$without"
  check "hook fish: removed" test ! -e "$FF"
}
run ST hook install --shell tcsh; check "hook: unknown shell prints the line, exit 0" test $RC = 0 && has "/bin/bash"
zs=$(sum "$STORE/zshrc")
run ST hook install --shell zsh -n; check "hook install -n changes nothing" test $RC = 0 -a "$(sum "$STORE/zshrc")" = "$zs" && has "would add"

# --------------------------------------------------------------- auto -------
echo "== auto"
wait_sync 0; sleep 1
touch "$STAMPF"; n0=$(sync_count)
TIMEFORMAT=%R; t=$( { time ST auto >"$SB/auto.out" 2>&1; } 2>&1 )
check "auto with a fresh stamp returns fast (${t}s)" awk -v t="$t" 'BEGIN { exit !(t < 0.5) }'
sleep 1
check "auto with a fresh stamp starts no sync" test "$(sync_count)" = "$n0"
check "auto prints nothing" test ! -s "$SB/auto.out"
touch -t "$(efmt $(( $(date +%s) - 7 * 3600 )) %Y%m%d%H%M)" "$STAMPF"
t=$( { time ST auto >"$SB/auto.out" 2>&1; } 2>&1 )
check "auto with an old stamp returns fast too (${t}s)" awk -v t="$t" 'BEGIN { exit !(t < 0.5) }'
check "auto refreshed the stamp" test -n "$(find "$STAMPF" -mmin -1)"
check "auto started a background sync" wait_sync $((n0 + 1))
check "auto prints nothing (old stamp)" test ! -s "$SB/auto.out"
check "sync log: every line timestamped" ts_lines_ok "$LOG"

# ------------------------------------------------------------- status -------
echo "== status"
cp "$H/.gitconfig" "$SB/gc"; echo '# changed' >> "$H/.gitconfig"
rm "$H/.gemini/AGENTS.md"
run ST status --json; echo "$OUT" > "$SB/status.json"
check "status --json valid" json_ok "$SB/status.json"
check "status: stale snapshot" jtrue "$SB/status.json" 'd.rows.some(function(r){return r.home === ".gitconfig" && r.health === "stale"})'
check "status: missing alias" jtrue "$SB/status.json" 'd.rows.some(function(r){return r.home === ".gemini/AGENTS.md" && r.health === "missing"})'
check "status: unresolved alias" jtrue "$SB/status.json" 'd.rows.some(function(r){return r.home === ".gemini/x.md" && r.health === "unresolved"})'
check "status: ok link" jtrue "$SB/status.json" 'd.rows.some(function(r){return r.home === ".zshrc" && r.health === "ok"})'
check "status: store path with spaces, count" jtrue "$SB/status.json" 'd.store === "~/Library/Mobile Documents/com~apple~CloudDocs/homedir" && d.count === d.rows.length && d.backups >= 1'
run ST status; check "status text" has "need attention"
mv "$SB/gc" "$H/.gitconfig"; ln -s ../.claude/CLAUDE.md "$H/.gemini/AGENTS.md"

# --------------------------------------------------------- agents-doc -------
echo "== agents-doc"
run ST agents-doc install
check "agents-doc: ~/README.homedir.md links to the store's README" test $RC = 0 -a "$H/README.homedir.md" -ef "$STORE/README.homedir.md"
check "agents-doc: ~/AGENTS.md links to the store's AGENTS.md" test $RC = 0 -a "$H/AGENTS.md" -ef "$STORE/AGENTS.md"
check "agents-doc: ~/CLAUDE.md -> AGENTS.md" test "$(readlink "$H/CLAUDE.md")" = AGENTS.md
check "agents-doc: rows" grep -qxF "link	README.homedir.md	README.homedir.md" "$STORE/manifest.tsv" && grep -qxF "link	AGENTS.md	AGENTS.md" "$STORE/manifest.tsv" && grep -qxF "alias	CLAUDE.md	AGENTS.md" "$STORE/manifest.tsv"
run ST agents-doc install; check "agents-doc: idempotent" test $RC = 0 -a "$(awk -F "\t" "\$2 == \"AGENTS.md\" || \$2 == \"CLAUDE.md\"" "$STORE/manifest.tsv" | wc -l | tr -d " ")" = 2
run ST agents-doc status; check "agents-doc status covers all three" has "~/AGENTS.md: installed" && has "~/CLAUDE.md: installed" && has "~/README.homedir.md: installed"
check "the store's AGENTS.md now names ~/README.homedir.md" grep -qF '~/README.homedir.md' "$STORE/AGENTS.md"
run ST agents-doc print
check "agents-doc print: the note, no marker line" test $RC = 0 && has "~/README.homedir.md" && has "write through a symlink" && ! has "Written by homedir init"
check "agents-doc print: short" test "$(printf '%s\n' "$OUT" | wc -l)" -lt 12
run ST remove README.homedir.md -n; check "remove -n of the README link: only the symlink" has "the store keeps its own README.homedir.md"
echo '# mine' > "$H3/AGENTS.md"
HOME="$H3" run /bin/bash "$STORE/_homedir/homedir" agents-doc install
check "agents-doc: refuses when ~/AGENTS.md is not ours, names it" refused "~/AGENTS.md" && has "agents-doc print" && test "$(cat "$H3/AGENTS.md")" = '# mine'
check "agents-doc: taken AGENTS.md still gets the README link" test "$H3/README.homedir.md" -ef "$STORE/README.homedir.md" -a ! -e "$H3/CLAUDE.md"
HOME="$H3" run /bin/bash "$ENG" --store "$STORE" scan --json; echo "$OUT" > "$SB/scan3.json"
check "scan: agents_doc not available when ~/AGENTS.md exists" jtrue "$SB/scan3.json" 'd.features.agents_doc.available === false && d.features.agents_doc.existing[0] === "AGENTS.md"'
run ST guide "$SB/guide.html"
grep -F '{"schema":1' "$SB/guide.html" > "$SB/guide.json"
check "guide JSON valid" json_ok "$SB/guide.json"
check "guide: alias entry has target, no store" jtrue "$SB/guide.json" 'd.entries.some(function(e){return e.mode === "alias" && e.home === ".codex/AGENTS.md" && e.target === "../.claude/CLAUDE.md" && !("store" in e)})'
check "guide: copy entry store is this Mac's snapshot under copies/<Mac>/" jtrue "$SB/guide.json" 'd.entries.some(function(e){return e.mode === "copy" && e.home === ".kube/config" && e.store === "copies/" + a[0] + "/kube/config" && e.secret === true})' "$MA"
check "guide: relink, agents_doc, keep_ages, backups, machines" jtrue "$SB/guide.json" 'd.relink === true && d.agents_doc === true && d.readme === "~/README.homedir.md" && d.keep_ages.join() === "14,30,60,90" && d.backups.length >= 1 && d.machines[0].user === "alex" && d.interval_hours === 6'
check "guide: template filled, rest unchanged" test "$(sed '4d' "$SB/guide.html" | hsh)" = "$(sed '4d' "$SK/assets/guide.template.html" | hsh)"
if [ -f "$REAL_ASSETS/guide.template.html" ] && [ -f "$REAL_ASSETS/select.template.html" ]; then
  for t in guide select; do
    tl=$(grep -nx '[[:space:]]*__HOMEDIR_DATA__[[:space:]]*' "$REAL_ASSETS/$t.template.html" | cut -d: -f1)
    check "real $t template: exactly one token line" test "$(echo "$tl" | grep -c .)" = 1
  done
  tl=$(grep -nx '[[:space:]]*__HOMEDIR_DATA__[[:space:]]*' "$REAL_ASSETS/guide.template.html" | cut -d: -f1)
  cp "$REAL_ASSETS/guide.template.html" "$STORE/_homedir/guide.template.html"
  ST guide "$SB/real-guide.html" >/dev/null 2>&1
  check "real guide template: filled, rest unchanged" test "$(sed "${tl}d" "$SB/real-guide.html" | hsh)" = "$(sed "${tl}d" "$REAL_ASSETS/guide.template.html" | hsh)"
  grep -F '{"schema":1' "$SB/real-guide.html" > "$SB/real-guide.json"
  check "real guide template: data is valid JSON" json_ok "$SB/real-guide.json"
  cp "$SK/assets/select.template.html" "$SB/standin.html"; cp "$REAL_ASSETS/select.template.html" "$SK/assets/select.template.html"
  E scan --html "$SB/real-select.html" >/dev/null 2>&1
  grep -F '{"schema":1' "$SB/real-select.html" > "$SB/real-select.json"
  check "real select template: data is valid JSON" json_ok "$SB/real-select.json"
  check "real select template: no token left" test -z "$(grep -x '[[:space:]]*__HOMEDIR_DATA__[[:space:]]*' "$SB/real-select.html")"
  cp "$SB/standin.html" "$SK/assets/select.template.html"
fi

# --------------------------------------------------------------- restore ----
echo "== restore on a second Mac (user bob)"
wait_sync 0
ST sync >/dev/null 2>&1
H2="$SB/Users/bob home"
S2="$H2/Library/Mobile Documents/com~apple~CloudDocs/homedir"
mkdir -p "${S2%/*}"
cp -Rp "$STORE" "$S2"
# iCloud may drop permissions: simulate it.
find "$S2" -type f -exec chmod 644 {} + ; find "$S2" -type d -exec chmod 755 {} +
mkdir -p "$H2/.claude"
echo 'bob zshrc' > "$H2/.zshrc"
echo 'bob gitconfig' > "$H2/.gitconfig"
mkdir -p "$H2/.codex" && echo 'bob agents' > "$H2/.codex/AGENTS.md"
R2() { HOME="$H2" HOMEDIR_USER=bob HOMEDIR_HOST="Mac mini" HOMEDIR_SHELL=fish /bin/bash "$S2/_homedir/homedir" "$@"; }
run R2 restore -n; check "restore -n changes nothing" test $RC = 0 -a ! -L "$H2/.zshrc"
run R2 restore; echo "$OUT" > "$SB/restore1.log"
check "restore: exit 0" test $RC = 0
check "restore: links point into bob's store" test "$(readlink "$H2/.ssh/config")" = "$S2/ssh/config" -a "$H2/.config/fish" -ef "$S2/config/fish"
check "restore: thing in the way set aside, not deleted" test "$(cat "$H2/.zshrc.pre-homedir")" = 'bob zshrc' -a -L "$H2/.zshrc"
check "restore: existing copy kept" test "$(cat "$H2/.gitconfig")" = 'bob gitconfig'
check "restore: missing copy restored with its mode" test "$(cat "$H2/.kube/config")" = "$(cat "$STORE/copies/$MA/kube/config")" -a "$(mode "$H2/.kube/config")" = 600
check "restore: aliases made after links" test "$(readlink "$H2/.codex/AGENTS.md")" = ../.claude/CLAUDE.md -a "$(cat "$H2/.codex/AGENTS.md")" = "Be brief."
check "restore: alias in the way set aside" test "$(cat "$H2/.codex/AGENTS.md.pre-homedir")" = 'bob agents'
check "restore: prints aliased lines" grep -q '^aliased ~/.codex/AGENTS.md -> ../.claude/CLAUDE.md' "$SB/restore1.log"
check "restore: README link, AGENTS.md and CLAUDE.md recreated" test "$H2/README.homedir.md" -ef "$S2/README.homedir.md" -a "$H2/AGENTS.md" -ef "$S2/AGENTS.md" -a "$(readlink "$H2/CLAUDE.md")" = AGENTS.md
check "restore: perms reapplied (ssh/config 600)" test "$(mode "$S2/ssh/config")" = 600
check "restore: perms reapplied (private.sh 700, engine 755)" test "$(mode "$S2/scripts/private.sh")" = 700 -a "$(mode "$S2/_homedir/homedir")" = 755
check "restore: machine recorded for bob" grep -q "^Mac mini	bob	" "$S2/_homedir/machines.tsv"
check "restore: hook for bob's login shell (fish, in the linked folder)" test -f "$S2/config/fish/conf.d/homedir-sync.fish"
FP2=$(fp "$H2")
run R2 restore
check "restore: second run is a no-op" test $RC = 0 && has "Nothing to do" && test "$FP2" = "$(fp "$H2")"
TR="$SB/trial target"
run R2 restore "$TR"
check "restore trial: links made in the target" test -L "$TR/.zshrc" -a "$TR/.zshrc" -ef "$S2/zshrc"
check "restore trial: no hook installed, no machine recorded" has "the hook was not installed" && test "$(grep -c bob "$S2/_homedir/machines.tsv")" = 1
run R2 restore "$S2/inside"; check "restore: target inside the store refused" refused "must not be inside the store"
command -v fish >/dev/null && {
  rm -f "$H2/.local/state/homedir/sync.stamp"
  HOME="$H2" HOMEDIR_USER=bob HOMEDIR_HOST="Mac mini" fish -i -c exit >/dev/null 2>&1
  t=0; while [ $t -lt 100 ] && ! grep -q 'sync finished' "$H2/$LOGREL" 2>/dev/null; do sleep 0.2; t=$((t + 1)); done
  check "restore: bob's fish runs the restored hook" grep -q 'sync finished' "$H2/$LOGREL"
}

# -------------------------------------------------------------- remove ------
echo "== remove"
wait_sync 0; sleep 1
run ST remove .zshrc -n; check "remove -n changes nothing" test -L "$H/.zshrc"
run ST remove .zshrc
check "remove link: moved back as a plain file" test $RC = 0 -a -f "$H/.zshrc" -a ! -L "$H/.zshrc" -a ! -e "$STORE/zshrc"
check "remove link: content intact (with the hook block from earlier tests removed)" grep -q 'alias ll' "$H/.zshrc"
run ST remove .config/git
check "remove link folder: moved back" test -d "$H/.config/git" -a ! -L "$H/.config/git" -a -f "$H/.config/git/ignore" -a ! -e "$STORE/config/git"
run ST remove .kube/config
check "remove copy: snapshot deleted from this Mac's folder, file kept" test $RC = 0 -a ! -e "$STORE/copies/$MA/kube/config" -a -f "$H/.kube/config"
run ST remove .codex/AGENTS.md
check "remove alias: symlink deleted, row dropped" test $RC = 0 -a ! -e "$H/.codex/AGENTS.md" -a -z "$(grep '\.codex/AGENTS.md' "$STORE/manifest.tsv")"
run ST remove .not-tracked; check "remove: not tracked refused" refused "is not tracked"
replace_with_plain .ssh/config
run ST remove .ssh/config; check "remove: refuses a link replaced by a plain file" refused "no longer a symlink"
run ST relink .ssh/config; check "relink by hand fixes it" test -L "$H/.ssh/config"
run ST agents-doc remove
check "agents-doc remove: all three links gone, store files kept" test ! -e "$H/AGENTS.md" -a ! -L "$H/CLAUDE.md" -a ! -L "$H/README.homedir.md" -a -f "$STORE/AGENTS.md" -a -f "$STORE/README.homedir.md"
check "agents-doc remove: rows dropped" test -z "$(awk -F '\t' '$2 == "AGENTS.md" || $2 == "CLAUDE.md" || $2 == "README.homedir.md"' "$STORE/manifest.tsv")"

# ------------------------------------------------- per-Mac snapshots -------
echo "== per-Mac snapshots"
export HOMEDIR_BREW="$H/bin/fakebrew"
MB=Mac_mini
H3="$SB/Users/carol home"; mkdir -p "$H3"
MBX() { HOME="$H3" HOMEDIR_USER=carol HOMEDIR_HOST="Mac mini" HOMEDIR_SHELL=zsh /bin/bash "$STORE/_homedir/homedir" "$@"; }
echo 'alex v1' > "$H/.pm.conf"; echo 'mini v1' > "$H3/.pm.conf"
run ST add copy .pm.conf
check "per-Mac: add copy writes copies/<Mac>/..., manifest row stays copies/..." test $RC = 0 -a "$(cat "$STORE/copies/$MA/pm.conf")" = 'alex v1' -a ! -e "$STORE/copies/pm.conf" -a "$(awk -F '\t' '$2 == ".pm.conf" { print $1 "|" $3 }' "$STORE/manifest.tsv")" = 'copy|copies/pm.conf'
run MBX sync
check "per-Mac: second Mac syncs its own content to its own folder" test "$(cat "$STORE/copies/$MB/pm.conf")" = 'mini v1' -a "$(cat "$STORE/copies/$MA/pm.conf")" = 'alex v1' -a ! -e "$STORE/copies/pm.conf"
echo 'alex v2' > "$H/.pm.conf"; run ST sync
check "per-Mac: neither Mac overwrites the other's snapshot" test "$(cat "$STORE/copies/$MA/pm.conf")" = 'alex v2' -a "$(cat "$STORE/copies/$MB/pm.conf")" = 'mini v1'
check "per-Mac: home files untouched by the other Mac" test "$(cat "$H/.pm.conf")" = 'alex v2' -a "$(cat "$H3/.pm.conf")" = 'mini v1'
check "per-Mac: each Mac has its own Brewfile, no flat one" test -f "$STORE/copies/$MA/Brewfile" -a -f "$STORE/copies/$MB/Brewfile" -a ! -e "$STORE/copies/Brewfile"
check "per-Mac: both Macs recorded in machines.tsv" grep -q '^Mac mini	carol	' "$STORE/_homedir/machines.tsv"
ST status --json > "$SB/status-pm.json" 2>/dev/null
check "per-Mac: status --json shows this Mac's snapshot path" jtrue "$SB/status-pm.json" 'd.rows.some(function(r){return r.home === ".pm.conf" && r.store === "copies/" + a[0] + "/pm.conf" && r.health === "ok"})' "$MA"
run MBX status
check "per-Mac: status on the other Mac sees its own snapshot" has "ok"
# Legacy migration.
run ST add copy .pm2.conf; echo 'p2' > "$H/.pm2.conf"; run ST add copy .pm2.conf
mkdir -p "$H/.cfgdir" && echo 'c' > "$H/.cfgdir/x.conf"; run ST add copy .cfgdir/x.conf
mkdir -p "$STORE/copies/cfgdir" "$STORE/copies/stray"
echo legacy > "$STORE/copies/pm2.conf"; echo legacy > "$STORE/copies/cfgdir/x.conf"; echo legacy > "$STORE/copies/Brewfile"
echo keep > "$STORE/copies/unrelated.txt"; echo keep > "$STORE/copies/stray/file"
fp_before=$(fp "$STORE")
run ST sync -n
check "legacy: sync -n describes the removal and changes nothing" test $RC = 0 -a "$(fp "$STORE")" = "$fp_before" -a -f "$STORE/copies/pm2.conf" && has "would remove the older shared snapshot copies/pm2.conf"
run ST sync
check "legacy: flat copies of current rows and the Brewfile removed" test ! -e "$STORE/copies/pm2.conf" -a ! -e "$STORE/copies/cfgdir/x.conf" -a ! -e "$STORE/copies/Brewfile"
check "legacy: empty legacy folder removed" test ! -e "$STORE/copies/cfgdir"
check "legacy: other files and folders left alone" test "$(cat "$STORE/copies/unrelated.txt")" = keep -a "$(cat "$STORE/copies/stray/file")" = keep
check "legacy: per-Mac snapshots kept" test "$(cat "$STORE/copies/$MA/pm2.conf")" = p2 -a "$(cat "$STORE/copies/$MA/cfgdir/x.conf")" = c -a -f "$STORE/copies/$MA/Brewfile"
check "legacy: the other Mac's snapshot untouched" test "$(cat "$STORE/copies/$MB/pm.conf")" = 'mini v1'
# Legacy removal also when the snapshot has to be written.
echo legacy > "$STORE/copies/pm.conf"; echo 'alex v3' > "$H/.pm.conf"; run ST sync
check "legacy: removed when the per-Mac snapshot is refreshed" test ! -e "$STORE/copies/pm.conf" -a "$(cat "$STORE/copies/$MA/pm.conf")" = 'alex v3'
# Restore seeding.
R_AT() { HOME="$1" HOMEDIR_USER=guest HOMEDIR_HOST="$2" HOMEDIR_SHELL=zsh /bin/bash "$STORE/_homedir/homedir" restore --no-hook; }
touch -t 202001010000 "$STORE/copies/$MA/pm.conf"; touch -t 202201010000 "$STORE/copies/$MB/pm.conf"
H4="$SB/Users/dan home"; mkdir -p "$H4"
run R_AT "$H4" "Mac studio"
check "restore: new Mac seeded from the newest other snapshot, source printed" test "$(cat "$H4/.pm.conf")" = 'mini v1' && has "from the snapshot of $MB"
touch -t 202301010000 "$STORE/copies/$MA/pm.conf"
H5="$SB/Users/eve home"; mkdir -p "$H5"
run R_AT "$H5" "Mac mini"
check "restore: own snapshot wins even when another is newer, source printed" test "$(cat "$H5/.pm.conf")" = 'mini v1' && has "from this machine's own snapshot"
H6="$SB/Users/fay home"; mkdir -p "$H6"; echo mine > "$H6/.pm.conf"
run R_AT "$H6" "Mac mini"
check "restore: an existing home file is never overwritten" test "$(cat "$H6/.pm.conf")" = mine
H7="$SB/Users/gus home"; mkdir -p "$H7"; run R_AT "$H7" "Mac studio"
check "restore: newest wins (here the other Mac's, newer one)" test "$(cat "$H7/.pm.conf")" = 'alex v3'
rm -f "$STORE/copies/$MA/pm2.conf" "$STORE/copies/$MB/pm2.conf"; echo legacyonly > "$STORE/copies/pm2.conf"
H8="$SB/Users/hal home"; mkdir -p "$H8"; run R_AT "$H8" "Mac studio"
check "restore: falls back to the legacy flat snapshot" test "$(cat "$H8/.pm2.conf")" = legacyonly && has "older shared snapshot"
# Remove cleans every Mac's folder.
echo 'legacy' > "$STORE/copies/pm.conf"
fp_before=$(fp "$STORE"); mf_before=$(cat "$STORE/manifest.tsv")
run ST remove .pm.conf -n
check "remove -n: describes all Macs and changes nothing" test $RC = 0 -a "$(fp "$STORE")" = "$fp_before" -a "$(cat "$STORE/manifest.tsv")" = "$mf_before" && has "every machine"
run ST remove .pm.conf
check "remove: row dropped, home file kept" test $RC = 0 -a -z "$(grep '\.pm\.conf' "$STORE/manifest.tsv")" -a -f "$H/.pm.conf"
check "remove: snapshot gone from every Mac folder and the legacy path" test ! -e "$STORE/copies/$MA/pm.conf" -a ! -e "$STORE/copies/$MB/pm.conf" -a ! -e "$STORE/copies/pm.conf"
check "remove: says it deleted every Mac's snapshots" has "for every machine"
check "remove: other rows' snapshots untouched" test -f "$STORE/copies/$MA/cfgdir/x.conf" -a -f "$STORE/copies/$MA/Brewfile"
export HOMEDIR_BREW=none

# --------------------------------------------------------------- config -----
echo "== config"
run ST config SYNC_INTERVAL_HOURS 3; check "config set" grep -qx 'SYNC_INTERVAL_HOURS=3' "$STORE/homedir.conf"
run ST config BREWFILE maybe; check "config rejects bad values" refused "must be 0 or 1"
run ST config; check "config show" has "SYNC_INTERVAL_HOURS=3"

# ------------------------------------------------------------ uninstall -----
echo "== uninstall (a store made by this skill)"
HU="$SB/Users/una home"; SU="$HU/Sync/homedir"; mkdir -p "$HU"
US() { HOME="$HU" HOMEDIR_USER=una HOMEDIR_HOST=una-box HOMEDIR_SHELL=bash /bin/bash "$SU/_homedir/homedir" "$@"; }
(
  cd "$HU" || exit 1
  printf '# una zsh\n' > .zshrc
  printf '# una bash\n' > "$BRC"
  mkdir -p .ssh .config/tool/sub .claude .codex .gemini
  printf 'Host *\n' > .ssh/config; chmod 600 .ssh/config
  printf '#!/bin/sh\n' > .config/tool/run.sh; chmod 700 .config/tool/run.sh
  echo nested > .config/tool/sub/n.txt; ln -s sub/n.txt .config/tool/inner-link
  printf 'Be kind. See ~/README.homedir.md\n' > .claude/CLAUDE.md
  cp .claude/CLAUDE.md .codex/AGENTS.md
  printf '[user]\n' > .gitconfig
  echo f > .foreignrc; echo p > .plainrc; echo b > .brokenrc
  touch -t 202101020304 .zshrc
)
HOME="$HU" /bin/bash "$ENG" init --store "$SU" >/dev/null 2>&1
for p in .zshrc "$BRC" .ssh/config .config/tool .claude/CLAUDE.md .foreignrc .plainrc .brokenrc; do US add link "$p" >/dev/null 2>&1; done
US add copy .gitconfig >/dev/null 2>&1
US add alias .codex/AGENTS.md ../.claude/CLAUDE.md >/dev/null 2>&1
US add alias .gemini/x.md nowhere.md >/dev/null 2>&1
US agents-doc install >/dev/null 2>&1
US hook install --shell bash >/dev/null 2>&1
check "uninstall setup: hook in the linked ~/$BRC, agents note linked" grep -qF 'synced-home' "$SU/${BRC#.}" && test -L "$HU/AGENTS.md" -a -L "$HU/CLAUDE.md"
echo other > "$SB/foreign-target"; rm "$HU/.foreignrc"; ln -s "$SB/foreign-target" "$HU/.foreignrc"
rm "$HU/.plainrc"; echo 'plain now' > "$HU/.plainrc"
mv "$SU/brokenrc" "$SB/brokenrc.saved"
chmod 644 "$SU/ssh/config"    # the sync service dropped a mode; perms.tsv has 600
SFP=$(fp "$SU"); HFP=$(fp "$HU")
run US uninstall -n
check "uninstall -n: prints the plan, including the failure ahead (exit non-zero)" test $RC -ne 0 && has "FAILED ~/.brokenrc" && has "would put back ~/.zshrc" && has "would remove ~/AGENTS.md" && has "would remove the homedir hook"
check "uninstall -n: changes nothing in ~ or the store" test "$(fp "$HU")" = "$HFP" -a "$(fp "$SU")" = "$SFP"
run US uninstall; echo "$OUT" > "$SB/uninstall.log"
check "uninstall: exit non-zero when an item could not be restored" test $RC -ne 0 && has "FAILED ~/.brokenrc"
check "uninstall: the failed item stays linked" test -L "$HU/.brokenrc"
check "uninstall: file back as a real file, identical content" test -f "$HU/.zshrc" -a ! -L "$HU/.zshrc" && cmp -s "$HU/.zshrc" "$SU/zshrc"
check "uninstall: times preserved" test "$(mtime "$HU/.zshrc")" = "$(mtime "$SU/zshrc")"
check "uninstall: folder back, identical, inner symlink kept" test -d "$HU/.config/tool" -a ! -L "$HU/.config/tool" -a "$(readlink "$HU/.config/tool/inner-link")" = sub/n.txt && test "$(cat "$HU/.config/tool/sub/n.txt")" = nested
check "uninstall: modes preserved (700 script)" test "$(mode "$HU/.config/tool/run.sh")" = 700
check "uninstall: recorded mode put back on the copy (ssh/config 600)" test "$(mode "$HU/.ssh/config")" = 600
check "uninstall: alias kept when its target still exists" test -L "$HU/.codex/AGENTS.md" -a "$(cat "$HU/.codex/AGENTS.md")" = "$(cat "$HU/.claude/CLAUDE.md")" && has "kept the alias ~/.codex/AGENTS.md"
check "uninstall: dangling alias left and reported" test -L "$HU/.gemini/x.md" && has "leads nowhere"
check "uninstall: foreign symlink left alone and reported" test "$(readlink "$HU/.foreignrc")" = "$SB/foreign-target" && has "not into this store"
check "uninstall: plain file left alone and reported" test "$(cat "$HU/.plainrc")" = 'plain now' && has "already a real file"
check "uninstall: copy row's file untouched" test "$(cat "$HU/.gitconfig")" = '[user]' -a ! -L "$HU/.gitconfig"
check "uninstall: agents note links removed" test ! -e "$HU/AGENTS.md" -a ! -L "$HU/AGENTS.md" -a ! -L "$HU/CLAUDE.md" -a ! -L "$HU/README.homedir.md"
check "uninstall: hook removed from the home file, not from the store" test -f "$HU/$BRC" -a ! -L "$HU/$BRC" && ! grep -qF 'synced-home' "$HU/$BRC" && grep -qF 'synced-home' "$SU/${BRC#.}"
check "uninstall: a pasted note is reported, not edited" has "~/.claude/CLAUDE.md mentions README.homedir.md" && grep -qF 'README.homedir.md' "$HU/.claude/CLAUDE.md"
check "uninstall: the store is untouched" test "$(fp "$SU")" = "$SFP"
check "uninstall: says the store is left whole, with its path" has "left whole" && has "$SU"
mv "$SB/brokenrc.saved" "$SU/brokenrc"
run US uninstall
check "uninstall again: the fixed item comes back, exit 0" test $RC = 0 -a -f "$HU/.brokenrc" -a ! -L "$HU/.brokenrc" && has "put back ~/.brokenrc"
run US init; check "after uninstall: init works on the same store" test $RC = 0
run US restore --no-hook
check "after uninstall: restore links again, home file set aside" test $RC = 0 -a -L "$HU/.zshrc" -a "$HU/.zshrc" -ef "$SU/zshrc" && test "$(cat "$HU/.zshrc.pre-homedir")" = '# una zsh'
run US status; check "after uninstall: status shows the links healthy" has "ok            link  ~/.zshrc"

echo "== uninstall (a hand-built store: only manifest.tsv and the items)"
HB="$SB/Users/hank home"; HS="$HB/old-dotfiles"
mkdir -p "$HS/config/nvim" "$HS/copies/oldmac" "$HB/.config" "$HB/.vim"
printf 'link\t.vimrc\tvimrc\nlink\t.config/nvim\tconfig/nvim\ncopy\t.tool.json\tcopies/oldmac/tool.json\nalias\t.vim/vimrc\t../.vimrc\n' > "$HS/manifest.tsv"
echo 'set nu' > "$HS/vimrc"; chmod 640 "$HS/vimrc"; echo 'vim.o.nu = true' > "$HS/config/nvim/init.lua"; echo '{}' > "$HS/copies/oldmac/tool.json"
ln -s "$HS/vimrc" "$HB/.vimrc"; ln -s "$HS/config/nvim" "$HB/.config/nvim"; echo '{}' > "$HB/.tool.json"; ln -s ../.vimrc "$HB/.vim/vimrc"
HSF=$(fp "$HS"); HBF=$(fp "$HB")
HBE() { HOME="$HB" HOMEDIR_HOST=hank HOMEDIR_SHELL=zsh /bin/bash "$ENG" --store "$HS" "$@"; }
run HBE uninstall -n
check "hand-built: dry run changes nothing" test $RC = 0 -a "$(fp "$HB")" = "$HBF" && has "would put back ~/.vimrc"
run HBE uninstall
check "hand-built: exit 0" test $RC = 0
check "hand-built: file and folder back, identical, mode kept" test ! -L "$HB/.vimrc" -a ! -L "$HB/.config/nvim" -a "$(mode "$HB/.vimrc")" = 640 && cmp -s "$HB/.vimrc" "$HS/vimrc" && cmp -s "$HB/.config/nvim/init.lua" "$HS/config/nvim/init.lua"
check "hand-built: alias kept (target exists)" test -L "$HB/.vim/vimrc" -a "$(cat "$HB/.vim/vimrc")" = 'set nu'
check "hand-built: store untouched, no _homedir made" test "$(fp "$HS")" = "$HSF" -a ! -e "$HS/_homedir"

# ------------------------------------------------------- scan --previous ----
echo "== scan --previous"
HP="$SB/Users/pia home"; mkdir -p "$HP/.config/fish" "$HP/.ssh" "$HP/.claude" "$HP/.codex" "$HP/work" "$HP/.gemini"
(
  cd "$HP" || exit 1
  echo z > .zshrc; printf '[user]\n' > .gitconfig; echo f > .config/fish/config.fish; echo w > .weirdrc
  printf -- '-----BEGIN OPENSSH PRIVATE KEY-----\nx\n' > .ssh/id_ed25519
  echo same > .claude/CLAUDE.md; echo same > .codex/AGENTS.md; echo differs > .other.md
  echo t > work/tool.conf; ln -s "$SB/foreign-target" .stilllink; echo r > README.homedir.md
)
PM="$SB/prev manifest.tsv"
{
  printf '# an older setup\n'
  printf 'link\t.zshrc\tzshrc\ncopy\t.gitconfig\tcopies/gitconfig\ncopy\t.config/fish\tcopies/fish\nlink\t.weirdrc\tweirdrc\n'
  printf 'link\t.ssh/id_ed25519\tssh/id\nlink\t~/work/tool.conf\twork/tool.conf\nlink\t.absent.conf\tabsent.conf\n'
  printf 'link\t.stilllink\tstilllink\nalias\t.codex/AGENTS.md\t../.claude/CLAUDE.md\nalias\t.gemini/GEMINI.md\t../.claude/CLAUDE.md\n'
  printf 'alias\t.other.md\t.claude/CLAUDE.md\nlink\tREADME.homedir.md\tREADME.homedir.md\nlink\tAGENTS.md\tAGENTS.md\nalias\tCLAUDE.md\tAGENTS.md\n'
  printf 'bogus\tline\n'
} > "$PM"
PS() { HOME="$HP" HOMEDIR_HOST=pia HOMEDIR_SHELL=zsh /bin/bash "$ENG" --store "$HP/Sync/homedir" "$@"; }
run PS scan --previous "$PM" --json; echo "$OUT" > "$SB/prev.json"
check "previous: exit 0, valid JSON" test $RC = 0 && json_ok "$SB/prev.json"
check "previous: top-level shape (file, rows, matched, missing)" jtrue "$SB/prev.json" 'd.previous.file === a[0] && d.previous.rows === 14 && d.previous.matched === 7 && JSON.stringify(d.previous.missing) === "[\".absent.conf\"]"' "$PM"
c() { echo 'd.candidates.filter(function(c){return c.path === "'"$1"'"})[0]'; }
check "previous: matched link" jtrue "$SB/prev.json" "$(c .zshrc).previous === 'link' && !('previous_why' in $(c .zshrc))"
check "previous: matched copy on a rewritten file (still decide)" jtrue "$SB/prev.json" "$(c .gitconfig).previous === 'copy' && $(c .gitconfig).decide === true && !$(c .gitconfig).previous_why"
check "previous: copy of a folder not allowed, says why" jtrue "$SB/prev.json" "$(c .config/fish).previous === 'copy' && /folder/.test($(c .config/fish).previous_why)"
check "previous: unknown dotfile matched" jtrue "$SB/prev.json" "$(c .weirdrc).previous === 'link' && $(c .weirdrc).group === 'Other'"
check "previous: private key link not allowed, flagged secret" jtrue "$SB/prev.json" "$(c .ssh/id_ed25519).previous === 'link' && $(c .ssh/id_ed25519).previous_why.length > 0 && $(c .ssh/id_ed25519).secret"
check "previous: unmatched existing path added in its own group (~/ prefix read)" jtrue "$SB/prev.json" "$(c work/tool.conf).group === 'From your previous setup' && $(c work/tool.conf).previous === 'link' && $(c work/tool.conf).modes.indexOf('link') >= 0 && $(c work/tool.conf).recommend === 'link'"
check "previous: a path that is still a symlink is skip-only, says why" jtrue "$SB/prev.json" "$(c .stilllink).previous === 'link' && $(c .stilllink).modes.join() === 'skip' && /symlink/.test($(c .stilllink).previous_why)"
check "previous: matched alias keeps alias_to" jtrue "$SB/prev.json" "$(c .codex/AGENTS.md).previous === 'alias' && $(c .codex/AGENTS.md).alias_to === '../.claude/CLAUDE.md' && !$(c .codex/AGENTS.md).previous_why"
check "previous: alias row for a missing path added anyway" jtrue "$SB/prev.json" "$(c .gemini/GEMINI.md).previous === 'alias' && $(c .gemini/GEMINI.md).alias_to === '../.claude/CLAUDE.md' && $(c .gemini/GEMINI.md).modes[0] === 'alias' && $(c .gemini/GEMINI.md).group === 'From your previous setup'"
check "previous: alias over a differing file not allowed, says why" jtrue "$SB/prev.json" "$(c .other.md).previous === 'alias' && /differs/.test($(c .other.md).previous_why)"
check "previous: the skill's own files are skipped" jtrue "$SB/prev.json" '!d.candidates.some(function(c){return c.previous && /^(README.homedir.md|AGENTS.md|CLAUDE.md)$/.test(c.path)}) && d.previous.missing.length === 1'
run PS scan --json; echo "$OUT" > "$SB/noprev.json"
check "previous: without --previous no previous fields" jtrue "$SB/noprev.json" '!("previous" in d) && !d.candidates.some(function(c){return "previous" in c})'
run PS scan --previous "$PM"; check "previous: text output summarises" has "Previous setup" && has "[before: link]"
run PS scan --previous "$PM" --html "$SB/prev.html"
grep -F '{"schema":1' "$SB/prev.html" > "$SB/prev-html.json"
check "previous: --html page data valid" test $RC = 0 && json_ok "$SB/prev-html.json"
run PS scan --previous "$SB/nope.tsv" --json; check "previous: unreadable file refused" refused "cannot read the previous manifest"

# ------------------------------------------------------ another bash --------
OTHER=$(type -ap bash 2>/dev/null | grep -v '^/bin/bash$' | head -n 1)
if [ -n "$OTHER" ]; then
  echo "== smoke pass with $OTHER ($("$OTHER" -c 'echo $BASH_VERSION'))"
  "$OTHER" "$ENG" scan --json > "$SB/scan5.json" 2>/dev/null
  check "other bash: scan JSON valid" json_ok "$SB/scan5.json"
  "$OTHER" "$STORE/_homedir/homedir" status --json > "$SB/status5.json" 2>/dev/null
  check "other bash: status JSON valid" json_ok "$SB/status5.json"
else
  echo "(no bash other than /bin/bash on the PATH; 3.2 only)"
fi

# --------------------------------------------------------------- wrap up ----
wait_sync 0; sleep 1
check "no stray temporary files in the store" test -z "$(find "$STORE" -name '.homedir-tmp.*' -o -name '.partial.*')"
check "real home untouched by the suite (HOME was the sandbox)" test "$HOME" = "$H"
echo
echo "$PASS passed, $FAIL failed, $SKIP skipped ($OS, bash $BASH_VERSION)"
[ $FAIL = 0 ]
