#!/usr/bin/env bash
# [SOC / 방어 3단계] 방금 결정의 결과(마지막 워크플로 실행 단계)를 본다.
# 사용법: sudo ./03-show-block.sh
# 리눅스 타깃은 firewalld-drop, Windows 타깃은 netsh 로 공격자 IP가 막혔는지 단계별로 보여 준다.
S=/vagrant/scripts/guest/shuffle-soar.py
[ "$(id -u)" -eq 0 ] || { echo "sudo 로 실행하세요: sudo ./03-show-block.sh"; exit 1; }
echo "## 마지막 실행의 각 단계 상태 (ml_report → approval → wazuh_auth → wazuh_block*)"
python3 "$S" last 1
echo
echo "## 타깃 쪽에서 실제 차단 규칙을 확인하려면 (시나리오 A, Rocky):"
echo "   호스트에서:  vagrant ssh rocky -c 'sudo bash /tmp/check-block.sh'"
echo "## 공격자(Kali)에서 재확인:  ~/lab/03-reach-test.sh  -> BLOCKED 가 나와야 한다"
