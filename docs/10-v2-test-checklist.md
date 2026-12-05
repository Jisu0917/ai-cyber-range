# 10. v2 부팅·동작 테스트 체크리스트 (실제 16GB 노트북)

v2(lite GUI + 수동 실행 + Ollama 선택)를 **실제 16GB 노트북**에서 한 번 검증하는 순서다. 코드 리뷰만 끝난 상태이므로, 아래를 따라가며 ✅/❌ 와 수치를 적어 둔다. 실패하면 "문제 시 확인" 을 본다.

전제: VMware Workstation 17+, Vagrant 2.4+, git 설치. 저장소 클론 완료. 인터넷은 **0~3단계(집)** 에서 필요.

---

## 0. 준비 (집, 인터넷 O)

```powershell
cd <클론경로>
. .\scripts\env.ps1
$env:RANGE_PROFILE = 'lite'
powershell -ExecutionPolicy Bypass -File .\scripts\prepare.ps1 -Profile lite
```

- [ ] 1단계 사전점검 통과(RAM≥15, 디스크 여유, VMnet1 감지)
- [ ] box 3종 + Wazuh 에이전트 MSI 준비됨
- [ ] 5단계 SOC provision `failed=0`
- [ ] **5b단계** 로그에 `lite GUI: Kali·Rocky 데스크톱 미리 설치` 가 보이고, Kali/Rocky provision `failed=0`
  - [ ] desktop-setup 로그: `done: XFCE + lightdm auto login` (또는 Kali `already installed`)
- [ ] 6단계에서 전부 halt

> 측정①: prepare 총 소요 시간 = ____ 분

---

## 1. GUI 부팅 (교실 모드, 인터넷 불필요 목표)

```powershell
$env:RANGE_PROFILE = 'lite'
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Profile lite -Scenario A
```

- [ ] stderr 첫 줄에 `... gui=on` 이 보인다
- [ ] **VMware 창이 VM마다 떠서** 바탕화면 + 마우스 커서가 보인다 (SOC·Kali·Rocky)
- [ ] 자동 로그인되어 로그인 화면에서 멈추지 않는다
- [ ] 바탕화면에 **README.txt** 와 **Lab Terminal** 아이콘이 있다
- [ ] Lab Terminal 더블클릭 → 터미널이 `~/lab` 에서 열린다 ("신뢰" 경고 없이 실행되면 더 좋음)
- [ ] 5단계 검증(verify-wazuh/shuffle/agents) 통과, Kali→SOC/타깃 ping 응답
- [ ] setup 마지막에 lite GUI 안내 문구가 출력된다

> 측정②: setup 총 소요 = ____ 분 / 검증 실패 건수 = ____

### ★ 메모리 (가장 중요)
작업관리자 또는 PowerShell 로 호스트 사용 메모리를 본다.

```powershell
"used GB: " + [math]::Round(((Get-CimInstance Win32_OperatingSystem).TotalVisibleMemorySize - (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory)/1MB,1)
```

- [ ] VM 없을 때(브라우저 닫고) used = ____ GB
- [ ] lite 시나리오 A(SOC+Kali+Rocky, GUI) 떠 있을 때 used = ____ GB
- [ ] **스와핑으로 느려지지 않는다**(디스크 100% 지속 아님). OOM/컨테이너 재시작 0

> 판정 기준(기존): 합계 14.5GB 이하면 안전. 초과하면 "메모리 초과 시" 참고.

---

## 2. 공격 → AI 보고서 → 승인 → 차단 (학생 수동 실행)

**Kali 창의 Lab Terminal 에서:**
- [ ] `./01-scan.sh` → Rocky(.31) 22번 포트 open 보임
- [ ] `./02-attack-ssh.sh` → hydra/sshpass 시도 로그가 끝까지 나옴

**SOC 창의 Lab Terminal 에서(20~60초 뒤):**
- [ ] `sudo ./01-watch-pending.sh` → `execution ...` 승인 대기 + 한국어 ML 보고서 표시
- [ ] `sudo ./02-approve.sh yes` → ml_report→approval→wazuh_auth→wazuh_block 전부 SUCCESS
- [ ] `sudo ./03-show-block.sh` → 마지막 실행 단계가 정상

