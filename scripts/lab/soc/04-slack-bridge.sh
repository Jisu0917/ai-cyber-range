#!/usr/bin/env bash
# [SOC / Slack 연동] Shuffle 승인 요청을 Slack 으로 보내고, Slack 에서의 승인/거부를 다시 Shuffle 로 전달한다.
# 폴링 방식(아웃바운드 전용)이라 실습망 격리를 유지한다. Slack 이 실습망으로 들어오지 않는다.
#
# 사용법:
#   sudo ./04-slack-bridge.sh test     # 토큰/채널 확인만 (아무것도 바꾸지 않음)
#   sudo ./04-slack-bridge.sh          # 루프 실행 (기본 10초 간격) - Ctrl+C 로 종료
#   sudo ./04-slack-bridge.sh once     # 한 번만 폴링하고 종료
#
# 처음 한 번, 호스트의 soc/secrets/ 에 아래 두 파일을 만들어 둔다 (git 에 올라가지 않음):
#   slack_bot_token   Slack 봇 토큰 (xoxb-...)  스코프: chat:write, reactions:read,
#                     channels:history, groups:history (채널 이름으로 지정 시 channels:read)
#   slack_channel     대상 채널. 채널 ID(C0123ABCD) 또는 이름(#soc-alerts). 봇을 채널에 초대할 것.
S=/vagrant/soc/secrets
B=/vagrant/scripts/guest/slack-soar-bridge.py
[ "$(id -u)" -eq 0 ] || { echo "sudo 로 실행하세요: sudo ./04-slack-bridge.sh"; exit 1; }
for f in slack_bot_token slack_channel; do
  if [ ! -s "$S/$f" ]; then
    echo "없음: $S/$f"
    echo "  호스트(Windows)의 soc/secrets/ 폴더에 $f 파일을 만들고 값을 한 줄로 넣으세요."
    echo "  (soc/secrets/ 는 git 에 올라가지 않습니다. 토큰을 커밋하지 마세요.)"
    exit 1
  fi
done
exec python3 "$B" "${1:-run}" "${2:-}"
