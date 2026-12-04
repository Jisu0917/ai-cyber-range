# 08. SOAR 연동 (Wazuh → Shuffle → ML → 승인 → Active Response)

단계별 화면: `docs/screenshots/`(로컬에만 보관, 저장소 제외)의 `08-01` ~ `08-xx`

범위 (사용자 결정, 2026-12-04): 차단은 **사람이 승인한 뒤에만** 한다. 자동 차단은 하지 않는다.

## 역할

SSH 무차별 대입 공격이 탐지되면, 담당자에게 차단 여부를 묻고, 승인하면 공격자 IP를 타깃 방화벽에서 막는다. 전체 흐름:

1. **Wazuh 매니저**: 공격자(Kali)가 타깃(Rocky)에 SSH 로그인을 반복 실패 → 레벨 10 규칙(5712/5720/5763/5551) 발생.
2. **연동(`<integration>`)**: 매니저가 그 경보(JSON 전체)를 Shuffle 웹훅으로 보낸다.
3. **Shuffle 워크플로**: 경보의 출발지 IP를 ML API `/report`에 보낸다. (리눅스는 `data.srcip`, Windows는 `data.win.eventdata.ipAddress`라 둘 다 넘긴다.)
4. **ML 보고서**: 최근 5분 특징으로 공격 확률과 한국어 보고서·권고를 만든다.
5. **사람 승인(User Input)**: 보고서를 보여 주고 차단 여부를 묻는다. 워크플로는 여기서 멈춘다.
6. **승인하면**: Wazuh API로 토큰을 받고, 그 에이전트의 OS를 조회해(`os.platform`) Active Response 명령을 고른다 → **리눅스는 `firewalld-drop`, Windows는 `netsh`** → 그 경보를 올린 에이전트에서 공격자 IP를 드롭.

```
Kali ──SSH 공격──> Rocky(에이전트 001)
                     │ 레벨 10 경보
                     ▼
               Wazuh 매니저 ──웹훅──> Shuffle
                                        │ 출발지 IP
                                        ▼
                                     ML API /report
                                        │ 보고서
                                        ▼
                                  사람 승인 (대기)
                                   승인│
                                        ▼
               Rocky firewalld-drop <── Wazuh Active Response
```

## 실행·검증

```powershell
# 1) 연동 구성 (멱등)
vagrant provision soc          # soar 역할: 워크플로 import + 매니저 연동

# 2) 공격 (Kali에서 Rocky로)
vagrant up kali
vagrant ssh kali -c 'bash /vagrant/scripts/guest/attack-ssh-bruteforce.sh 192.168.3.31'

# 3) 승인 대기 → 보고서 확인 → 승인
vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/soar-approve.sh yes 240'

# 4) 차단 확인
vagrant ssh rocky -c 'sudo bash /tmp/check-block.sh'                 # firewalld rich rule + AR 로그
vagrant ssh kali  -c 'bash /vagrant/scripts/guest/reach-test.sh 192.168.3.31'   # tcp/22 BLOCKED

# 5) 해제 (실습 후 원상복구)
vagrant ssh rocky -c 'sudo bash /tmp/check-block.sh unblock 192.168.3.20'
```

`soar-approve.sh`는 가장 최근 대기 건만 승인하고, 같은 공격에서 생긴 나머지 대기 건은 abort한다(한 공격이 여러 경보를 올리므로 승인 요청도 여러 개 생긴다).

승인 UI는 Shuffle 웹(`https://<lab_ip>:3443`)의 해당 실행에서도 할 수 있다. CLI(`shuffle-soar.py pending` / `answer <id> yes|no`)는 화면 없이 확인·승인하기 위한 것이다.

## CLI (`scripts/guest/shuffle-soar.py`, SOC에서 root로)

| 명령 | 내용 |
|---|---|
| `import` | 워크플로·웹훅을 없으면 만든다(멱등). JSON으로 changed/workflow_id/hook_url 출력 |
| `pending` | 승인 대기 중인 실행과 ML 보고서를 보여 준다 |
| `answer ID yes\|no` | 대기 건을 승인(차단)하거나 거부 |
| `last [N]` | 최근 실행 N건의 각 단계 상태 |
| `abort ID` | 멈춘 실행을 중단 |

## 검증 결과 (2026-12-04, standard, 이 노트북)

### 시나리오 A: Kali → Rocky SSH 무차별 대입 (firewalld-drop)

- 탐지: 공격 1회로 레벨 10 규칙 5712(3건)·5763(3건)·5551(3건) 발생.
- ML 보고서(실제 공격): 경보 38건, 인증 실패 38건, 최고 레벨 10, 공격 확률 **1.00** → 차단 권고.
- 승인(yes): ml_report → approval → wazuh_auth → wazuh_block 모두 SUCCESS. AR 명령이 에이전트 001에 전달(`error: 0`).
- 차단 확인: Rocky에 `rule family="ipv4" source address="192.168.3.20" drop`, `active-responses.log`에 firewalld-drop 실행. Kali에서 tcp/22 BLOCKED, ping 무응답.
- 거부(no): approval이 `User declined the input`으로 끝나고 wazuh_auth·wazuh_block은 실행되지 않음(차단 안 함).
- 해제 후 Kali에서 tcp/22 OPEN, ping 응답으로 원상복구 확인.

