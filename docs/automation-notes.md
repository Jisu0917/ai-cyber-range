# 원클릭 자동화를 위한 기록 (계속 갱신)

**최종 목표:** 같은 수업의 다른 학생이 자기 노트북에서 스크립트 하나로 똑같은 AI Cyber Range를 받는 것.
이 문서에는 모든 단계에서 실행한 명령과 트러블슈팅을 쌓는다. 마지막 단계에서 이 문서를 바탕으로 `setup.ps1`(원클릭)을 만든다.

---

## A. 원클릭 스크립트가 해야 할 일 (지금까지 확인된 순서)

| # | 단계 | 실제로 한 명령 / 방법 | 자동화할 때 고려할 점 |
|---|---|---|---|
| 1 | 호스트 사전 점검 | RAM, 디스크 여유, VMware 버전, Vagrant 버전, VBS/Hyper-V 여부 | 기준 미달이면 진행하지 않고 안내. VMware 버전에 따라 HW 버전이 정해진다 (TS-001) |
| 2 | 경로 지정 | `scripts\env.ps1` (세션 한정 `VAGRANT_HOME`, `VAGRANT_VMWARE_CLONE_DIRECTORY`) | 학생마다 드라이브가 다르다 → 경로를 파라미터나 자동 감지로 받기 |
| 3 | vagrant-vmware-utility 설치 | 공식 MSI 1.0.24 다운로드 → SHA256·서명 검증 → `msiexec /i ... /qb` (UAC) | 이미 설치돼 있으면 건너뛰기 (`Get-Service VagrantVMware`). UAC는 학생이 직접 승인 |
| 4 | Vagrant 플러그인 | `vagrant plugin install vagrant-vmware-desktop` (3.0.5) | 이미 설치돼 있으면 건너뛰기 |
| 5 | box 받기 | `vagrant box add <box> --box-version <v> --provider vmware_desktop --architecture amd64` | 버전 고정. 이미 있으면 건너뛰기. 합계 약 6.9GB |
| 6 | 실습망 | 이 노트북은 vmnet1 = 192.168.3.0/24 | **노트북마다 vmnet1 서브넷이 다르다** (TS-008) |
| 7 | VM 생성 | `vagrant up soc kali rocky` | 메모리가 부족하면 시나리오 단위로만 실행 (TS-004) |
| 8 | 검증 | 게스트 OS·CPU·RAM·IP 확인, Kali에서 eth1로 ping | 결과를 자동 판정 (PASS/FAIL 표) |
| 9 | SOC 프로비저닝 5a (base, disk, docker) | `vagrant provision soc` → Vagrant가 VM 안에 pip로 `ansible-core==2.17.14`를 설치한 뒤 `ansible/soc.yml`을 실행 | 첫 실행 2.7분 / 재실행 0.4분, changed=0. 검증: `scripts/guest/verify-soc-base.sh` (PASS/FAIL) |
| 10 | 실행 전 문법 검사 | `vagrant ssh soc -c 'cd /vagrant/ansible && ansible-playbook --syntax-check -i localhost, -c local -e lab_ip=<ip> soc.yml'` | 원클릭에서는 provision 전에 항상 실행 (TS-011) |
| 11 | SOC 프로비저닝 5b (Wazuh) | 같은 `vagrant provision soc` (wazuh 역할 추가). 원본 tar.gz → 설정 복사 → 비밀번호·해시 생성(1회) → 인증서(1회) → compose 렌더링 → `docker compose up -d` → 대시보드 대기 | 첫 실행 4.0분 / 재실행 1.0분, changed=0. 검증: `sudo bash scripts/guest/verify-wazuh.sh <lab_ip>` (8/8) |
| 12 | SOC 프로비저닝 5c (Shuffle) | 같은 `vagrant provision soc` (shuffle 역할 추가). 비밀번호·키 생성(1회) → .env/compose 렌더링 → `docker compose up -d` → 프런트엔드·백엔드 대기 → **users 인덱스에 admin이 생길 때까지 대기** | 첫 실행 2.9분. 검증: `sudo bash scripts/guest/verify-shuffle.sh <lab_ip>` (10/10, TS-020 조치 후 13/13). 재실행 changed=0. orborus에 `SHUFFLE_SKIP_PIPELINES=true`, `SHUFFLE_PIPELINE_ENABLED=false`를 줘서 Tenzir를 받지 않음 |
| 13 | 이미지 받기 정책 | 이미지가 없을 때만 받는다 (`docker image inspect` → 없으면 `pull`). compose는 `up`의 기본 정책(missing) 사용 | Docker Hub 익명 요청 한도 (TS-019). 수업용으로는 이미지 오프라인 번들을 검토 |
| 14 | 프로필 선택 (lite/standard) | `$env:RANGE_PROFILE='lite'` → `vagrant up soc --provision` (켜져 있으면 `vagrant reload soc --provision`). Vagrantfile이 VM 메모리를 고르고 `range_profile`을 Ansible에 넘긴다 → `vars/profile-<이름>.yml` | setup.ps1이 호스트 RAM으로 추천(16GB → lite, 24GB 이상 → standard), 사용자가 강제 지정 가능. 새 PowerShell 창마다 다시 지정해야 하므로 setup.ps1이 매번 설정한다. 상세: [06-profiles.md](06-profiles.md) |
| 15 | Wazuh 에이전트 (5d) | `vagrant provision soc`(등록 비밀번호) → `vagrant up rocky --provision`(셸 프로비저너 `install-wazuh-agent.sh`) → Kali에서 `attack-ssh-bruteforce.sh` → SOC에서 `verify-agents.sh` (7/7) | **SOC를 먼저** 프로비저닝해야 한다(비밀번호 파일이 없으면 타깃 프로비저닝이 멈춤). 타깃은 패키지 설치에 인터넷(NAT)이 필요하다. Rocky 설치 3.8분 |
| 16 | ML API (7) | `vagrant provision soc` (ml_api 역할: `ml/` 복사 → `docker compose build`로 모델 학습 → `up -d` → `/health` 대기) → `verify-ml.sh` (9/9) | 이미지를 처음 빌드할 때 PyPI에서 패키지를 받는다(약 1~2분, 인터넷 필요). 오프라인 묶음에는 `range/ml-api:1.0.0` 이미지를 넣는다. 상세: [07-ml-api.md](07-ml-api.md) |
| 17 | SOAR 연동 (8) | `vagrant provision soc` (soar 역할: `shuffle-soar.py import`로 워크플로+웹훅 생성 → 매니저 conf에 Shuffle `<integration>` 추가 → 바뀌면 매니저 **force-recreate**). 공격 후 `soar-approve.sh yes`로 승인 → Rocky에서 `check-block.sh`, Kali에서 `reach-test.sh` | Shuffle이 켜져 있어야 함. Wazuh 경보(레벨 10: 리눅스 5712/5720/5763/5551, Windows **60204**) → Shuffle → ML 보고서 → 사람 승인 → Active Response. 승인 후 경보 에이전트 OS로 **리눅스=firewalld-drop / Windows=netsh** 자동 분기(둘 다 매니저 기본 명령). 분기 조건과 Windows 경보 IP(`data.win.eventdata.ipAddress`) 주의점은 TS-027 참고. 시나리오 A(Rocky SSH)·B(Windows SMB) 양쪽 검증 완료. 워크플로를 바꿀 때는 `WF_VERSION`을 올리면 `import`가 웹훅 ID를 유지한 채 갱신한다. 승인은 사람만 한다(사용자 결정). 상세: [08-soar.md](08-soar.md) |
| 18 | 접근통제 (12, 옵트인) | `$env:RANGE_ACCESS_CONTROL='on'` → `vagrant up soc --provision`(켜져 있으면 `reload`). vault·keycloak 역할이 SOC에 Vault(시크릿)·Keycloak(OIDC SSO)을 Docker로 올린다. 검증: `verify-access-control.sh` | **기본 off**(끄면 두 역할 skip → 기존 동작·멱등성 그대로, 신규 컨테이너 0개). Keycloak(실측 ~600 MiB)·Vault(~40–90 MiB)는 SOC VM 안에서 돌아 **호스트 RAM은 그대로**, lite SOC 게스트 여유가 약 2.2 → 1.1 GB로 준다. 실측 검증: on `changed=0`, off 회귀 `changed=0`, verify 11/11, Wazuh SSO 로그인 확인. 상세: [12-access-control.md](12-access-control.md) |

