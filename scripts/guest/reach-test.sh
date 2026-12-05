#!/usr/bin/env bash
# Attacker (Kali): can we still reach the target? TCP connect (port arg) + ping, 5 s timeout each.
# Usage: vagrant ssh kali -c 'bash /vagrant/scripts/guest/reach-test.sh 192.168.3.31 [port]'
#   Linux target (Rocky):  reach-test.sh 192.168.3.31 22
#   Windows target (win):  reach-test.sh 192.168.3.40 445
# Lab subnet differs per laptop: derive it from Kali's own lab-net interface (the .20 address).
NET="$(ip -4 -o addr show 2>/dev/null | awk '{split($4,a,"/"); print a[1]}' | grep -E '\.20$' | head -1 | cut -d. -f1-3)"
T="${1:-${NET:-192.168.3}.31}"; PORT="${2:-22}"
if timeout 5 bash -c "</dev/tcp/$T/$PORT" 2>/dev/null; then echo "tcp/$PORT $T: OPEN"; else echo "tcp/$PORT $T: BLOCKED (no answer in 5s)"; fi
if ping -c 2 -W 2 "$T" >/dev/null 2>&1; then echo "ping $T: REPLY"; else echo "ping $T: NO REPLY"; fi
