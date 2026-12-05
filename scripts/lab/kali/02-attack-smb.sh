#!/usr/bin/env bash
# [Kali / 공격 2단계 - 시나리오 B] SMB 무차별 대입 (Windows 타깃). 격리망 안에서만.
# 사용법: ./02-attack-smb.sh [타깃IP]     (기본: <실습망>.40)
NET=$(ip -4 -o addr show | awk '{split($4,a,"/"); print a[1]}' | grep -E '\.20$' | head -1 | cut -d. -f1-3)
TARGET="${1:-${NET:-192.168.3}.40}"
case "$TARGET" in
  192.168.*|10.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*) ;;
  *) echo "거부: $TARGET 은(는) 실습망 사설 주소가 아닙니다" >&2; exit 1 ;;
esac
echo "## [시나리오 B] SMB 무차별 대입 → $TARGET"
exec bash /vagrant/scripts/guest/attack-smb-bruteforce.sh "$TARGET"
