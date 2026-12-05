#!/usr/bin/env bash
# [타깃] 이 시스템에서 Active Response 가 만든 차단 규칙을 보여 준다 (Rocky=firewalld).
# 사용법: sudo ./show-block.sh
[ "$(id -u)" -eq 0 ] || { echo "sudo 로 실행하세요: sudo ./show-block.sh"; exit 1; }
echo "== firewalld 차단(rich) 규칙"
if command -v firewall-cmd >/dev/null 2>&1; then
  firewall-cmd --list-rich-rules 2>/dev/null || echo "(firewalld 미실행)"
else
  echo "(이 타깃에는 firewalld 가 없습니다)"
fi
echo "== active-responses.log (최근 5줄)"
tail -5 /var/ossec/logs/active-responses.log 2>/dev/null || echo "(없음)"
