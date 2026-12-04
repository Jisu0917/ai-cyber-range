#!/usr/bin/env bash
# Approve ONE execution by id and abort every other WAITING execution (clears a messy queue).
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/soar-approve-one.sh <exec_id> [yes|no]'
S=/vagrant/scripts/guest/shuffle-soar.py
ID="${1:?exec id required}"; ANS="${2:-yes}"
echo "== answer $ANS: $ID"
python3 "$S" answer "$ID" "$ANS"
for other in $(python3 "$S" last 30 | awk '/status=WAITING/{print $2}'); do
  [ "$other" != "$ID" ] && python3 "$S" abort "$other" >/dev/null && echo "aborted $other"
done
sleep 40
python3 "$S" last 1
