# AI Cyber Range

AI(머신러닝) 기반 Red/Blue Team 사이버 보안 실습망. 한 대의 Windows 노트북 위에 **격리된 가상 실습망**을 만들어, 공격(Kali) → 탐지(Wazuh) → AI 분석(ML API) → 사람 승인(Shuffle) → 자동 차단(Active Response)의 전체 흐름을 재현한다.

학생 노트북에서 **클론 → 준비(1회) → 원클릭 실행**으로 똑같이 재현되는 것을 목표로 한다.

> **버전 안내**
> - **v2 (현재, 이 브랜치):** 16GB 노트북 전용 **lite 프로필을 GUI(바탕화면+터미널)로** 실행한다. 공격·방어 스크립트는 **학생이 VM 터미널에서 직접** 실행한다(자동 실행 안 함). AI 보고서에 **Ollama(무료 LLM) 설명을 선택적으로** 붙일 수 있다(기본 꺼짐). 자세한 변경점: [docs/09-v2-changes.md](docs/09-v2-changes.md).
> - **v1 (이전):** 모든 VM 헤드리스, 호스트에서 명령 전송. `git checkout v1.0` 또는 GitHub Releases 에서 받을 수 있다.

> ⚠️ 모든 공격은 VMware **host-only(격리망)** 안에서만 일어난다. 이 실습망은 외부 네트워크와 분리되어 있다. 실제 시스템을 공격하는 데 쓰지 않는다.

---

## 무엇을 하나

| 단계 | 구성요소 | 역할 |
|---|---|---|
| 공격 | Kali Linux | 격리망 안의 타깃에 무차별 대입(SSH·SMB) 공격 |
| 탐지 | Wazuh 4.14.11 (매니저 + 인덱서 + 대시보드) | 공격 경보 생성 (레벨 10 규칙) |
| 분석 | ML API (FastAPI) | 최근 경보를 특징으로 바꿔 공격 확률·한국어 보고서 생성 |
| 승인 | Shuffle 2.3.0 (SOAR) | 보고서를 사람에게 보여 주고 **차단 여부를 묻는다**(여기서 멈춤) |
| 대응 | Wazuh Active Response | 승인하면 공격자 IP를 타깃 방화벽에서 차단 (리눅스 `firewalld-drop` / Windows `netsh`) |

**차단은 사람이 승인한 뒤에만** 실행된다. AI는 권고만 하고, 자동 차단은 하지 않는다.

---

## 구성도 (격리망 192.168.3.0/24, VMnet1 host-only)

```
                 Kali (.20)  ── 공격 ──▶  타깃
                   │                    ├─ 시나리오 A: Rocky Linux 8 (.31)  ─ SSH 무차별 대입
                   │                    └─ 시나리오 B: Windows Server 2008 R2 (.40) ─ SMB 무차별 대입
                   │                             │ Wazuh 에이전트
                   ▼                             ▼
            ┌──────────────────────── SOC (.10) ────────────────────────┐
            │  Wazuh(매니저·인덱서·대시보드)  →  ML API  →  Shuffle(승인)  │
            │                         승인 시 ──▶ Active Response (IP 차단) │
            └────────────────────────────────────────────────────────────┘
```

> 서브넷(`192.168.3`)은 노트북마다 다를 수 있다. 스크립트가 VMnet1을 자동 감지한다 (TS-008).

---

## 최소 사양

| 프로필 | CPU | RAM | 디스크 여유 | 대상 |
|---|---|---|---|---|
| **lite** | 4코어 8스레드 + VT-x | 16 GB | 약 80 GB (SSD 권장) | 대부분의 학생 노트북 |
| **standard** | 4코어 8스레드 이상 | 24 GB 이상 | 120 GB 이상 | 여유 있는 노트북 |

- 스크립트가 호스트 RAM을 보고 프로필을 **자동 추천**한다(16GB→lite, 24GB 이상→standard). `-Profile` 로 강제 지정 가능.
- **v2: lite 는 각 VM 을 GUI(VMware 창)로** 띄운다(가벼운 XFCE + 자동 로그인). standard 는 기존처럼 헤드리스다. `RANGE_GUI=on|off` 로 프로필과 무관하게 강제할 수 있다.
- GUI 는 VM 당 약 0.3~0.5GB 를 더 쓴다. lite 시나리오 A 의 VM 할당은 v1 8.5GB → **v2 약 10GB**(SOC 6144 / Kali 2048 / 타깃 1280). 16GB 노트북에서는 실습 중 브라우저·게임런처·Docker Desktop 을 꼭 종료한다.
- lite에서도 Wazuh와 Shuffle을 함께 띄운다(JVM 힙을 줄임). 필요하면 `RANGE_SHUFFLE=off` 로 Shuffle을 끌 수 있다.
- **접근통제(옵트인):** `RANGE_ACCESS_CONTROL=on` 으로 Keycloak(OIDC SSO) + Vault(시크릿)를 SOC에 추가할 수 있다. **기본 off**(끄면 기존 동작 그대로). 두 컨테이너는 SOC VM 안에서 돌아 호스트 RAM은 그대로이고, lite SOC 안 여유가 약 1.1 GB로 줄어든다(실측). 상세: [docs/12-access-control.md](docs/12-access-control.md).
- CPU가 4스레드면 SOC vCPU를 2로 자동 조정한다.
- 동시 실행은 항상 **SOC + Kali + 타깃 1대**. 시나리오 A와 B의 타깃을 동시에 켜지 않는다.