### 원클릭 E2E 검증 결과 (2026-12-04, standard, 이 노트북)

`setup.ps1` 한 번으로 레인지가 올라오고 검증까지 통과하는지 시나리오별로 확인했다.

| 시나리오 | 명령 | SOC 멱등 | verify-wazuh | verify-shuffle | verify-agents | 결과 |
|---|---|---|---|---|---|---|
| A (Rocky SSH) | `setup.ps1 -Scenario A` | ok=64 changed=0 | 8/8 | 13/13 | 7/7 (full) | exit 0, 6.3분 |
| B (Windows SMB) | `setup.ps1 -Scenario B` | ok=64 changed=0 | 8/8 | 13/13 | 5/5 (ready) | exit 0, 4.6분 |

- 사전 점검이 반대 시나리오 타깃을 자동 halt(동시 실행은 SOC+Kali+타깃 1대). SOC는 `--provision` 재실행에도 `changed=0`(재현성).
- `verify-agents`는 시나리오 타깃을 `ready` 모드로 확인한다(원클릭은 공격을 돌리지 않으므로 연결·건강성만). 경위는 TS-028.
- 화면: `10-01`(A)·`10-02`(B).

## B. 학생 노트북마다 달라지는 값 (자동 감지 또는 입력 필요)

| 값 | 이 노트북 | 감지 방법 / 대응 |
|---|---|---|
| VMware Workstation 버전 | 17.0.0 | `vmware.exe` 파일 버전 → 지원하는 최대 HW 버전 (17.0 → 20, 17.5+ → 21) |
| vmnet1 서브넷 | 192.168.3.0/24 (기본값이 아님) | `Get-NetIPAddress -InterfaceAlias 'VMware Network Adapter VMnet1'` → `RANGE_LAB_NET` |
| vmnet1 DHCP 범위 | .128–.254 | `C:\ProgramData\VMware\vmnetdhcp.conf` → 고정 IP는 그 밖에서 고르기 |
| VM 디스크 드라이브 | D: | 여유 공간이 가장 큰 고정 디스크 또는 입력값 → `RANGE_VM_DIR` |
| 캐시 드라이브 | E: | 입력값 (box 약 19GB) |
| 호스트 RAM | 23.7 GB → standard | `Win32_ComputerSystem.TotalPhysicalMemory` → `RANGE_PROFILE` 추천 (lite 8.5GB / standard 12.5GB, 시나리오 A) |
| CPU 스레드 수 | 8 이상 | Vagrantfile이 `Etc.nprocessors`로 감지 → 8 미만이면 SOC vCPU 2 (`RANGE_SOC_CPUS`로 덮어쓰기) |
| 호스트 2222 포트 | 이미 사용 중 | Vagrant가 자동으로 다른 포트를 쓴다. 대응 불필요 (TS-005) |

## C. 트러블슈팅 기록

형식: 증상 → 원인 → 해결 → 자동화 반영

### TS-001 `vmrun start` 실패: "The operation was canceled"
- **증상:** `vagrant up rocky`가 `Starting the VMware VM...` 단계에서 실패한다. 클론은 D:에 만들어졌지만 vmware.log가 생기지 않았다.
- **원인:** bento box(ubuntu-22.04, rockylinux-8 202510.26.0)의 `.vmx`가 `virtualhw.version = "21"`이다. VMware Workstation 17.0.0은 20까지만 지원한다.
- **확인:** `Select-String *.vmx -Pattern '^virtualhw\.version'` (box 폴더)
- **해결:** Vagrantfile에서 bento 계열에 `v.vmx["virtualHW.version"] = "20"`을 지정했다.
- **자동화:** VMware 버전을 감지해서 HW 버전을 정한다. 17.5 이상이면 지정하지 않는다.
- 화면: `03-03`, `03-04`, `03-05`

### TS-002 PowerShell 5.1에서 `vagrant ssh -c "..."` 인자가 깨짐
- **증상:** `An invalid option was specified` 오류와 함께 vagrant ssh 도움말이 출력된다.
- **원인:** Windows PowerShell 5.1이 네이티브 exe에 인자를 넘길 때, 인자 안의 큰따옴표를 제대로 이스케이프하지 않는다.
- **해결:** 원격 명령 전체를 작은따옴표로 감싸고, 안에는 큰따옴표를 쓰지 않는다. 복잡한 명령은 스크립트 파일로 만들어 `/vagrant`를 통해 실행한다.
- **자동화:** 게스트 작업은 `vagrant ssh -c` 대신 Ansible(ansible_local)이나 `/vagrant/scripts/*.sh`로 실행한다.

### TS-003 한글이 들어 있는 .ps1이 Windows PowerShell 5.1에서 깨짐
- **증상:** 한글 문자열이 깨지거나 파싱 오류가 난다.
- **원인:** PS 5.1은 BOM이 없는 UTF-8 파일을 시스템 코드 페이지(CP949)로 읽는다.
- **해결:** 한글이 포함된 .ps1은 **UTF-8 with BOM**으로 저장한다.
- **자동화:** 저장소의 모든 .ps1을 BOM 포함으로 저장한다. `.gitattributes`나 검사 스크립트로 확인한다.

### TS-004 창을 닫아도 Steam·Epic이 메모리를 계속 씀
- **증상:** 사용자가 앱을 닫았는데도 여유 RAM이 12.9GB에 머문다.
- **원인:** Steam과 Epic은 창을 닫으면 트레이로 내려갈 뿐 종료되지 않는다.
- **해결:** `steam.exe -shutdown`으로 정상 종료하고, Epic은 `Stop-Process`로 종료했다. 결과 16.2GB가 됐다.
- **자동화:** 사전 점검 단계에서 메모리를 많이 쓰는 백그라운드 앱 목록을 보여 주고, 종료할지 **사용자에게 묻는다**. 자동 시작 설정은 바꾸지 않는다.

