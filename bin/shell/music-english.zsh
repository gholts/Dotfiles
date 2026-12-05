#!/bin/zsh
set -euo pipefail
setopt extended_glob

DB="$HOME/Library/Accounts/Accounts4.sqlite"
BAGS="$HOME/Library/Application Support/com.apple.iTunesCloud/URLBags"
WIPE=("${HOME:?}/Library/Caches/com.apple.Music" "${HOME:?}/Library/Caches/SiriEntityCache")
STALE='143441-([02-9]|[1-9][0-9]+),[0-9]+|[?&]l=([a-df-z][a-z]|e[a-mo-z])([-_&"]|$)'
mode=${1:-fix}
[[ $mode == fix || $mode == --check ]] || {
    print -u2 "usage: ${0:t} [--check]"
    exit 2
}

if ! sqlite3 -readonly "$DB" 'select 1' >/dev/null 2>&1; then
    print -u2 "Cannot read $DB. Give your terminal app Full Disk Access."
    exit 1
fi

core() {
    python3 -I - "$DB" "$@" <<'EOF'
import plistlib, re, sqlite3, sys
db, action = sys.argv[1], sys.argv[2]
SQL = ("select p.Z_PK, p.ZVALUE from ZACCOUNTPROPERTY p join ZACCOUNT a on p.ZOWNER = a.Z_PK "
       "join ZACCOUNTTYPE t on a.ZACCOUNTTYPE = t.Z_PK "
       "where t.ZIDENTIFIER in ('com.apple.account.iTunesStore', 'com.apple.account.iTunesStore.sandbox') "
       "and p.ZKEY = 'storefrontID'")

def decode(blob):
    o = plistlib.loads(blob)
    objs = o['$objects']
    root = objs[o['$top']['root'].data]
    keys = [objs[u.data] for u in root['NS.keys']]
    vals = [objs[u.data] for u in root['NS.objects']]
    return o, root, dict(zip(keys, vals))

def english(value):
    m = re.fullmatch(r'(143441)-(\d+),(\d+)', value if isinstance(value, str) else '')
    return f'{m[1]}-1,{m[3]}' if m and m[2] != '1' else None

def plan(blob):
    o, root, d = decode(blob)
    keys = [o['$objects'][u.data] for u in root['NS.keys']]
    expect = dict(d)
    for i, k in enumerate(keys):
        new = english(d[k])
        if new:
            o['$objects'].append(new)
            root['NS.objects'][i] = plistlib.UID(len(o['$objects']) - 1)
            expect[k] = new
    summary = ', '.join(f'{k.rsplit(".", 1)[-1]} {d[k]}' + (f' -> {expect[k]}' if expect[k] != d[k] else '') for k in keys)
    if expect == d:
        return summary, None
    out = plistlib.dumps(o, fmt=plistlib.FMT_BINARY)
    if decode(out)[2] != expect:
        raise SystemExit('refusing: re-encoded record differs beyond the language entries')
    return summary, out

con = sqlite3.connect(db, timeout=10)
rows = con.execute(SQL).fetchall()
if not rows:
    raise SystemExit('no iTunes Store account found')
changes = []
for pk, blob in rows:
    summary, out = plan(blob)
    print(f'account record {pk}: {summary}')
    if out:
        changes.append((pk, blob, out))
if action == 'check':
    sys.exit(0 if not changes else 3)
if action == 'write':
    if not changes:
        sys.exit(0)
    with con:
        for pk, old, new in changes:
            n = con.execute('update ZACCOUNTPROPERTY set ZVALUE = ?, Z_OPT = Z_OPT + 1 where Z_PK = ? and ZVALUE = ?',
                            (new, pk, old)).rowcount
            if n != 1:
                raise SystemExit('record changed while writing; nothing was saved')
    ok = con.execute('pragma quick_check').fetchone()[0]
    if ok != 'ok':
        raise SystemExit(f'database check failed: {ok}')
EOF
}