### 미리 설치되어 있어야 하는 것 (관리자 설치)

- **VMware Workstation 17 이상** (Windows)
- **Vagrant 2.4 이상**

나머지(vagrant-vmware-utility, vagrant-vmware-desktop 플러그인, box)는 `prepare.ps1` 이 받아서 설치한다.

---

## 빠른 시작

### 0) 클론

```powershell
git clone https://github.com/Jisu0917/ai-cyber-range.git
```

```powershell
cd ai-cyber-range
```

### 1) 준비 — 집에서, 수업 전에 한 번 (`prepare.ps1`)

다운로드가 많은 작업(도구 설치 + box 약 7GB + SOC 컨테이너 이미지 약 6GB)을 미리 끝낸다. 인터넷이 필요하고 처음엔 1시간 이상 걸릴 수 있다. 중간에 **UAC 창**이 뜨면(vagrant-vmware-utility 설치) 직접 "예"를 누른다.

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\prepare.ps1
```

- VM 디스크 위치를 바꾸려면: `-VmDir D:\range-vms`
- 프로필 강제 지정: `-Profile lite`
- 시나리오 B(Windows)를 할 거라면 Windows box가 필요하다 (아래 "시나리오 B" 참고).

### 2) 실행 — 수업 시간, 원클릭 (`setup.ps1`)

SOC·Kali·타깃을 켜고 Wazuh 에이전트를 붙인 뒤 자동 검증한다.

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1
```

- 시나리오 B(Windows 타깃): `-Scenario B`
- 프로필 강제 지정: `-Profile lite`

### 3) 종료

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Stop
```

---

## 공격·방어 실행 (v2: 학생이 VM 안에서 직접)

`setup.ps1` 은 VM 을 켜고 검증만 한다. **공격과 방어는 자동으로 실행되지 않는다.** 학생이 각 VM 의 터미널에서 직접 실행한다.

- **lite(GUI):** VMware 창에서 해당 VM 의 바탕화면 → **"Lab Terminal"** 아이콘을 연다(자동으로 `~/lab` 에서 열림).
- **standard(헤드리스) 또는 SSH 선호:** 호스트에서 `cd vagrant; vagrant ssh kali` (또는 `soc`) 로 접속한 뒤 `cd ~/lab`.

| 자리 | VM | 순서 (`~/lab` 안에서) |
|---|---|---|
| 공격(Red) | Kali | `./01-scan.sh` → `./02-attack-ssh.sh`(A) 또는 `./02-attack-smb.sh`(B) → `./03-reach-test.sh` |
| 방어(Blue) | SOC | `sudo ./01-watch-pending.sh` → `sudo ./02-approve.sh yes`(차단) 또는 `no`(거부) → `sudo ./03-show-block.sh` |

각 VM 의 `~/lab/README.txt` 에 같은 안내가 들어 있다. 흐름 설명과 검증 기록: [docs/08-soar.md](docs/08-soar.md).

## 시나리오

### 시나리오 A — Kali → Rocky Linux (SSH 무차별 대입)

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Scenario A
```

이후 공격/방어는 위 "공격·방어 실행" 표대로 학생이 VM 안에서 직접 실행한다.

### 시나리오 B — Kali → Windows Server 2008 R2 (SMB 무차별 대입)

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Scenario B
```

Windows box(`range/win2008r2`)는 **배포 라이선스 때문에 공개 다운로드가 없다**. 강사가 배포한 box를 쓰거나 ISO로 직접 만든다.

- 강사 배포본: `prepare.ps1 -WindowsBox <경로\win2008r2-vmware.box>`
- 직접 빌드: `scripts\build-win2008r2.ps1` (ISO 필요)

---

## 접속 정보

| 서비스 | 주소 | 계정 |
|---|---|---|
| Wazuh 대시보드 | `https://192.168.3.10` | `soc\secrets\ACCESS-wazuh.txt` |
| Shuffle (승인 UI) | `https://192.168.3.10:3443` | `soc\secrets\ACCESS-shuffle.txt` |
| 공격 VM(Kali) 접속 | `cd vagrant; vagrant ssh kali` | — |

- 자체 서명 인증서라 브라우저 경고가 뜬다. 격리망 내부용이므로 예외 처리하고 진행한다.
- `soc/secrets/` 는 저장소에 올리지 않는다(로컬에서 1회 생성). 계정 정보가 거기 있다.

---

## 승인 → 차단 흐름 (SOAR)

공격이 탐지되면 Shuffle 워크플로가 ML 보고서를 만들고 **사람 승인 앞에서 멈춘다**. 승인하면 경보를 올린 에이전트의 OS를 보고 차단 명령을 고른다.