### 시나리오 B: Kali → Windows SMB 무차별 대입 (netsh)

- 공격: Kali에서 Administrator 계정에 틀린 비밀번호 12회(SMB) → Windows 4625 이벤트 수집.
- 탐지: 레벨 10 규칙 **60204**(Multiple Windows Logon Failures) 발생.
- ML 보고서(실제 공격): 경보 24건, 최고 레벨 10, 공격 확률 **0.65** → "공격 의심". 공격자 IP는 `data.win.eventdata.ipAddress`에서 집계.
- 승인(yes): ml_report → approval → wazuh_auth → **agent_os=windows** → `wazuh_block_win`(netsh)이 에이전트 002에 전달(`error: 0`). `wazuh_block_linux`는 SKIPPED.
- 차단 확인: Kali에서 Windows 타깃(.40) tcp/445 BLOCKED, ping 무응답.
- 화면: 내 SOAR 쪽 `08-01` ~ `08-11`, 피어의 Windows 타깃 쪽 `09-01` ~ `09-03`.

## 재현성 (멱등성)

- `soar` 역할은 워크플로가 이미 있으면 다시 만들지 않고(`import` changed=false), 연동 블록이 이미 있으면 매니저를 재생성하지 않는다. 두 번째 `vagrant provision soc`는 soar에서 changed=0.
- 워크플로 정의는 코드(`shuffle-soar.py`)에 있고, API 키·비밀번호는 `soc/secrets`에서 읽는다. 저장소에 워크플로 JSON을 따로 두지 않는다.

## OS별 차단 분기 (시나리오 A·B 공용)

승인 후 워크플로는 Wazuh API로 그 에이전트의 `os.platform`을 조회하고, 조건부 분기로 명령을 고른다.

| OS (`os.platform`) | Active Response | 비고 |
|---|---|---|
| `windows` | `!netsh` (netsh.exe) | 시나리오 B (Windows Server 2008 R2, range-win) |
| 그 외 (`rocky`, `ubuntu` 등) | `!firewalld-drop` | 시나리오 A (Rocky 등) |

- `netsh`·`firewalld-drop` 모두 Wazuh 매니저 기본 `ossec.conf`에 이미 정의된 명령이라, 매니저 설정을 따로 바꾸지 않는다. netsh.exe AR 바이너리는 Windows 에이전트에 기본 포함된다.
- 분기는 Shuffle 브랜치 조건으로 한다. 조건이 틀린 쪽 노드는 SKIPPED가 된다.
  - Windows 분기: `os.platform`(`...affected_items.#.os.platform`) **contains** `windows`.
  - 리눅스 분기: `os.uname`(`...affected_items.#.os.uname`) **contains** `Linux`. (리눅스 `os.uname`은 `Linux |range-rocky |...` 형식이라 안정적이다.)
- Shuffle 브랜치 조건 제약(TS-027): `equals`/`.0.` 배열 인덱스는 값을 못 잡아 조건이 항상 거짓이 됐다. `does not contain` 연산자도 동작하지 않고, 한 브랜치에 OR로 여러 조건을 넣어도 Shuffle이 하나만 남긴다. 그래서 **각 브랜치에 서로 겹치지 않는 필드로 `contains` 한 개씩**(platform contains windows / uname contains Linux)만 쓴다.
- 양쪽 분기 모두 검증 완료(2026-12-04): 에이전트 002(Windows, uname `Microsoft Windows...`) → `wazuh_block_win`(netsh), 에이전트 001(Rocky, uname `Linux |range-rocky...`) → `wazuh_block_linux`(firewalld-drop). 반대쪽 노드는 각각 SKIPPED.
- 워크플로 정의를 바꿀 때는 `shuffle-soar.py`의 `WF_VERSION`을 올린다. `import`가 기존 워크플로의 설명에서 그 표시를 못 찾으면 **웹훅 ID를 유지한 채** 정의를 갱신한다(매니저 연동 hook_url 그대로). 표시가 있으면 changed=false.

## 설계 메모

- **승인은 사람만**: User Input 트리거로 워크플로를 멈춘다. ML은 권고만 하고 차단은 승인 뒤에만 실행된다(사용자 결정).
- **차단 대상 = 경보를 올린 에이전트**: `agents_list`에 경보의 `agent.id`를 넣어, 공격을 실제로 본 타깃에서만 막는다.
- **OS별 명령**: 리눅스는 `firewalld-drop`(rich rule 드롭), Windows는 `netsh`. 경보 에이전트의 `os.platform`으로 자동 선택한다.
- 관련 문제 해결: TS-024(Shuffle 키 UUID), TS-025(swarm 워커), TS-026(매니저 force-recreate) — [automation-notes.md](automation-notes.md) 참고.