stale_caches() {
    local -a roots
    local -U found
    local f d
    roots=(~/Library/Caches/com.apple.*(N/) ~/Library/Caches/SiriEntityCache(N/) ~/Library/Containers/com.apple.*/Data/Library/Caches(N/))
    { grep -rlE -- "$STALE" $roots 2>/dev/null || true; } | while IFS= read -r f; do
        d=${f:h}
        [[ ${d:t} == fsCachedData ]] && d=${d:h}
        if [[ -e $d/Cache.db || -d $d/fsCachedData ]]; then
            print -r -- $d
        else
            print -r -- ${f%-(wal|shm|journal)}
        fi
    done | sort -u
}

clear_stale() {
    local p=$1
    if [[ -d $p ]]; then
        [[ -d $p/fsCachedData ]] && find "$p/fsCachedData" -mindepth 1 -delete
        rm -f -- "$p"/Cache.db(N) "$p"/Cache.db-wal(N) "$p"/Cache.db-shm(N)
    else
        rm -f -- "$p" "$p"-wal(N) "$p"-shm(N) "$p"-journal(N)
    fi
}

set +e
core check
state=$?
set -e
[[ $state == 0 || $state == 3 ]] || exit $state
[[ $state == 0 ]] && print "Store language is already English."

stale=("${(@f)$(stale_caches)}")
stale=(${stale:#})
if [[ $mode == --check ]]; then
    print "Cached items with non-English store data: ${#stale}"
    print -l -- "  "${^stale}
    exit 0
fi

for app in Music Podcasts; do
    if pgrep -xq $app; then
        osascript -e "tell application \"$app\" to quit" >/dev/null 2>&1 || true
        for _ in {1..20}; do
            pgrep -xq $app || break
            sleep 0.5
        done
        pgrep -xq $app && {
            print -u2 "$app did not quit; quit it and run again."
            exit 1
        }
    fi
done

daemons=(accountsd amsaccountsd commerce itunescloudd AMPLibraryAgent AMPArtworkAgent jetpackassetd amsengagementd shazameventsd)
backup=""

if [[ $state == 3 ]]; then
    backup="$HOME/Library/Application Support/music-english/$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$backup"
    sqlite3 -readonly "$DB" ".backup '$backup/Accounts4.sqlite'"
    defaults export com.apple.itunesstored "$backup/com.apple.itunesstored.plist"
    print "Backup: $backup"

    killall $daemons 2>/dev/null || true
    core write
fi

sf=$(defaults read com.apple.itunesstored AccountsNotificationPlugin.ActiveStorefrontIdentifier 2>/dev/null || true)
if [[ $sf == (#b)143441-(<->),(<->) && $match[1] != 1 ]]; then
    defaults write com.apple.itunesstored AccountsNotificationPlugin.ActiveStorefrontIdentifier -string "143441-1,$match[2]"
fi
rm -f -- "$BAGS"/*/*-143441-(<2->|0),<->-*.plist(N)

killall $daemons 2>/dev/null || true
for d in $stale; do clear_stale "$d"; done
for d in $WIPE; do [[ -d $d ]] && find "$d" -mindepth 1 -delete; done
print "Cleared ${#stale} cached items with non-English store data, plus Music's caches."

sleep 1
if ! core check >/dev/null 2>&1; then
    [[ -n $backup ]] && print -u2 "Verification failed. Restore with: sqlite3 '$DB' \".restore '$backup/Accounts4.sqlite'\"" || print -u2 "Verification failed."
    exit 1
fi

open -g -a Music
for _ in {1..30}; do
    pgrep -xq Music && break
    sleep 0.5
done
sleep 5
if osascript -e 'tell application "System Events" to tell process "Music" to click menu item "Update Cloud Library" of menu "Library" of menu item "Library" of menu "File" of menu bar 1' >/dev/null 2>&1; then
    print "Done. Music is updating its cloud library; playlist names switch to English when it finishes."
else
    print "Done. In Music choose File > Library > Update Cloud Library to refresh playlist names."
fi