### TS-005 `Fixed port collision for 22 => 2222`
- **원인:** 호스트의 2222 포트를 다른 프로그램이 쓰고 있다. VM 여러 대를 켜면 Vagrant가 2200, 2201 등으로 자동 배정한다.
- **해결:** 대응 불필요(정보성 메시지).

### TS-006 `ethernet0.pcislotnumber ... automatically overwritten` 경고
- **원인:** box에 들어 있는 NIC PCI 슬롯 설정을 Vagrant VMware 플러그인이 덮어쓴다는 사전 안내다.
- **해결:** 현재는 네트워크가 정상이라 무시한다. 나중에 플러그인이 덮어쓰기를 중단해서 NIC가 안 잡히면, 경고에 나온 값을 `v.vmx[...]`로 지정한다.
- **자동화:** 검증 단계에서 NIC와 IP를 확인해서 감지한다.

### TS-007 Kali → 호스트(192.168.3.1) ping이 100% 손실
- **원인:** Windows 방화벽이 외부에서 들어오는 ICMP를 차단하는 기본 동작으로 추정한다. 반면 호스트 → VM 방향은 통신된다.
- **판단:** 공격 VM이 호스트에 닿지 않는 편이 격리에 유리하다. 방화벽은 바꾸지 않는다.
- **자동화:** 검증 표에서 "예상된 차단"으로 표시하고 FAIL로 처리하지 않는다.

### TS-008 (예방) vmnet1 서브넷이 노트북마다 다름
- **사실:** VMware는 설치할 때 vmnet1 서브넷을 임의로 정한다. 이 노트북은 192.168.3.0/24다.
- **위험:** IP를 고정하면 다른 학생 노트북에서 private_network가 새 vmnet을 만들거나 통신이 안 될 수 있다.
- **자동화:** vmnet1 서브넷을 감지해서 `RANGE_LAB_NET`으로 넘긴다. 호스트 끝자리 번호(.10/.20/.30/.31)는 그대로 쓴다.

### TS-009 Kali box 압축 해제가 오래 걸림 (외장 HDD)
- **사실:** 5.39GB를 받는 데 약 4.5분, 압축 해제와 체크섬에 약 4분이 걸렸다. 첫 `vagrant up kali`(full clone, 15GB 복사)는 3.5분이 걸렸다.
- **자동화:** 진행 상황을 표시하고, 예상 소요 시간을 안내한다.

### TS-010 (예방) VMware 공유 폴더(HGFS)에서 chmod 실패 가능
- **사실:** `/vagrant`(= 호스트의 저장소 폴더)는 vmhgfs-fuse로 마운트된다. 파일 권한(mode)을 바꾸는 작업은 실패하거나 무시될 수 있다.
- **대응:** `soc/secrets/`처럼 공유 폴더에 쓰는 Ansible 작업에는 `mode:`를 지정하지 않는다. VM 내부 경로(`/opt/range/...`)에만 권한을 지정한다.

### TS-011 Ansible YAML 문법 오류: 작업 이름 안의 콜론
- **증상:** `mapping values are not allowed in this context` 오류. 플레이북이 시작하기도 전에 실패했다(변경 없음).
- **원인:** `- name: Write ... (host: ...)`처럼 따옴표 없는 문자열 안에 `: `가 있으면, YAML이 이것을 키-값으로 해석한다.
- **해결:** 이름 전체를 큰따옴표로 감쌌다.
- **자동화:** provision 전에 `ansible-playbook --syntax-check`를 필수 단계로 둔다.

### TS-012 (예방) Shuffle 공식 compose의 재현성과 충돌 문제
- **사실:**
  1. 이미지가 모두 `:latest` 태그다.
  2. `shuffle-security` 이미지에는 버전 태그가 없다.
  3. OpenSearch가 9200 포트를 열어서 Wazuh 인덱서와 충돌한다.
  4. OpenSearch 힙이 3GB다.
  5. 기본 OpenSearch 비밀번호가 `.env`에 공개되어 있다.
  6. `TZ=Europe/Amsterdam`이다.
- **대응:**
  - 버전 태그가 있는 backend, frontend, orborus, worker는 `2.3.0`으로 고정한다.
  - `shuffle-security`는 받은 시점의 **digest(sha256)로 고정**한다.
  - OpenSearch는 포트를 노출하지 않고, 힙을 1GB로 줄인다.
  - 비밀번호는 자동 생성하고, TZ는 Asia/Seoul로 바꾼다.

### TS-013 검증 스크립트가 `/opt/range/wazuh`에 들어가지 못함
- **증상:** `cd: /opt/range/wazuh: Permission denied`
- **원인:** 배포 폴더 권한을 0750(root 전용)으로 의도해서 만들었기 때문이다. 비밀번호가 들어 있는 compose 파일을 보호하기 위해서다.
- **해결:** 폴더 권한은 그대로 두고, 검증 스크립트를 `sudo bash ...`로 실행한다.

### TS-014 앱 안 브라우저에서 Wazuh 대시보드가 열리지 않음 (자체 서명 인증서)
- **증상:** `ERR_CERT_AUTHORITY_INVALID`
- **원인:** Wazuh 인증서는 실습용 자체 서명 CA로 발급된다. 호스트가 이 CA를 신뢰하지 않는다.
- **판단:** 시스템 인증서 저장소는 바꾸지 않는다(빌린 노트북). 사용자가 Edge에서 "고급 → 계속"으로 직접 접속한다.
- **자동화:** 안내 문구로 처리한다. 원하는 학생만 `soc/wazuh` CA를 "현재 사용자" 저장소에 가져오는 선택 스크립트를 제공할지 검토한다.

### TS-015 (측정) vmware-vmx의 WorkingSet이 VM 할당량의 약 2배로 보임
- **사실:** SOC(memsize 9216 MB)의 vmware-vmx WorkingSet이 17.5 GB였다. 반면 PrivateBytes는 86 MB였다.
- **원인:** VMware가 게스트 RAM을 D:의 `.vmem` 파일(9 GB)에 매핑한다. 그 매핑 페이지가 WorkingSet에 포함돼서 크게 보인다.
- **의미:** 호스트 메모리를 판단할 때는 프로세스 WorkingSet이 아니라 OS 전체의 사용·여유량을 본다. 게스트 디스크 캐시가 할당 RAM을 채우므로, **VM의 호스트 비용은 memsize와 거의 같다.**

### TS-016 Shuffle admin 로그인 403 (헬스 체크와 계정 생성 사이의 경쟁 상태)
- **증상:** 프로비저닝 직후 검증에서 생성한 비밀번호로 로그인했는데 403이 났다. 백엔드 로그에는 `Username admin has multiple or no users (0)`가 찍혀 있었다.
- **원인:** 백엔드는 `/api/v1/_ah/health`에 먼저 200을 응답하고, OpenSearch 초기화를 30초 기다린 뒤에야 기본 계정(`SHUFFLE_DEFAULT_USERNAME`)을 만든다. 실측으로는 헬스 체크 200 이후 약 50초 뒤였다.
- **해결:** 역할에 "Wait until the default admin user exists" 작업을 넣었다. OpenSearch의 `users/_count`가 1 이상이 될 때까지 10초 간격으로 확인한다.
- **자동화 교훈:** "준비 완료"는 헬스 체크가 아니라 **실제로 쓸 기능**(계정, 인덱스)이 생겼는지로 판단한다.

