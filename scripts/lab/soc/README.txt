============================================================
 AI Cyber Range - 방어/관제 VM (SOC, Ubuntu)   [학생용]
============================================================
여기는 보안관제(Blue Team) 자리다. 공격이 탐지되면 AI가 보고서를 만들고,
차단 여부는 "사람(너)"이 결정한다. AI는 권고만 하고 자동 차단은 하지 않는다.

터미널 여는 법:
  - 바탕화면의 "Lab Terminal" 아이콘을 더블클릭 (자동으로 ~/lab 폴더에서 열림)
  - 또는 터미널을 열고:  cd ~/lab
  방어 스크립트는 관리자 권한이 필요하므로 'sudo' 를 붙인다 (비밀번호: vagrant).

----- 방어 순서 (Kali에서 공격을 실행한 뒤) -----

    sudo ./01-watch-pending.sh    # 1) 승인 대기 건 + AI 보고서 보기
    sudo ./02-approve.sh yes      # 2) 승인 → 공격자 IP 차단  (거부는 ./02-approve.sh no)
    sudo ./03-show-block.sh       # 3) 차단 결과(단계별 상태) 확인

----- 웹 UI (GUI) -----
  Wazuh 대시보드 : https://<실습망>.10         (경보 확인)
  Shuffle 승인 UI: https://<실습망>.10:3443     (CLI 대신 웹에서 승인해도 된다)
  계정은 호스트의 soc\secrets\ACCESS-*.txt 에 있다. 자체서명 인증서라 브라우저 경고는 예외 처리.

----- (선택) Slack 으로 알림/승인 -----
  sudo ./04-slack-bridge.sh test     # Slack 토큰/채널 확인
  sudo ./04-slack-bridge.sh          # 루프 실행: 승인 요청을 Slack 으로 알리고 ✅/❌ 로 승인/거부
  설정 방법(토큰 발급·스코프)은 docs/11-slack-approval.md 참고. (soc\secrets 는 git 제외)

* 차단 해제(실습 반복 시) 는 Rocky(타깃) 창의 터미널에서:
  sudo firewall-cmd --reload     # Active Response가 건 임시 차단 규칙을 한 번에 제거(서브넷 무관)
  # 특정 IP만 풀려면 (공격자 = Kali = <실습망>.20):
  #   sudo firewall-cmd --remove-rich-rule='rule family="ipv4" source address="192.168.79.20" drop'
