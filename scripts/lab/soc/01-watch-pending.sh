#!/usr/bin/env bash
# [SOC / 방어 1단계] 승인 대기 중인 건과 AI 보고서를 본다 (차단은 하지 않는다).
# 사용법: sudo ./01-watch-pending.sh
# 공격이 탐지되면 Wazuh → Shuffle → ML(AI) 보고서 → "승인 대기" 가 생긴다. 그것을 보여 준다.
S=/vagrant/scripts/guest/shuffle-soar.py
[ "$(id -u)" -eq 0 ] || { echo "sudo 로 실행하세요: sudo ./01-watch-pending.sh"; exit 1; }
echo "## 승인 대기 중인 실행과 AI 보고서"
python3 "$S" pending
echo
echo "## 대기 건이 아직 없으면: Kali에서 공격을 먼저 실행하고 20~60초 뒤 다시 실행하세요."
echo "## 승인/거부:  sudo ./02-approve.sh yes   또는   sudo ./02-approve.sh no"
