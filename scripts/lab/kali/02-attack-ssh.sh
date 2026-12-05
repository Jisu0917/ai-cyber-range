#!/usr/bin/env bash
# [Kali / 공격 2단계 - 시나리오 A] SSH 무차별 대입 (Rocky 타깃). 격리망 안에서만.
# 사용법: ./02-attack-ssh.sh [타깃IP]     (기본: <실습망>.31)
# 끝나면 SOC 화면에서 경보 → AI 보고서 → 승인 요청이 생긴다.
NET=$(ip -4 -o addr show | awk '{split($4,a,"/"); print a[1]}' | grep -E '\.20$' | head -1 | cut -d. -f1-3)
TARGET="${1:-${NET:-192.168.3}.31}"
echo "## [시나리오 A] SSH 무차별 대입 → $TARGET"
exec bash /vagrant/scripts/guest/attack-ssh-bruteforce.sh "$TARGET"