### TS-017 Shuffle OpenSearch가 메모리 제한의 99.8%를 사용
- **증상:** `docker stats` 기준 1.497GiB / 1.5GiB였다. 이대로면 메모리 부족으로 강제 종료될 위험이 있다.
- **원인:** 힙 1GB에 JVM이 힙 밖에서 쓰는 메모리(메타스페이스, 다이렉트 버퍼 등)가 더해진다.
- **해결:** `shuffle_mem_opensearch`를 1536m에서 2g로 올렸다. 그 결과 1.56GiB / 2GiB(78%)가 됐다.

### TS-018 OpenSearch 데이터 폴더 권한 때문에 두 번째 실행이 changed로 나옴
- **원인:** OpenSearch가 첫 시작 때 데이터 폴더의 권한을 바꾼다. Ansible이 다음 실행에서 이를 0750으로 되돌리면서 changed가 났다.
- **해결:** 이 폴더는 소유자(1000:1000)만 관리하고 mode는 지정하지 않는다.

### TS-019 Docker Hub `429 Too Many Requests`
- **증상:** 재실행이 `docker pull wazuh/...` 단계에서 실패했다. 실행 중인 서비스에는 영향이 없었다.
- **원인:**
  1. 플레이북이 매번 `docker pull`을 했다. 이미 받은 이미지라도 레지스트리에 조회 요청이 가고, 이것이 한도에 포함된다.
  2. 같은 시간대에 Shuffle이 앱 이미지와 tenzir를 대량으로 받았다(TS-020).
  - Docker Hub의 익명 요청은 **공인 IP 단위**로 제한된다.
- **해결:** 이미지가 없을 때만 받도록 바꿨다. 수정 후에는 한도가 풀리기 전인데도 changed=0, failed=0으로 통과했다.
- **수업 환경 대응 (원클릭 설계에 반영):** 강의실 학생들은 공인 IP를 공유하므로 동시에 설치하면 한도에 걸릴 가능성이 높다. 후보는 다음과 같다.
  - (a) 필요한 이미지를 `docker save`로 묶어 E:나 USB에 두고 `docker load`로 오프라인 설치한다.
  - (b) 학생마다 `docker login`을 한다(무료 계정은 한도가 더 높다).
  - (c) 강의실에 레지스트리 미러를 둔다.

### TS-020 Shuffle이 스스로 앱 이미지와 Tenzir를 받고 빌드함
- **사실:**
  - 첫 실행 때 백엔드가 `SHUFFLE_APP_DOWNLOAD_LOCATION`(GitHub python-apps)에서 기본 앱 8종을 받아 이미지를 빌드했다(`frikky/shuffle:*`, `shuffle-ai_1.1.0`만 1.95GB).
  - 또 `tenzir/tenzir:main`(1.88GB)을 받아 `tenzir-node` 컨테이너를 만들었다. 하지만 `failed to set up container networking`으로 시작에 실패했다(Created 상태).
  - 그 결과 SOC의 Docker 이미지가 **16.9GB**가 됐다. 설계 때의 추정치는 5~6GB였다.
- **문제:** 버전이 고정되지 않은 다운로드(`tenzir:main`, 앱 최신본)는 재현성을 해친다. 다운로드 양과 Docker Hub 요청도 늘어난다.
- **원인 조사 (소스 확인, 사용자 결정 "조사 후 줄이기"):**
  - Tenzir: orborus v2.3.0(`orborus.go`)은 `SHUFFLE_SKIP_PIPELINES`가 **비어 있으면** 파이프라인을 기본으로 켠다(`SKIP_PIPELINES=false`, `PIPELINE_ENABLED=true`로 설정). 그러면 Sigma 규칙을 자동으로 받고, `tenzir/tenzir:main`으로 `tenzir-node`를 배포하며, 실패하면 약 5초마다 다시 시도한다. `SHUFFLE_SKIP_PIPELINES=true`와 `SHUFFLE_PIPELINE_ENABLED=false`를 함께 주면 배포·점검·Sigma 다운로드가 모두 꺼진다.
  - 기본 앱: 백엔드(`main.go`)는 DB에 앱이 **10개 미만일 때만** `SHUFFLE_APP_DOWNLOAD_LOCATION`을 clone해서 앱을 등록한다. 비워 두어도 기본값(GitHub python-apps)을 쓰므로 끌 수 없다. 목록을 줄이려면 필요한 앱만 담은 저장소(포크)를 따로 만들어 그 주소를 넣어야 한다.
- **해결:**
  1. `soc/shuffle/docker-compose.yml.j2`의 orborus `environment`에 `SHUFFLE_SKIP_PIPELINES=true`, `SHUFFLE_PIPELINE_ENABLED=false`를 넣었다(`env_file`보다 우선).
  2. shuffle 역할에 이전 설치의 잔재를 지우는 작업 2개를 넣었다: `tenzir-node` 컨테이너(있을 때만), `tenzir/tenzir:main` 이미지. 없으면 changed=0.
     - 함정: `docker rm -f`는 **없는 컨테이너에도 종료 코드 0**을 돌려준다. 처음에 `rc == 0`을 changed 조건으로 써서 재실행 때 changed=1이 나왔다. 먼저 `docker ps -aq --filter name=^tenzir-node$`로 확인하도록 고쳤다.
  3. `verify-shuffle.sh`에 검사 3개 추가(13개): orborus 환경변수, Tenzir 컨테이너·이미지 없음, orborus 로그에 Tenzir pull 없음. 별도 점검 스크립트 `scripts/guest/check-tenzir-gone.sh`.
  4. 기본 앱 이미지(`frikky/shuffle:*`, 약 7.1GB)는 **유지**한다. 이유: 자동 방어 흐름에 `shuffle-tools`, `http`가 필요하다. 지워도 앱을 실행할 때 다시 빌드된다. 포크 저장소를 만들어 관리하는 비용이 더 크다. 루트 FS는 61GB라 공간도 충분하다.
- **결과:** 1차 실행 changed=4, 재실행 **changed=0**. `verify-shuffle.sh` **13/13 PASS**. orborus가 2분 넘게 돌아도 Tenzir 컨테이너·이미지 0개, pull 0건. 이미지 합계 16.96GB → **15.08GB**. 메모리 변화는 거의 없다(Tenzir는 시작하지 못했으므로). 화면: `05-20` ~ `05-23`.
- **원클릭 반영:** 새로 설치하면 처음부터 Tenzir를 받지 않는다. 기본 앱은 여전히 GitHub에서 clone되고 빌드된다(약 10분, 인터넷 필요). 오프라인 묶음(TS-019 (a))을 만들 때는 `frikky/shuffle:*` 이미지도 넣어야 한다.

