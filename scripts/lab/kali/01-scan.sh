#!/usr/bin/env bash
# [Kali / 공격 1단계] 정찰: 타깃에서 열린 포트를 확인한다 (격리망 안에서만).
# 사용법: ./01-scan.sh [타깃IP]        예) ./01-scan.sh            (기본: 시나리오 A Rocky .31)
#                                          ./01-scan.sh 192.168.3.40  (시나리오 B Windows)
NET=$(ip -4 -o addr show | awk '{split($4,a,"/"); print a[1]}' | grep -E '\.20$' | head -1 | cut -d. -f1-3)
TARGET="${1:-${NET:-192.168.3}.31}"
case "$TARGET" in
  192.168.*|10.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*) ;;
  *) echo "거부: $TARGET 은(는) 실습망 사설 주소가 아닙니다" >&2; exit 1 ;;
esac
echo "## 정찰: $TARGET (자주 쓰는 포트 100개, 서비스 버전 확인)"
if command -v nmap >/dev/null 2>&1; then
  nmap -Pn -F -sV --version-light "$TARGET"
else
  for p in 22 80 135 139 443 445 3389; do
    timeout 2 bash -c "</dev/tcp/$TARGET/$p" 2>/dev/null && echo "tcp/$p open"
  done
fi
echo "## 다음 단계: 22(SSH)가 열려 있으면 ./02-attack-ssh.sh $TARGET , 445(SMB)면 ./02-attack-smb.sh $TARGET"
