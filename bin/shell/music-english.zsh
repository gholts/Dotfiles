#!/bin/zsh
set -euo pipefail
setopt extended_glob

DB="$HOME/Library/Accounts/Accounts4.sqlite"
BAGS="$HOME/Library/Application Support/com.apple.iTunesCloud/URLBags"
WIPE=("${HOME:?}/Library/Caches/"{com.apple.Music,SiriEntityCache})
STALE='143441-([02-9]|[1-9][0-9]+),[0-9]+|[?&]l=([a-df-z][a-z]|e[a-mo-z])([-_&"0-9]|$)'
ACTIVE=AccountsNotificationPlugin.ActiveStorefrontIdentifier
mode=${1:-fix}
[[ $mode == (fix|--check) ]] || {
    print -u2 "usage: ${0:t} [--check]"
    exit 2
}

sqlite3 -readonly "$DB" 'select 1' >/dev/null 2>&1 || {
    print -u2 "Cannot read $DB. Give your terminal app Full Disk Access."
    exit 1
}

core() {
    python3 -I - "$DB" "$1" <<'EOF'
import plistlib, re, sqlite3, sys
db, action = sys.argv[1:]
SQL = ("select p.Z_PK, p.ZVALUE from ZACCOUNTPROPERTY p join ZACCOUNT a on p.ZOWNER = a.Z_PK "
       "join ZACCOUNTTYPE t on a.ZACCOUNTTYPE = t.Z_PK "
       "where t.ZIDENTIFIER in ('com.apple.account.iTunesStore', 'com.apple.account.iTunesStore.sandbox') "
       "and p.ZKEY = 'storefrontID'")

def decode(blob):
    o = plistlib.loads(blob)
    root = o['$objects'][o['$top']['root'].data]
    keys, vals = ([o['$objects'][u.data] for u in root[k]] for k in ('NS.keys', 'NS.objects'))
    return o, root, dict(zip(keys, vals))

def english(value):
    return re.sub(r'\A143441-\d+,(\d+)\Z', r'143441-1,\1', value) if isinstance(value, str) else value

def plan(blob):
    o, root, old = decode(blob)
    new = {k: english(v) for k, v in old.items()}
    for i, k in enumerate(old):
        if new[k] != old[k]:
            o['$objects'].append(new[k])
            root['NS.objects'][i] = plistlib.UID(len(o['$objects']) - 1)
    summary = ', '.join(f'{k.rsplit(".", 1)[-1]} {v}' + (f' -> {new[k]}' if new[k] != v else '') for k, v in old.items())
    out = plistlib.dumps(o, fmt=plistlib.FMT_BINARY)
    if decode(out)[2] != new:
        raise SystemExit('refusing: re-encoded record differs beyond the language entries')
    return summary, out if new != old else None

con = sqlite3.connect(db, timeout=10)
rows = con.execute(SQL).fetchall()
if not rows:
    raise SystemExit('no iTunes Store account found')
changes = []
for pk, blob in rows:
    summary, out = plan(blob)
    print(f'account record {pk}: {summary}')
    if out:
        changes.append((out, pk, blob))
if not changes:
    sys.exit()
if action == 'check':
    sys.exit(3)
with con:
    for change in changes:
        if con.execute('update ZACCOUNTPROPERTY set ZVALUE = ?, Z_OPT = Z_OPT + 1 where Z_PK = ? and ZVALUE = ?', change).rowcount != 1:
            raise SystemExit('record changed while writing; nothing was saved')
ok = con.execute('pragma quick_check').fetchone()[0]
if ok != 'ok':
    raise SystemExit(f'database check failed: {ok}')
EOF
}

state=0
core check || state=$?
(( state == 0 || state == 3 )) || exit $state
active=$(defaults read com.apple.itunesstored $ACTIVE 2>/dev/null || true)
english=${active/#143441-<->,/143441-1,}
[[ $active == $english ]] || print "active store: $active -> $english"
[[ $state == 0 && $active == $english ]] && print "Store language is already English."

roots=(~/Library/Caches/{com.apple.*,SiriEntityCache}(N/) ~/Library/Containers/com.apple.*/Data/Library/Caches(N/))
stale=(${(fou)"$(find $roots -type f ! -name 'storeSystem.db*' -print0 2>/dev/null |
    LC_ALL=C xargs -0 -P 8 -n 200 grep -lE --line-buffered -- "$STALE" 2>/dev/null |
    while IFS= read -r f; do
        d=${${f:h}%/fsCachedData}
        [[ -e $d/Cache.db || -d $d/fsCachedData ]] && print -r -- $d || print -r -- ${f%-(wal|shm|journal)}
    done || true)"} "$BAGS"/*/*-143441-(<2->|0),<->-*.plist(N))
if [[ $mode == --check ]]; then
    print "Cached items with non-English store data: ${#stale}"
    (( $#stale )) && print -l -- "  "${^stale}
    exit 0
fi

for app in Music Podcasts; do
    pgrep -xq $app || continue
    osascript -e "tell application \"$app\" to quit" >/dev/null 2>&1 || true
    for _ in {1..20}; do
        pgrep -xq $app || continue 2
        sleep 0.5
    done
    print -u2 "$app did not quit; quit it and run again."
    exit 1
done

daemons=(accountsd amsaccountsd commerce itunescloudd AMPLibraryAgent AMPArtworkAgent jetpackassetd amsengagementd shazameventsd)
backup=""
if (( state == 3 )); then
    backup="$HOME/Library/Application Support/music-english/$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$backup"
    sqlite3 -readonly "$DB" ".backup '$backup/Accounts4.sqlite'"
    defaults export com.apple.itunesstored "$backup/com.apple.itunesstored.plist"
    print "Backup: $backup"
    killall $daemons 2>/dev/null || true
    core write
fi

[[ $active == $english ]] || defaults write com.apple.itunesstored $ACTIVE -string "$english"
killall $daemons 2>/dev/null || true
for f in $stale; do
    [[ -d $f ]] && rm -rf -- $f/{fsCachedData,Cache.db*}(N) || rm -f -- $f{,-wal,-shm,-journal}
done
rm -rf -- ${^WIPE}/*(DN)
print "Cleared ${#stale} cached items with non-English store data, plus Music's caches."

sleep 1
core check >/dev/null 2>&1 || {
    print -u2 "Verification failed.${backup:+ Restore with: sqlite3 '$DB' \".restore '$backup/Accounts4.sqlite'\"}"
    exit 1
}

open -g -a Music
sleep 5
if osascript -e 'tell application "System Events" to tell process "Music" to click menu item "Update Cloud Library" of menu "Library" of menu item "Library" of menu "File" of menu bar 1' >/dev/null 2>&1; then
    print "Done. Music is updating its cloud library; playlist names switch to English when it finishes."
else
    print "Done. In Music choose File > Library > Update Cloud Library to refresh playlist names."
fi
