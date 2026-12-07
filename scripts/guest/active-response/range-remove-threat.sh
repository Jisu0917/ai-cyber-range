#!/bin/bash
# range-remove-threat - Wazuh Active Response: delete a malware file flagged by the VirusTotal
# workflow (Shuffle). Triggered via the Wazuh API /active-response endpoint with
#   {"command":"!range-remove-threat","alert":{"syscheck":{"path":"<file>"}}}
# execd invokes this with an "add" (or "delete") JSON on stdin and the file path under
# .parameters.alert.syscheck.path.
#
# This command reports NO dedup keys, so execd does not add it to the timeout list
# ("Active response won't be added to timeout list" in execd debug) - meaning every invocation
# runs the script fresh and is never suppressed as a duplicate. That is exactly what we want:
# each approved malware file gets removed, independently.
#
# DEPLOYMENT NAME: install on the agent as active-response/bin/range-remove-threat, and set the
# manager <command><executable> to the SAME bare name 'range-remove-threat'. execd resolves the
# binary differently per trigger path:
#   - API trigger (how this script is used - PUT /active-response !range-remove-threat): execd runs
#     active-response/bin/<command-name>, i.e. bin/range-remove-threat.
#   - AUTO trigger (analysisd rule match): at startup execd (ReadExecConfig) DISABLES any command
#     whose bin/<executable> (the ar.conf executable column) is absent ("Active response command
#     not present ... Not using it"), and otherwise runs bin/<executable>.
# Setting <executable> = the bare deployed filename makes both paths find this script. A mismatched
# name (e.g. a stray .sh) silently disables the command for the auto path. This repo source keeps
# the .sh suffix for readability; the deploy installs it WITHOUT the suffix.
#
# Safety: only deletes a regular file UNDER the configured dropzone prefix (no traversal), so a
# crafted alert cannot remove arbitrary paths. All actions log to active-responses.log.
set -u

LOG="/var/ossec/logs/active-responses.log"
ALLOW_PREFIX="/home/vagrant/Desktop/Shared/"
ts() { date '+%Y/%m/%d %H:%M:%S'; }

read -r INPUT

# command (add|delete) and target path, parsed from the JSON on stdin.
CMD="$(printf '%s' "$INPUT" | python3 -c 'import sys,json
try: print(json.load(sys.stdin).get("command",""))
except Exception: print("")' 2>/dev/null)"
FILE="$(printf '%s' "$INPUT" | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin)
    print((((d.get("parameters") or {}).get("alert") or {}).get("syscheck") or {}).get("path",""))
except Exception: print("")' 2>/dev/null)"

# delete phase (only reached if a timeout is ever configured): nothing to undo for a removal.
if [ "$CMD" = "delete" ]; then
    exit 0
fi

if [ -z "$FILE" ]; then
    echo "$(ts) range-remove-threat: no syscheck.path in alert, nothing to do" >> "$LOG"
    exit 0
fi

# Guard: under the allowed dropzone prefix, no traversal, regular file.
case "$FILE" in
    *..*) echo "$(ts) range-remove-threat: refusing path with '..': $FILE" >> "$LOG"; exit 1;;
    "$ALLOW_PREFIX"*) : ;;
    *) echo "$(ts) range-remove-threat: refusing path outside $ALLOW_PREFIX: $FILE" >> "$LOG"; exit 1;;
esac

if [ -f "$FILE" ]; then
    if rm -f -- "$FILE"; then
        echo "$(ts) range-remove-threat: removed malware file $FILE" >> "$LOG"
    else
        echo "$(ts) range-remove-threat: FAILED to remove $FILE" >> "$LOG"
        exit 1
    fi
else
    echo "$(ts) range-remove-threat: $FILE already gone" >> "$LOG"
fi
exit 0