### TS-021 PowerShell 5.1에서 `vagrant ... 2>&1`이 빨간 오류(NativeCommandError)를 출력함
- **증상:** 프로필 출력 기능을 넣은 뒤 `vagrant status 2>&1 | Select-Object ...`를 실행하면, 첫 줄 `[range] profile=...` 주위에 `NativeCommandError`가 빨간 글씨로 찍혔다. 명령 자체는 정상으로 끝났다.
- **원인:** Vagrantfile은 프로필 줄을 **stderr**로 출력한다. stdout으로 내면 `vagrant ssh-config` 같은 기계용 출력이 깨지기 때문이다. Windows PowerShell 5.1은 `2>&1`로 합친 네이티브 프로그램의 stderr 줄을 ErrorRecord로 감싸서 오류처럼 보여 준다.
- **해결:** 리디렉션하지 않으면 그냥 한 줄로 보인다. 로그를 남길 때는 `vagrant ... 2>&1 | ForEach-Object { "$_" }`로 문자열로 바꾼다. setup.ps1도 이 방식으로 쓴다.
- **같은 날 재발한 TS-002:** `vagrant ssh -c '... --format "{{.Name}}"'`에서 안쪽 큰따옴표 때문에 또 깨졌다. 큰따옴표가 필요한 명령은 `scripts/guest/*.sh` 파일로 만든다(`check-tenzir-gone.sh`, `soc-mem.sh`).
- **5d에서 또 재발:** Rocky에서 awk의 `{print}`가 들어간 명령이 깨졌다. 타깃에는 공유 폴더가 없으므로 `vagrant upload ../scripts/guest/agent-mem.sh /tmp/agent-mem.sh rocky`로 올려서 실행했다. **원클릭 규칙: VM 안에서 따옴표가 두 겹 이상 필요한 명령은 모두 스크립트 파일로 만든다.**

### TS-022 검증 검사가 "빈 값 = 빈 값"으로 통과할 수 있었음
- **발견:** `verify-agents.sh`의 "에이전트 버전 = 매니저 버전" 검사가 PASS로 나왔다. 그런데 두 값을 각각 명령 치환으로 구해서 비교하는 방식이라, 두 명령이 모두 실패해 빈 문자열이 나와도 같다고 판정된다.
- **해결:** 두 값을 먼저 변수에 담아 출력하고(`v4.14.11 / v4.14.11`), 비교 전에 `[ -n "$AGT_V" ]`로 비어 있지 않은지 확인하도록 고쳤다.
- **교훈:** PASS 판정만 보지 말고, 비교한 실제 값을 출력에 남긴다. 그래야 증거 화면만 보고도 검사가 제대로였는지 알 수 있다.

### TS-023 공유 폴더를 꺼도 호스트가 계속 제공함 (Kali·타깃에서 soc/secrets 노출)
- **발견 경위:** Kali의 `/vagrant` 공유를 막는 작업 중에 발견했다.
  1. 처음에는 Kali에 `scripts/`만 읽기 전용(`mount_options: ["ro"]`)으로 공유했다. 그런데 `ro`는 게스트 안의 마운트 옵션일 뿐이다. 호스트 쪽 `.vmx`는 `writeAccess = "TRUE"`였고, Kali의 root가 `vmhgfs-fuse .host:/-vagrant-scripts <dir> -o rw`로 다시 마운트하자 쓰기가 됐다. SOC는 이 스크립트를 root로 실행하므로 **Kali → SOC 권한 상승 경로**가 생긴다.
  2. 더 큰 문제가 있었다. 5d에서 `synced_folder ..., disabled: true`로 끈 **Rocky의 공유도 `.vmx`에 그대로 남아 있었다**(`sharedfolder0.hostpath = 저장소 루트`). Rocky의 root가 직접 마운트하니 `soc/secrets` 12개 파일을 읽을 수 있었고, 저장소 전체에 쓸 수도 있었다.
  - 5d에서는 게스트 안의 마운트(hgfs 0개, `/vagrant` 비어 있음)만 보고 "공유 해제"로 판단했다. **이 판단은 틀렸다.** 호스트가 무엇을 제공하는지(`vmware-hgfsclient`)는 확인하지 않았다.
- **원인:** Vagrant는 synced folder를 끄면 게스트에서 마운트만 하지 않는다. 이미 `.vmx`에 써 둔 공유 항목은 지우지 않는다. VMware HGFS의 읽기·쓰기 권한은 게스트 마운트 옵션이 아니라 호스트(`.vmx`) 설정으로 정해진다.
- **해결:**
  1. Vagrantfile에서 SOC가 아닌 VM(Kali, 타깃)은 `.vmx`에서 HGFS 자체를 끈다: `isolation.tools.hgfs.disable = TRUE`, `sharedfolder.maxnum = 0`, `sharedfolder0.present/enabled = FALSE`, `hgfs.maprootshare/linkrootshare = FALSE`. `vagrant reload`로 적용된다.
  2. Kali는 공유 대신 `vagrant up`/`provision` 때마다 `scripts/`를 **복사**한다(file 프로비저너 + root 소유, `run: "always"`). 경로는 `/vagrant/scripts` 그대로라 기존 명령을 바꿀 필요가 없다. Kali가 자기 복사본을 고쳐도 호스트 원본과 SOC에는 영향이 없다.
  3. 검사 스크립트 `test-hgfs-remount.sh`(root로 직접 마운트 시도)와 `check-kali-share.sh`(6개 검사)를 추가했다.
- **결과:**
  - Rocky와 Kali에서 root로도 "shares offered: none", `.host:/` 마운트가 거부된다.
  - Kali 점검 6/6.
  - Rocky 에이전트는 정상 동작한다.
  - 복사된 스크립트로 다시 공격했을 때 탐지 7/7.
  - 화면: `05-29` ~ `05-31`.
- **노출 기간:** 5d(타깃 공유 해제)부터 이번 조치까지 같은 날 몇 시간이다. 그 사이 Rocky에 접근한 것은 이 작업의 SSH 공격(실패 32회)과 점검뿐이다. 실습망은 host-only로 격리돼 있다. `soc/secrets`의 비밀번호는 바꾸지 않았다. 바꾸려면 파일을 지우고 `vagrant provision soc`를 실행하면 되지만, 인증서·해시도 같이 다시 만들어야 하므로 별도로 판단한다.
- **원클릭 반영:** 처음부터 이 Vagrantfile로 만든 VM은 공유 항목이 생기지 않는다. 기존 VM은 `vagrant reload <kali|rocky|ubuntu>`가 필요하다. **검증 규칙: 공유를 막았는지는 게스트 마운트가 아니라 게스트 root의 `vmware-hgfsclient` 결과로 확인한다.**

### TS-024 Shuffle API 키가 36자(UUID)가 아니면 거부됨
- **발견:** 저장해 둔 32자 hex 키로 Shuffle API를 부르니 `{"success": false}`가 돌아왔다. 백엔드 로그: `Apikey must be at least 36 characters long (UUID)`.
- **원인:** Shuffle은 API 키를 UUID 형식(36자)으로만 받는다. 기본 키는 admin 사용자가 **처음 생성될 때 한 번만** 적용되므로, `.env`에 32자 키를 넣어도 그 키로 바뀌지 않는다.
- **해결:** shuffle 역할에서 32자 hex를 8-4-4-4-12 형태로 만들어 쓰고, 그래도 거부되면 admin으로 1회 로그인 → `GET /api/v1/generateapikey`로 새 키를 받아 `soc/secrets/shuffle_api_key`에 저장하고 그 키를 쓴다. 역할이 키를 소문자로 저장하므로 스크립트도 소문자로 맞춘다(`tr A-F a-f` / `.lower()`).

