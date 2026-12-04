#!/usr/bin/env bash
# Target (Rocky): show what Active Response did. Optional 'unblock <ip>' removes the rule.
# Usage: vagrant upload scripts/guest/check-block.sh /tmp/check-block.sh rocky
#        vagrant ssh rocky -c 'sudo bash /tmp/check-block.sh'            (show)
#        vagrant ssh rocky -c 'sudo bash /tmp/check-block.sh unblock 192.168.3.20'
if [ "$1" = "unblock" ] && [ -n "$2" ]; then
  firewall-cmd --remove-rich-rule="rule family=\"ipv4\" source address=\"$2\" drop" && echo "removed rule for $2"
fi
echo "== firewalld rich rules (runtime)"
firewall-cmd --list-rich-rules
echo "== active-responses.log (last 5)"
tail -5 /var/ossec/logs/active-responses.log 2>/dev/null || echo "(none)"