- SOC에서 CLI로 승인/거부: `vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/soar-approve.sh yes'`
- 또는 Shuffle 웹 UI에서 해당 실행을 승인.
- OS별 차단: 리눅스는 `firewalld-drop`, Windows는 `netsh`(둘 다 Wazuh 매니저 기본 명령).

자세한 흐름·검증 결과·주의점: [docs/08-soar.md](docs/08-soar.md), [docs/automation-notes.md](docs/automation-notes.md).

---

## 디렉터리 구조

```
scripts/        원클릭 스크립트 (prepare.ps1, setup.ps1), 공통 함수, 게스트 스크립트(guest/)
vagrant/        Vagrantfile (VM 5대 정의: soc/kali/rocky/ubuntu/win)
ansible/        SOC 프로비저닝 (wazuh, shuffle, ml_api, soar + 옵트인 vault, keycloak 역할 + lite/standard 프로필 변수)
ml/             ML API (FastAPI): 특징 추출, 모델 학습, 보고서
soc/            Wazuh·Shuffle·Vault·Keycloak 설정 템플릿 (secrets 제외)
packer/         Windows 2008 R2 box 빌드 (packer)
docs/           단계별 구축 문서 + 트러블슈팅 기록(automation-notes.md)
```

---

## 문서

| 문서 | 내용 |
|---|---|
| [docs/01-host-check.md](docs/01-host-check.md) | 호스트 사전 점검 |
| [docs/02-vagrant-vmware-setup.md](docs/02-vagrant-vmware-setup.md) | Vagrant + VMware 설치 |
| [docs/03-first-vm.md](docs/03-first-vm.md) | 첫 VM |
| [docs/04-scenario-a-up.md](docs/04-scenario-a-up.md) | 시나리오 A 구성 |
| [docs/05-soc-design.md](docs/05-soc-design.md) · [05-soc-provisioning.md](docs/05-soc-provisioning.md) | SOC 설계·프로비저닝 |
| [docs/06-profiles.md](docs/06-profiles.md) | lite/standard 프로필 |
| [docs/07-ml-api.md](docs/07-ml-api.md) · [07-windows-target.md](docs/07-windows-target.md) | ML API · Windows 타깃 |
| [docs/08-soar.md](docs/08-soar.md) | SOAR 연동 (탐지→분석→승인→차단) |
| [docs/09-v2-changes.md](docs/09-v2-changes.md) | **v2 변경점 (GUI, 수동 실행, Ollama)** |
| [docs/10-v2-test-checklist.md](docs/10-v2-test-checklist.md) | **v2 부팅·동작 테스트 체크리스트 (16GB)** |
| [docs/12-access-control.md](docs/12-access-control.md) | **접근통제 (Keycloak IdP/SSO + Vault 시크릿, 옵트인)** |
| [docs/automation-notes.md](docs/automation-notes.md) | 전체 단계 요약 + 트러블슈팅(TS-xxx) 기록 |

---

## 변경 이력

v1.0(태그) 이후 v2 브랜치의 주요 변경. 전체 커밋은 `git log v1.0..v2`, 날짜는 2026-12-05.

| 커밋 | 유형 | 내용 |
|---|---|---|
| `9f16ea9` | feat | **v2 본체** — lite 프로필을 GUI(XFCE + 자동 로그인)로 실행, 공격·방어 스크립트를 학생이 VM 터미널(`~/lab`)에서 직접 실행, AI 보고서에 선택적 Ollama 설명 |
| `fc4daf8` | fix | Shuffle API 키를 UUID(36자) 형식으로 보정 — 워크플로 import 시 401 해결 |
| `c63c768` | docs | 차단 해제 안내를 실동작에 맞게 수정 — 서브넷 자동, `firewall-cmd --reload` 방식 |
| `f2e92cb` | fix | 검증 스크립트가 lab IP를 하드코딩(`192.168.3.10`)하던 버그 — VMnet1이 다른 서브넷인 노트북에서 대시보드·Wazuh API 검증이 거짓 실패하던 문제 해결 |
| `38d46cf` | refactor | 남은 IP/서브넷·packer 개인 경로 하드코딩 제거(11개 파일) — SOC 스크립트는 `soc/secrets/lab_ip`, Kali 스크립트는 자기 인터페이스에서 서브넷 파생 |

- **v1.0**(태그): 모든 VM 헤드리스, 호스트에서 명령 전송. `git checkout v1.0`.
- 실제 16GB 노트북(VMnet1 = 192.168.79)에서 **공격 → 탐지 → AI 보고서 → 사람 승인 → 차단 → 해제** 전 과정 검증 완료.
- 비밀번호·API 키는 전부 프로비저닝 때 랜덤 생성되어 git-ignore된 `soc/secrets/` 에만 저장된다(저장소에 하드코딩된 자격증명 없음).

---

## 주의

- **격리:** 공격은 VMware host-only 격리망 안에서만 한다. 실습망은 외부와 분리되어 있다.
- **라이선스:** Windows box는 공개 배포하지 않는다. Kali·Rocky·Ubuntu는 공식 box를 버전 고정해서 받는다.
- **증거 스크린샷**은 개인정보 보호를 위해 저장소에서 제외된다(`docs/screenshots/`, 로컬 보관).
