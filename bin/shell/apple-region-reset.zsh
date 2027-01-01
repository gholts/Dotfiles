#!/bin/zsh
set -euo pipefail

mode=${1:-fix}
[[ $mode == (fix|--check) ]] || {
    print -u2 "usage: ${0:t} [--check]"
    exit 2
}

L="${HOME:?}/Library"
HELP=("$L/Caches/com.apple.helpd" "$L/Containers/com.apple.helpviewer/Data/Library/Caches/com.apple.helpviewer")
WEATHER=("$L/Containers/com.apple.weather/Data/Library/Caches/"{com.apple.weather,MapOverlays})
PLACES="$L/Containers/com.apple.geod/Data/Library/Caches/com.apple.geod/Vault/PDPlaceCache.db"
GUIDES=(com.apple.helpd com.apple.helpviewer com.apple.tipsd com.apple.tips.Widget)
NEWS="${0:A:h}/news-region.zsh"

stale() { (( $# > 1 )) && grep -rqaE -- "$1" ${@:2} 2>/dev/null }

stores=()
for db in "$L"/Caches/com.apple.*/Cache.db(N) "$L"/Containers/com.apple.*/Data/Library/Caches/*/Cache.db(N); do
    [[ $db != */com.apple.help* ]] && sqlite3 -readonly "$db" 'select request_key from cfurl_cache_response' 2>/dev/null |
        grep -E 'storefront=1434(63|65|70)|/(cn|hk|tw)/|[?&](l|lang|language|locale)=zh' >/dev/null && stores+=("${db:h}")
done

typeset -A found=(Help 0 Maps 0 Store $#stores Weather 0)
stale 'locale=zh' $HELP && found[Help]=1
for d in $GUIDES; do
    [[ $(defaults read $d AppleLanguages 2>/dev/null) == $'(\n)' ]] || found[Help]=1
done
stale 'zh[-_](Hans|CN)|autonavi' "$PLACES"*(N) && found[Maps]=1
stale 'country=CN' $WEATHER && found[Weather]=1

country=$(python3 -I - 2>/dev/null <<'EOF' || print unknown
import plistlib
d = plistlib.load(open('/private/var/db/eligibilityd/eligibility_inputs.plist', 'rb'))
get = lambda uid: d['$objects'][uid.data]
root = get(d['$top']['root'])
i = [get(k) for k in root['NS.keys']].index('OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION')
print(','.join(map(get, get(get(root['NS.objects'][i])['countryCodes'])['NS.objects'])))
EOF
)
print "Location: $country"
[[ -x $NEWS ]] && "$NEWS" --check
for k in ${(ok)found}; do
    (( found[$k] )) && print "$k: needs reset" || print "$k: clean"
done
[[ $mode == --check ]] && exit

for app in Weather Maps Podcasts Tips; do
    pgrep -xq $app && {
        print -u2 "Quit $app and run again."
        exit 1
    }
done

if (( found[Help] )); then
    for d in $GUIDES; do defaults write $d AppleLanguages -array; done
    killall helpd tipsd HelpViewer 2>/dev/null || true
    rm -rf -- ${^HELP}/*(DN)
fi
if (( found[Maps] )); then
    killall com.apple.geod 2>/dev/null || true
    rm -f -- "$PLACES"*(N)
fi
if (( found[Store] )); then
    for pid in $(lsof -t -- ${^stores}/Cache.db 2>/dev/null); do
        [[ $(ps -o comm= -p $pid) == */Applications/* ]] || kill $pid 2>/dev/null || true
    done
    rm -rf -- ${^stores}/{fsCachedData,Cache.db*}(N)
fi
if (( found[Weather] )); then
    killall weatherd 2>/dev/null || true
    rm -rf -- ${^WEATHER}/*(DN)
fi
print "Cleared."
[[ $country != *CN* ]] || print "You are still located in China, so Weather and Maps will refill. Run again after you leave."
