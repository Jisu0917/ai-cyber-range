#!/bin/bash
# range-clamscan - Wazuh LOCAL Active Response: scan a new dropzone file with ClamAV using the
# lab signature DB, and log the verdict to /var/log/range-clamav.log. The agent forwards that
# log (localfile) so the manager raises rule 100220 ("ClamAV: local signature match").
#
# This is the LOCAL, CONTENT-signature detection axis that runs in PARALLEL with the VirusTotal
# hash-reputation path - both are driven off the same FIM alert (rule 100210). It is DETECTION
# ONLY: it never deletes the file. Removal stays in the human-approved VirusTotal path
# (range-remove-threat), so the approval demo is not pre-empted.
#
# DEPLOYMENT NAME: install on the agent as active-response/bin/range-clamscan, and set the manager
# <command><executable> to the SAME bare name 'range-clamscan'. This command fires on the AUTO path
# (analysisd matches rule 100210 -> execd runs it on the agent with the FIM alert JSON on stdin).
# On the auto path execd reads ar.conf at startup and DISABLES any command whose bin/<executable>
# is absent ("Active response command not present ... Not using it"); so bin/range-clamscan and the
# <executable> column MUST both be this bare name, or the scan never runs.
set -u

LOG=/var/log/range-clamav.log
DB=/var/lib/clamav-range
ALLOW_PREFIX="/home/vagrant/Desktop/Shared/"
ts() { date '+%Y/%m/%d %H:%M:%S'; }

read -r INPUT

CMD="$(printf '%s' "$INPUT" | python3 -c 'import sys,json
try: print(json.load(sys.stdin).get("command",""))
except Exception: print("")' 2>/dev/null)"
FILE="$(printf '%s' "$INPUT" | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin)
    print((((d.get("parameters") or {}).get("alert") or {}).get("syscheck") or {}).get("path",""))
except Exception: print("")' 2>/dev/null)"

# delete phase (only if a timeout were ever configured): nothing to undo for a scan.
[ "$CMD" = "delete" ] && exit 0
[ -z "$FILE" ] && exit 0

# Guard: only scan under the dropzone prefix, no traversal.
case "$FILE" in
    *..*) exit 1;;
    "$ALLOW_PREFIX"*) : ;;
    *) exit 1;;
esac
[ -f "$FILE" ] || exit 0

if [ ! -x /usr/bin/clamscan ]; then
    echo "$(ts) range-clamav: result=\"ERROR\" signature=\"clamscan-missing\" file=\"$FILE\"" >> "$LOG"
    exit 0
fi

# Scan with the lab DB only (tiny, low-memory, offline). clamscan prints "<file>: <sig> FOUND".
OUT="$(clamscan --no-summary --infected --database="$DB" -- "$FILE" 2>/dev/null)"
if printf '%s' "$OUT" | grep -q ' FOUND$'; then
    SIG="$(printf '%s' "$OUT" | sed -n 's/.*: \(.*\) FOUND$/\1/p' | head -1)"
    [ -z "$SIG" ] && SIG="unknown"
    echo "$(ts) range-clamav: result=\"FOUND\" signature=\"$SIG\" file=\"$FILE\"" >> "$LOG"
else
    echo "$(ts) range-clamav: result=\"CLEAN\" signature=\"-\" file=\"$FILE\"" >> "$LOG"
fi
exit 0