### TS-025 Shuffle 워크플로가 EXECUTING에서 멈춤 (워커가 뜨지 않음)
- **발견:** 웹훅은 `{"success": true, execution_id}`를 돌려주는데 실행이 WAITING까지 가지 않고 EXECUTING에 머물렀다. orborus 로그: `This node is not a swarm manager`, `network shuffle_swarm_executions not found`, `Worker dispatch timeout`.
- **원인:** upstream compose의 `SHUFFLE_SWARM_CONFIG=run`은 워커를 Docker Swarm 서비스로 띄운다. 이 SOC는 swarm 노드가 아니라서 워커가 생성되지 않았다.
- **해결:** `soc/shuffle/docker-compose.yml.j2`에서 그 환경변수를 지웠다(=classic 모드). orborus가 실행마다 워커 컨테이너를 하나씩 띄운다. 조치 후 `worker-<exec>` 컨테이너가 뜨고 실행이 WAITING(승인 대기)까지 진행됐다.
- **주의:** orborus를 새로 띄우면 이전 orborus의 리더 락이 풀릴 때까지 `Orborus UUID mismatch`가 몇 분간 나온다. 정상이며 곧 큐를 넘겨받는다.

### TS-026 매니저를 restart만 하면 새 `<integration>`이 반영되지 않음
- **발견:** soar 역할이 `wazuh_manager.conf`에 Shuffle 연동 블록을 넣고 `docker compose restart wazuh.manager`를 했는데, 공격해도 Shuffle로 경보가 오지 않았다. 컨테이너 안 `ossec.conf`에는 `<integration>`이 0개였고 `wazuh-integratord`는 `Remote integrations not configured`로 종료돼 있었다.
- **원인:** 매니저는 마운트된 `/wazuh-config-mount/etc/ossec.conf`를 **엔트리포인트가 실행될 때만** `/var/ossec/etc/ossec.conf`로 복사한다. `docker compose restart`는 프로세스만 재시작할 뿐 엔트리포인트의 복사를 다시 하지 않는다.
- **해결:** soar 역할에서 `docker compose up -d --force-recreate wazuh.manager`로 바꿨다(연동 블록이 바뀐 경우에만). 재생성 후 컨테이너 안 블록 1개, `wazuh-integratord: Enabling integration for: 'shuffle'`를 확인했다.
- **참고:** wazuh 역할의 등록 비밀번호용 restart는 첫 프로비저닝에서 `up`이 컨테이너를 새로 만들 때(=엔트리포인트 복사됨) 외에는 돌지 않으므로 이 문제에 걸리지 않는다.

### TS-027 OS별 차단 분기 — Shuffle 브랜치 조건 제약과 Windows 경보 IP
- **발견:** 승인 후 OS별로 Active Response를 고르려 했는데(리눅스 firewalld-drop / Windows netsh), 처음엔 Windows 공격도 firewalld-drop로 잘못 흘러갔고, 차단 명령의 공격자 IP가 비어 있었다.
- **원인 1(분기):** Shuffle 브랜치 조건에서 `os.platform` 배열에 `.0.` 인덱스를 쓰면 값을 못 잡아 `equals windows`가 항상 거짓이 됐다. `does not contain` 연산자는 동작하지 않고, 한 브랜치에 OR로 여러 조건을 넣어도 Shuffle이 하나만 남긴다(고유 id를 줘도 마찬가지).
- **원인 2(IP):** Windows 4625 경보에는 `data.srcip`가 없다. 공격자 IP는 `data.win.eventdata.ipAddress`에 있다. 그래서 ML 집계·netsh 차단이 빈 IP를 받았다.
- **해결(분기):** 각 브랜치에 서로 겹치지 않는 필드로 `contains` 한 개씩만 쓴다 — Windows는 `...affected_items.#.os.platform` contains `windows`, 리눅스는 `...affected_items.#.os.uname` contains `Linux`(배열 전체는 `.#.`로 접근). 리눅스 `os.uname`은 `Linux |range-rocky |...` 형식이라 안정적이다.
- **해결(IP):** ML API(`score`)와 워크플로가 `data.srcip`와 `data.win.eventdata.ipAddress`를 둘 다 받아 쓰도록 했다(`effective_ip = srcip or winip`, 인덱서 질의도 두 필드 should). `features.py`의 사용자 추출도 `data.win.eventdata.targetUserName`을 읽는다.
- **검증:** 에이전트 002(Windows) → block_win(netsh, error 0), 에이전트 001(Rocky) → block_linux(firewalld-drop). 반대쪽 노드는 각각 SKIPPED. 워크플로 정의를 바꾸면 `WF_VERSION`을 올려 `import`가 웹훅 ID 유지한 채 갱신한다.
- **참고:** `netsh`·`firewalld-drop` 둘 다 매니저 기본 `ossec.conf`에 이미 있는 명령이라 매니저 설정 변경이 필요 없다. netsh.exe AR 바이너리는 Windows 에이전트에 기본 포함된다.

### TS-028 원클릭 검증이 시나리오와 무관하게 range-rocky만 확인함
- **발견:** `setup.ps1 -Scenario B` 원클릭 E2E에서 `verify-agents.sh`만 FAIL(`range-rocky registered and Active`). 나머지(verify-wazuh 8/8, verify-shuffle 13/13, win 기동·에이전트, ping)는 모두 통과.
- **원인:** `verify-agents.sh`는 `[agent]` 인자를 받는데 `setup.ps1`이 인자 없이 호출해 **항상 range-rocky**를 확인했다. 시나리오 B는 사전 점검에서 rocky를 halt하므로 rocky는 Disconnected, 실제 타깃 range-win(002)은 Active였다. 즉 레인지는 정상이고 검증 범위가 틀렸다.
- **더 근본적인 문제:** `verify-agents.sh`의 공격 탐지 검사(SSH 공격 감지 등)가 시나리오 A에서 통과한 것은 앞서 수동으로 돌린 공격의 **잔존 데이터** 때문이었다. `setup.ps1`은 공격을 돌리지 않으므로, 공격 이력이 없는 학생 노트북에서는 이 검사가 실패할 수 있었다.
- **해결:**
  - `setup.ps1` step 5가 시나리오 타깃 에이전트(`range-rocky`/`range-win`)를 `verify-agents.sh`에 넘긴다.
  - `verify-agents.sh`에 `ready` 모드 추가 — 연결·건강성만 확인(등록 비밀번호·authd·Active·버전 일치·인덱서로 경보 유입), 공격 의존 검사는 SKIP. 원클릭은 `ready`를 쓰고, 공격 포함 전체 검증(stage-15 수동)은 기존 `full` 모드 그대로.
- **검증:** 수정 후 시나리오 A·B 원클릭 E2E 모두 exit 0. B: verify-agents 5/5(range-win Active, 공격 검사 SKIP). 화면 `10-01`(A)·`10-02`(B).

---

## D. 설계 결정 기록 (왜 이렇게 했는가)

