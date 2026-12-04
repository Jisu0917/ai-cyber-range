#!/usr/bin/env bash
# Attacker (Kali): can we still reach the target? TCP 22 connect + ping, 5 s timeout each.
# Usage: vagrant ssh kali -c 'bash /vagrant/scripts/guest/reach-test.sh 192.168.3.31'
T="${1:-192.168.3.31}"
if timeout 5 bash -c "</dev/tcp/$T/22" 2>/dev/null; then echo "tcp/22 $T: OPEN"; else echo "tcp/22 $T: BLOCKED (no answer in 5s)"; fi
if ping -c 2 -W 2 "$T" >/dev/null 2>&1; then echo "ping $T: REPLY"; else echo "ping $T: NO REPLY"; fi
