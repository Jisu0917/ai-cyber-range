#!/usr/bin/env bash
# Answer "no" to a waiting execution and show that the block steps did not run.
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/test-soar-reject.sh <exec_id> [stuck_exec_to_abort]'
S=/vagrant/scripts/guest/shuffle-soar.py
python3 $S pending
echo "== answer no: $1"
python3 $S answer "$1" no
[ -n "$2" ] && { echo "== abort $2"; python3 $S abort "$2"; }
sleep 30
python3 $S last 3