**Kali 에서 재확인:**
- [ ] `./03-reach-test.sh` → `tcp/22 ... BLOCKED`

**거부 경로도 1회:**
- [ ] 다시 공격 → `sudo ./02-approve.sh no` → wazuh_block 실행 안 됨(차단 안 함)

**해제(반복용) — Rocky 창의 Lab Terminal 에서:**
```bash
# Active Response가 건 임시(runtime) 차단 규칙을 한 번에 제거 — 실습 반복용으로 가장 간단
sudo firewall-cmd --reload

# 특정 공격자 IP만 풀고 싶으면 (공격자 = Kali = <실습망>.20, 자동탐지 서브넷에 맞춰):
#   sudo firewall-cmd --remove-rich-rule='rule family="ipv4" source address="192.168.79.20" drop'

# 차단 상태/AR 로그 확인:
sudo firewall-cmd --list-rich-rules
sudo tail -5 /var/ossec/logs/active-responses.log
```
- [ ] 해제 후 Kali `./03-reach-test.sh` → OPEN 복귀

> 참고: Active Response가 거는 firewalld 규칙은 **runtime 전용**이라 `firewall-cmd --reload` 로 깨끗이 지워진다. 실습망 서브넷은 노트북마다 다를 수 있으므로(공격자는 항상 `<실습망>.20`), `--reload` 방식이 서브넷에 무관하게 동작한다. 2026-12-05 실제 16GB 노트북에서 공격→탐지→승인→차단→해제 전 과정 검증 완료.

---

## 3. (선택) Ollama 설명

호스트에서 Ollama 설치 후:
```powershell
ollama pull llama3.2:1b
ollama serve   # 11434 포트
```
`ansible/vars/soc.yml` 에 아래 추가 후 `cd vagrant; vagrant provision soc`:
```yaml
ml_llm_provider: ollama
ml_ollama_url: "http://host.docker.internal:11434"
ml_ollama_model: "llama3.2:1b"
```
- [ ] SOC에서 `curl http://127.0.0.1:8000/health` → `"llm":"llama3.2:1b"`
- [ ] 공격 후 보고서에 `[AI 설명]` 문단이 붙는다(`llm_used:true`)
- [ ] **Ollama 끄고** 다시 공격 → 보고서는 그대로 나오고 `[AI 설명]` 만 빠진다(실패 안전 확인)

---

## 4. 종료 / 멱등

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Stop
```
- [ ] 전부 정상 halt
- [ ] setup 재실행 시 데스크톱 재설치 없이 빠르게 뜬다(`already installed`)

---

## 문제 시 확인

| 증상 | 확인 |
|---|---|
| 창은 뜨는데 로그인 화면에서 멈춤 | SOC/타깃에서 `systemctl status lightdm`, `/etc/lightdm/lightdm.conf.d/50-range-autologin.conf` 존재? |
| 바탕화면이 검은색/패널 없음 | `cat /etc/range-desktop.done`, XFCE 세션 설치 여부(`dpkg -s xfce4-session` / `rpm -q xfce4-session-*`) |
| Rocky 데스크톱 설치 실패 | EPEL 접속 여부, `dnf --enablerepo=epel group list` 에 Xfce 보이는지 (집에서 prepare 5b 재실행) |
| Lab Terminal 더블클릭 시 "신뢰?" 경고 | 정상. 한 번 신뢰 처리하면 됨. gio 메타데이터는 best-effort |
| ~/lab 비어 있음 | `vagrant provision <vm>` 로 lab-install 재실행, `/tmp/range-lab` 업로드 로그 확인 |
| **메모리 초과**(느림/스와핑) | `RANGE_SHUFFLE=off` 로 Shuffle 끄기 / 타깃 창 닫기 / GUI 불필요한 VM 만 `RANGE_GUI=off` |

메모리가 끝내 빠듯하면: SOC만 헤드리스로 돌리는 절충안(SOC는 웹 UI로 쓰고 Kali·타깃만 GUI)을 `RANGE_GUI` 대신 VM별로 나누는 방식으로 검토(코드 추가 필요) — 결과를 알려주면 반영한다.
