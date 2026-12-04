#!/usr/bin/env bash
# SOC: wait for an approval request from a real Wazuh alert, show the ML report, then answer.
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/soar-approve.sh [yes|no] [wait_s]'
# Approves (or rejects) the NEWEST waiting execution only; older duplicates of the same attack
# are aborted so the queue is left clean.
ANS="${1:-yes}"; WAIT="${2:-240}"
S=/vagrant/scripts/guest/shuffle-soar.py
for i in $(seq 1 $((WAIT/10))); do
  if python3 $S pending | grep -q '^execution'; then break; fi
  sleep 10
done
python3 $S pending
mapfile -t IDS < <(python3 $S pending | awk '/^execution/{print $2}')
[ ${#IDS[@]} -eq 0 ] && { echo "no approval request within ${WAIT}s"; exit 1; }
NEWEST=$(python3 $S last 20 | awk '/status=WAITING/{print $2; exit}')
echo "== waiting: ${#IDS[@]}  newest: $NEWEST  answer: $ANS"
python3 $S answer "$NEWEST" "$ANS"
for id in "${IDS[@]}"; do [ "$id" != "$NEWEST" ] && python3 $S abort "$id" >/dev/null && echo "aborted duplicate $id"; done
sleep 40
python3 $S last 1
