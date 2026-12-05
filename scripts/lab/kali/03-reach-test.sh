#!/usr/bin/env bash
# [Kali / 공격 3단계] 차단됐는지 확인: 타깃 포트에 TCP 연결 + ping.
# 사용법: ./03-reach-test.sh [타깃IP] [포트]
#   시나리오 A: ./03-reach-test.sh            (기본: <실습망>.31 포트 22)
#   시나리오 B: ./03-reach-test.sh 192.168.3.40 445
# SOC에서 승인하기 전에는 OPEN, 승인(차단) 후에는 BLOCKED 가 나와야 한다.
NET=$(ip -4 -o addr show | awk '{split($4,a,"/"); print a[1]}' | grep -E '\.20$' | head -1 | cut -d. -f1-3)
TARGET="${1:-${NET:-192.168.3}.31}"
exec bash /vagrant/scripts/guest/reach-test.sh "$TARGET" "${2:-22}"
