# 11. Slack 승인 연동 (알림 + 승인, 폴링 방식)

Shuffle 승인 요청(사람이 차단 여부를 결정하는 단계)을 **Slack 으로 알림**하고, Slack 에서의
**승인/거부를 다시 Shuffle 로 전달**한다. 실습망(host-only, 192.168.79.0/24)은 외부에서
들어올 수 없으므로 Slack 의 인터랙티브 버튼 콜백은 쓸 수 없다. 대신 SOC 가 slack.com 으로
**아웃바운드 폴링**만 한다 — 격리를 깨지 않는다.

```
Wazuh 경보 → Shuffle(승인 대기) → [bridge] chat.postMessage → Slack 채널
분석가가 Slack 에서 반응/답글 → [bridge] 폴링으로 읽음 → Shuffle answer(yes/no) → Active Response
```

관련: 수동 CLI 승인은 `scripts/lab/soc/02-approve.sh`, 워크플로는 `scripts/guest/shuffle-soar.py`,
브리지는 `scripts/guest/slack-soar-bridge.py` (둘 다 같은 Shuffle `answer` 호출을 쓴다).

## 1) Slack App 만들기 (한 번만)

1. https://api.slack.com/apps → **Create New App** → From scratch → 워크스페이스 선택.
2. **OAuth & Permissions → Bot Token Scopes** 에 추가:
   - `chat:write` — 채널에 알림/결과를 보낸다
   - `reactions:read` — ✅/❌ 반응을 읽는다
   - `channels:history`, `groups:history` — 스레드 답글(yes/no)을 읽는다
   - `channels:read` — (채널을 **이름**으로 지정할 때만) #이름 → ID 변환
3. **Install to Workspace** → 발급된 **Bot User OAuth Token** (`xoxb-...`) 복사.
4. 알림 받을 채널에 봇을 초대: 채널에서 `/invite @봇이름`.

## 2) 비밀값 넣기 (호스트에서, git 에 올라가지 않음)

호스트(Windows)의 `soc/secrets/` 폴더에 두 파일을 한 줄로 만든다. (`soc/secrets/` 는
`.gitignore` 로 제외됨 → 토큰은 절대 커밋되지 않는다.)

주의 2가지(실제로 겪은 함정):
- 토큰은 **OAuth & Permissions** 의 **Bot User OAuth Token = `xoxb-`** 여야 한다. Basic Information
  의 App-Level Token(`xapp-`)을 넣으면 모든 웹 API 가 `not_allowed_token_type` 로 실패한다.
- `slack_channel` 은 **채널 ID 권장**(`C...`). 워크스페이스에 따라 봇 토큰으로 `conversations.list`
  (#이름 → ID 변환)이 막혀 있으면(`not_allowed_token_type`) 이름 대신 ID 를 넣어야 한다.
  채널 ID: Slack 에서 채널 열기 → 상단 채널명 클릭 → 맨 아래 "채널 ID" 복사.

```powershell
# C:\security-lab\ai-cyber-range 에서 (경로를 절대경로로 주면 더 확실)
Set-Content -NoNewline "C:\security-lab\ai-cyber-range\soc\secrets\slack_bot_token" 'xoxb-여기에-토큰'
Set-Content -NoNewline "C:\security-lab\ai-cyber-range\soc\secrets\slack_channel"   'C0123ABCD'  # 채널 ID 권장
```

## 3) 실행 (SOC 에서)

```bash
vagrant ssh soc
cd ~/lab
sudo ./04-slack-bridge.sh test     # 토큰/채널 확인만 (아무것도 바꾸지 않음)
sudo ./04-slack-bridge.sh          # 루프 실행 (기본 10초 간격). Ctrl+C 로 종료
```

- `test` 가 `auth ok ... / channel resolved ...` 를 찍으면 연결 성공.
- 루프를 켠 상태에서 Kali 로 공격을 실행하면, 승인 대기가 생길 때 Slack 채널에 AI 보고서가 올라온다.

## 4) 분석가 조작 (Slack 에서)

올라온 메시지에 아래 중 하나:
- 반응 ✅ (`:white_check_mark:`) = **차단(승인)**, ❌ (`:x:`) = **허용(거부)**
- 또는 그 메시지 **스레드에 답글**: `yes`/`approve`/`block` = 승인, `no`/`deny` = 거부

브리지가 결정을 읽어 Shuffle 로 전달하고, 스레드에 결과(✅ Approved / ❌ Denied)를 답글로 남긴다.
웹 UI(`https://<실습망>.10:3443`)나 CLI(`02-approve.sh`)로 먼저 처리하면, 브리지는 스레드에
"resolved outside Slack" 을 남기고 넘어간다.

## 참고 / 한계

- **아웃바운드 전용**: 브리지는 slack.com 으로만 나간다. Slack 이 실습망으로 들어오지 않으므로
  인터랙티브 버튼(B 방식)은 쓰지 않는다. SOC 는 VMnet8(NAT)로 인터넷이 되므로 폴링이 가능하다.
- 상태는 `/tmp/range-slack-state.json` 에 저장된다(재부팅 시 초기화). 재시작하면 아직 대기 중인
  건을 다시 알림할 수 있다 — Shuffle 쪽 대기 상태가 원본이다.
- 같은 공격의 중복 대기 건이 여러 개면 각각 알림이 올라올 수 있다. 하나를 승인한 뒤 나머지는
  CLI(`02-approve.sh` 는 최신 건만 승인하고 중복은 abort) 또는 웹 UI 로 정리하면 된다.
- 토큰은 로그/채팅에 절대 출력하지 않는다.
