#!/bin/zsh
set -euo pipefail

STORE="$HOME/Library/Caches/GeoServices/DirectReadConfigStore.plist"
CC=DeviceCountryCodeSourced.cc
mode=${1:-on}
[[ $mode == (on|off|--check) ]] || {
    print -u2 "usage: ${0:t} [on|off|--check]"
    exit 2
}

geo() {
    osascript -l JavaScript - "$1" <<'EOF'
function run(argv) {
    ObjC.import('Foundation')
    for (const n of ['GeoServices', 'NewsCore'])
        $.NSBundle.bundleWithPath(`/System/Library/PrivateFrameworks/${n}.framework`).load
    const config = $.NSClassFromString('GEOCountryConfiguration').sharedConfiguration
    if (argv[0] === 'refresh') {
        config.updateCountryConfiguration($())
        $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(4))
    }
    const ok = $.NSClassFromString('FCGeoUtilities').isRunningInSupportedRegion
    return `${config.countryCode.js} ${ok ? 'supported' : 'blocked'}`
}
EOF
}

locked() { [[ $(stat -f %Sf "$STORE" 2>/dev/null) == *uchg* ]] }

action=refresh
if [[ $mode == --check ]]; then
    action=read
elif locked; then
    chflags nouchg "$STORE"
fi

if [[ $mode == on ]]; then
    plutil -extract $CC raw -o /dev/null "$STORE" 2>/dev/null || geo refresh >/dev/null
    plutil -replace $CC -string US "$STORE"
    chflags uchg "$STORE"
fi

state=$(geo $action)
locked && print "Region: $state (locked)" || print "Region: $state (automatic)"
[[ $mode == on ]] || exit 0
[[ $state == "US supported" ]] || {
    print -u2 "The override did not hold. Undo with: ${0:t} off"
    exit 1
}
open -g -a News
