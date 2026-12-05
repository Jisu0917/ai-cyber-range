#!/usr/bin/env bash
# [SOC / 방어 2단계] AI 보고서를 보고 사람이 결정한다: 승인(yes)=차단, 거부(no)=차단 안 함.
# 사용법: sudo ./02-approve.sh yes [대기초]     또는     sudo ./02-approve.sh no
#   차단은 "사람이 승인한 뒤에만" 실행된다. AI는 권고만 한다.
[ "$(id -u)" -eq 0 ] || { echo "sudo 로 실행하세요: sudo ./02-approve.sh yes"; exit 1; }
ANS="${1:-yes}"
case "$ANS" in yes|no) ;; *) echo "yes 또는 no 만 가능합니다 (받은 값: $ANS)"; exit 1 ;; esac
echo "## 결정: $ANS  (yes=공격자 IP 차단, no=차단 안 함)"
exec bash /vagrant/scripts/guest/soar-approve.sh "$ANS" "${2:-240}"