| 결정 | 이유 |
|---|---|
| Kali는 공식 box 사용 | 재현성. 학생 노트북에 기존 VM이 없어도 동일하게 만들 수 있다 |
| `linked_clone = false` | box가 느린 디스크에 있을 때 linked clone은 계속 원본을 읽는다. full clone은 VM 디스크 전체가 빠른 디스크에 생긴다 |
| 모든 VM `autostart: false` | RAM 제약. 시나리오 단위로만 켠다 |
| 호스트 환경변수 대신 `env.ps1` | 빌린 노트북이나 학생 노트북의 시스템 설정을 바꾸지 않기 위해 |
| box 버전 고정 | 시간이 지나도 같은 결과를 얻기 위해 |
| 증거 화면은 로그를 그린 PNG | 바탕화면을 캡처하면 개인 정보가 찍힐 수 있다 |
| Ansible은 VM 안(ansible_local), `ansible.builtin`만 사용 | Windows 호스트에 설치할 것이 없고, 외부 컬렉션 버전 차이로 깨질 일이 없다 |
| `ansible-core` 2.17.14 고정 | Ubuntu 22.04의 Python 3.10을 지원하는 마지막 계열 |
| 서비스 포트는 실습망 IP에만 바인딩 | NAT(관리망) 쪽에는 열지 않는다. OpenSearch 9200은 어디에도 노출하지 않는다 |
| 비밀번호는 첫 실행 때 무작위 생성 → `soc/secrets/` | 학생마다 다른 비밀번호. 기본 비밀번호(SecretPassword 등)를 쓰지 않는다. git에서 제외 |
| bcrypt 해시는 Wazuh 인덱서 이미지의 `hash.sh`로 생성하고 파일로 보관 | 호환성이 보장되고, 재실행할 때 해시가 바뀌지 않는다(멱등성) |
| 타깃 에이전트는 셸 프로비저너로 설치 (Ansible 아님) | 타깃 VM에 Ansible을 설치하지 않아도 된다(Rocky 8은 Python 3.11이 필요하고, lite에서는 1GB뿐). 스크립트 하나로 rpm과 deb를 모두 처리한다 (사용자 결정) |
| 에이전트 등록에 비밀번호 사용 | upstream은 누구나 등록할 수 있다. 공격자 VM(Kali)이 같은 망에 있으므로 가짜 에이전트 등록을 막는다 (사용자 결정) |
| Kali·타깃 VM에는 호스트 폴더를 전혀 주지 않음 (`.vmx`에서 HGFS 끔) | 타깃은 실습에서 공격당하는 VM이고, Kali는 공격자다. 공유 폴더가 있으면 `soc/secrets`가 노출되고, SOC가 root로 실행하는 스크립트를 바꿀 수 있다. 게스트의 `disabled`·`ro`만으로는 막을 수 없었다(TS-023). 등록 비밀번호는 호스트가 환경변수로, Kali 스크립트는 복사로 전달한다 |
| 에이전트는 타깃에만 (Kali 제외) | Kali는 공격자다. 모니터링하면 잡음이 늘고 메모리를 더 쓴다 (사용자 결정) |
| 에이전트 버전 = 매니저 버전, 업그레이드 차단 | 에이전트가 매니저보다 새 버전이면 연결되지 않는다. rpm은 저장소를 끄고, deb는 `apt-mark hold` |
| ML 모델은 합성 데이터로 이미지 빌드 때 학습 (시드 고정) | 실습 환경에는 실제 정상 트래픽 기록이 없다. 빌드 때 학습하면 모델 파일을 저장소에 넣지 않아도 누구나 같은 모델을 얻는다 |
| ML API가 인덱서를 직접 조회 | Shuffle은 출발지 IP만 넘기면 된다. 5분 창의 특징을 Shuffle 워크플로에서 계산하지 않아도 된다 |
| AI 요약 대신 규칙 기반 보고서 | 사용자 결정(시간 제약). 무료 LLM 의존과 외부 전송도 없어진다 |
| 접근통제(Keycloak+Vault)는 기본 off + 플래그 on | lite SOC 6GB는 이미 빠듯하다(여유 ~2.2GB, 실측 E.6). Keycloak JVM이 ~0.5–0.7GB를 더 쓰므로 모든 VM 동시 기동은 무리. 끄면 두 역할이 skip돼 기존 동작·멱등성이 그대로다(바이트 단위 무변경) |
| Vault를 소비자(스크립트)에 넣되 파일 폴백 유지 | 기존 파일 생성 로직을 소스 오브 트루스로 두고 Vault에 시드(additive). 스크립트는 `VAULT_ADDR/TOKEN` 있으면 Vault, 없으면 파일. off 경로와 멱등성이 깨지지 않는다 |
| 타깃 취약점 주입은 공개 레포에 넣지 않음 | 공개 레포는 인프라+방어(블루팀)만. Keycloak/Vault는 블루팀 기술이라 공개 레포가 맞다. 공격 타깃 취약점은 비공개 전략 레포 전용 |

---

## E. 최소 사양과 경량 프로필 (사용자 결정, 2026-12-04)

원클릭 스크립트는 **두 가지 프로필**로 만든다. 수업을 듣는 학생 노트북은 대부분 16GB이기 때문이다.

### E.1 사양 (안)

| 프로필 | CPU | RAM | 디스크 여유 | 비고 |
|---|---|---|---|---|
| **lite** | 4코어 8스레드 + VT-x | 16 GB | 약 80 GB (SSD 권장) | 대부분의 학생 노트북 |
| **standard** | 4코어 8스레드 이상 | 24 GB 이상 | 120 GB 이상 | 이 노트북(23.7GB)이 기준선 |

- CPU가 4스레드라면 SOC vCPU를 2로 줄인다.

### E.2 근거

- **메모리:** 16GB 노트북에서는 앱을 다 닫아도 Windows가 3.5~5GB를 쓴다. 여기에 VMware 오버헤드가 붙으므로 VM에 줄 수 있는 메모리는 약 10GB다.
  - 지금 시나리오 A의 할당량은 12.5GB다(SOC 9 + Kali 2 + Rocky 1.5). 16GB 노트북에서는 들어가지 않는다.
- **디스크 실측:** box 캐시 18.9GB, VM 3대 31.4GB(soc 11.5 / kali 16.9 / rocky 3.0)
- **디스크 추정:** SOC 컨테이너 이미지 약 6GB, 로그 약 10GB, Windows VM과 ISO 약 30GB
  - 합계: 시나리오 A만 약 70GB, Windows 포함 약 100GB
  - VM을 만든 뒤 box를 지우면 19GB를 아낄 수 있다. 대신 VM을 다시 만들 때 box를 다시 받아야 한다.

### E.3 프로필별 VM 메모리 (안)

| VM | standard | lite |
|---|---|---|
| SOC | 9 GB / vCPU 4 | 6 GB / vCPU 4 (4스레드 CPU면 2) |
| Kali | 2 GB / vCPU 2 | 1.5 GB / vCPU 2 |
| 타깃 (Rocky/Ubuntu) | 1.5 GB / vCPU 1 | 1 GB / vCPU 1 |
| 합계 (시나리오 A) | 12.5 GB | **8.5 GB** |
| Windows 타깃 (시나리오 B) | 3 GB | Server Core 2 GB 검토 |

**결정 (2026-12-04, 사용자 승인):** lite에서도 Wazuh와 Shuffle을 함께 띄운다. 두 JVM 힙을 줄이고(Wazuh 인덱서 768m, Shuffle OpenSearch 512m), `RANGE_SHUFFLE=off`로 끌 수 있게 했다. 실측 결과는 E.6. 아래는 결정 전의 검토 내용이다.

(결정 전) lite의 SOC 6GB에서는 Wazuh와 Shuffle을 동시에 띄우기 어렵다(OpenSearch 2개).
- 후보 1: lite에서는 Shuffle을 실습할 때만 켠다(Wazuh와 번갈아 사용).
- 후보 2: 승인 단계를 경량 방식으로 대체한다. 예를 들어 OpenSearch가 없는 간단한 승인 웹훅이다.
- 결정 방법: 5b(Wazuh)와 5c(Shuffle) 단계에서 `docker stats`로 실제 메모리를 잰 뒤 정한다.

### E.4 구현 방향

| 위치 | 내용 |
|---|---|
| Vagrantfile | `RANGE_PROFILE`(lite/standard) 값에 따라 VM별 mem과 cpus를 고른다. 지금의 `RANGE_SOC_MEM`은 프로필 값을 덮어쓰는 용도로 유지한다 |
| setup.ps1 사전 점검 | 호스트 RAM을 감지해서 프로필을 추천한다(사용자가 강제 지정할 수도 있다). CPU 스레드 수, VT-x, 디스크 여유, VMware 버전도 확인한다 |
| Ansible 변수 | 프로필별로 인덱서 힙, 컨테이너 mem_limit, Shuffle 활성화 여부를 나눈다 (`ansible/vars/profile-lite.yml`, `profile-standard.yml`) |

### E.5 검증 계획

- **간접 검증:** 이 노트북(23.7GB)에서 lite 프로필로 시나리오 A를 띄운다. Wazuh 등 실제 부하를 건 상태에서 호스트 메모리 사용량을 측정한다.
  - 판정 기준: (Windows 사용량 + VMware 실사용량)이 16GB 노트북에서 감당할 수 있는 범위인지 본다. 기준은 약 14.5GB 이하로 둔다.
- 측정 시점: SOC 스택(Wazuh, 그리고 결정에 따라 Shuffle)이 완성된 뒤.
- **중간 측정 (5b, standard, SOC만 실행):**
  - 호스트 사용량 16.8 / 23.7 GB (Claude 앱 약 2.2 GB 포함)
  - SOC 게스트: used 2.26 GB, buff/cache 6.4 GB
  - Wazuh 컨테이너 합계 약 2.1 GB (indexer 1.42, manager 0.55, dashboard 0.17)
  - 해석: Wazuh 자체는 2.1 GB면 된다. lite의 SOC 6 GB 안에 Shuffle 몫으로 약 3 GB가 남는다(5c에서 실측). 단, VM의 호스트 비용은 할당량과 같으므로(TS-015) lite에서는 할당량 합계(8.5 GB)가 곧 호스트 부담이다.
- **5c 측정 (standard, Wazuh + Shuffle 동시 실행, 유휴 상태):**
  - 컨테이너 합계 약 3.95 GB: Shuffle OpenSearch 1.56, Wazuh indexer 1.44, manager 0.45, dashboard 0.17, Shuffle 나머지 0.22
  - SOC 게스트: used 4.17 GB, available 4.28 GB
  - 호스트: 사용 16.6 / 23.7 GB (SOC만 실행)
  - lite(SOC 6 GB)에 대한 해석: 컨테이너 3.95 GB + OS 약 0.3 GB = 약 4.3 GB이므로 **수치상으로는 동시 실행이 가능하다.** 여유는 약 1.5 GB다. 다만 탐지 부하가 있을 때나 Shuffle 앱 실행 컨테이너(실행당 수십~수백 MB)는 아직 측정하지 않았다.
- 결과는 이 섹션에 기록하고 E.1 사양을 확정한다.

### E.6 lite 간접 검증 결과 (2026-12-04, 이 노트북)

상세 표와 화면은 [06-profiles.md](06-profiles.md) (`06-01` ~ `06-06`).

- **순서:**
  1. VM을 모두 끄고 기준선을 쟀다.
  2. `RANGE_PROFILE=lite`로 `vagrant up soc --provision`을 실행했다.
  3. SOC 기본·Wazuh·Shuffle 검증을 돌렸다.
  4. `vagrant up kali rocky`.
  5. Kali에서 nmap 부하를 걸었다(격리망 안에서만).
  6. 호스트와 SOC 메모리를 쟀다.
  7. standard로 `vagrant reload soc --provision`해서 되돌렸다.
- **결과:**
  - 검증: lite에서 8/8, 8/8, 13/13. 재실행 changed=0. OOM 0건, 재시작 0회.
  - VM 비용: 호스트 사용량이 7.7 GB(VM 없음)에서 16.1 GB(lite 시나리오 A)로 늘었다. 증가분 8.4 GB는 할당량 8.5 GB와 같다.
  - SOC 게스트(6 GB): available 2.2 GB, 컨테이너 합계 3.07 GiB.
  - 가장 빠듯한 곳은 Shuffle OpenSearch(1.02/1.25 GiB, 81%)와 Wazuh 인덱서(1.14/1.5 GiB, 76%)다.
- **16 GB 판정 (추정):** Windows 3.5~5 GB(16 GB 노트북 실측 아님) + VM 8.5 GB + vmx 0.2 GB = 약 12.2~13.7 GB. 기준 14.5 GB 이하 → **E.1 lite 사양을 잠정 확정한다.**
- **남은 확인:** 실제 16 GB 노트북 측정, 5d 이후 에이전트 이벤트 부하, Shuffle 워크플로 실행, 시나리오 B.

## F. 문서 형식 규칙 (사용자 결정)

- 작업 중에 만드는 문서는 GitHub용 Markdown(`docs/*.md`)으로 쓴다. 문서 사이의 링크는 상대 경로로 넣는다.
- 스크린샷(`docs/screenshots/`)은 **GitHub 저장소에 올리지 않는다**(사용자 결정 2026-12-04). 문서에는 링크 대신 화면 번호(예: `05-20`)만 적는다. 화면은 작업한 노트북의 로컬 폴더에만 있다.
- **교수님께 제출할 최종 보고서는 HWP(.hwpx)** 로 만든다. .md와 스크린샷을 모아서 만든다.
  - hwpx는 ZIP + XML(OWPML) 구조다.
  - 변환 도구와 템플릿은 그 단계에서 제안하고 확인받는다.
- 최종 보고서에 **반드시 들어가야 할 것** (정해진 양식은 없음):
  1. **실습 환경과 버전:** 호스트 사양, 호스트 소프트웨어, box, VM, 컨테이너·도구 버전. [version-inventory.md](version-inventory.md)를 단계마다 갱신하고, 그 표를 그대로 쓴다.
  2. **하이퍼링크 목차:** 목차 항목을 누르면 해당 본문으로 이동해야 한다. hwpx의 제목 스타일·책갈피와 목차 링크로 구현한다. 생성 방식은 최종 단계에서 제안한다.