# 07. 시나리오 B 타깃: Windows Server 2008 R2 (2026-12-04)

단계별 화면: [screenshots/README.md](screenshots/README.md)의 `07-01` ~ `07-05`

## 1. 결정

- 타깃 OS를 Windows Server 2016(한국어)에서 **2008 R2 SP1 Enterprise(영문)**로 바꿨다.
  - ISO를 이미 가지고 있다: `ISO\Windows Server 2008 R2 En.iso`, SHA256 `de0fbb5d…dec328`
  - RAM 1.5~2GB로 충분해서 lite 프로필에 유리하다.
  - 지원이 끝난 구버전이라 취약 타깃으로 적합하다.
- 공개 box가 없어서 **Packer로 ISO에서 직접 빌드**한다.
  - 결과물은 `_cache\boxes\win2008r2-vmware.box`이고, `range/win2008r2`로 등록한다.
- Windows ISO와 box는 재배포에 라이선스 제약이 있다. 학생들은 다음 중 하나로 준비한다.
  - 강사가 수업 내부용으로 배포하는 box를 받는다 (`prepare.ps1 -WindowsBox <경로>`)
  - 각자 ISO를 가지고 `scripts\build-win2008r2.ps1`을 실행한다.

## 2. 구성 파일

| 파일 | 역할 |
|---|---|
| `packer/win2008r2/win2008r2.pkr.hcl` | Packer 템플릿 (VMware 플러그인 **1.0.11 고정**, HW 19, LSI SAS, e1000, VNC 끔) |
| `packer/win2008r2/answer/Autounattend.xml` | 무인 설치: 디스크 파티션, 이미지 1번, `vagrant/vagrant` 계정, 자동 로그온 |
| `packer/win2008r2/scripts/enable-winrm.ps1` | 첫 로그온 때 WinRM(5985, Basic, 비암호화)을 연다. 실습망 전용 설정 |
| `scripts/build-win2008r2.ps1` | env.ps1 → `packer init` → `packer build` (`-AddBox`로 box 등록까지) |
| `scripts/guest/set-lab-ip-windows.ps1` | 실습망 고정 IP 설정 + ICMP 허용 (매 프로비저닝, 멱등) |
| `scripts/guest/install-wazuh-agent.ps1` | Wazuh 에이전트 MSI 설치·등록 (MSI는 호스트에서 받아 file 프로비저너로 넣는다) |
| `packer/win2008r2/test/Vagrantfile` | box 단독 검증용 (메인 Vagrantfile과 분리) |

## 3. 검증 결과

| 항목 | 결과 |
|---|---|
| Packer 빌드 | 성공, **18.5분**, box 4.24GB. OS = Windows Server 2008 R2 Enterprise SP1, PowerShell 2.0 |
| `vagrant up` (box에서 clone) | 5.7분. Tools가 없어도 IP 감지 OK, WinRM OK |
| 실습망 IP | 192.168.3.40 (고정, `set-lab-ip-windows.ps1`) |
| Wazuh 에이전트 4.14.11 | 등록 후 **Active** (`agent_control -l`: `range-wintest`) |
| 통신 | SOC(eth1) → .40: 0% 손실 / 호스트 → .40: 응답 / Windows → SOC: 응답 |

## 4. 트러블슈팅

### TS-W01 Packer VMware 플러그인이 Workstation 17.0.0을 거부함
- **증상:** `version verification failed: Requires VMware Workstation 17.6.0 or later; 17.0.0 installed`
- **원인:** VMware 플러그인 버전마다 요구하는 Workstation 버전이 다르다.
  - 2.x: 17.6 이상
  - 1.2.0: 17.5 이상
- **해결:** `required_plugins`에서 `version = "= 1.0.11"`로 고정했다.
  - 2.x는 하드웨어 버전 19 이상만 허용하므로, `version = "19"`로 지정했다.
- **자동화:** Workstation 버전이 17.6 이상인 학생도 1.0.11로 빌드할 수 있다. 플러그인 버전은 고정한 채로 둔다.

### TS-W02 Vagrant가 Windows 게스트의 두 번째 NIC에 고정 IP를 설정하지 못함
- **증상:** `Configuring secondary network adapters through VMware on Windows is not yet supported.` 메시지가 나오고, 실습망 NIC가 DHCP 주소(192.168.3.130)를 받는다.
- **해결:** `set-lab-ip-windows.ps1`을 shell 프로비저너로 실행한다.
  - 실습망 대역에 있는 어댑터를 WMI `EnableStatic`으로 `.40`에 고정한다.
  - WinRM은 NAT 어댑터로 포워딩된 포트를 쓰므로, 실습망 NIC를 바꿔도 세션이 끊기지 않는다.

### TS-W03 Windows 타깃이 ping에 응답하지 않음 (방화벽 규칙이 만들어지지 않음)
- **증상:** SOC → .40 ping이 100% 손실이다. 반면 Windows → SOC는 되고, TCP(에이전트) 연결도 정상이다. `netsh ... show rule`을 해 보면 규칙이 없다.
- **원인:** PowerShell에서 `netsh ... protocol=icmpv4:8,any`라고 쓰면, PowerShell이 쉼표를 배열 연산자로 해석한다. 그래서 인자가 `protocol=icmpv4:8`과 `any` 둘로 쪼개지고, netsh가 실패한다. 출력을 `Out-Null`로 버렸기 때문에 실패가 드러나지 않았다.
- **해결:** `'protocol=icmpv4:8,any'`처럼 작은따옴표로 감쌌다. `enable-winrm.ps1`과 `set-lab-ip-windows.ps1` 모두 고쳤다.
  - 현재 box는 수정 전 버전으로 빌드됐다. 하지만 `set-lab-ip-windows.ps1`이 매번 규칙을 확인하고 없으면 만들기 때문에 다시 빌드할 필요는 없다.
- **교훈:** 네이티브 명령에 쉼표가 들어간 인자를 넘길 때는 반드시 따옴표로 감싼다. 실패를 `Out-Null`로 숨기지 않는다.

### 참고: 2008 R2는 TLS 1.2와 `Invoke-WebRequest`가 없다
- PowerShell 2.0과 .NET 3.5뿐이라서, VM 안에서 HTTPS로 다운로드하기 어렵다.
- 그래서 에이전트 MSI는 호스트에서 받는다: `_cache\downloads\wazuh-agent-4.14.11-1.msi`, Authenticode 서명 Valid.
- 받은 MSI는 Vagrant file 프로비저너로 VM에 복사한다.

## 4b. 시나리오 B 공격·탐지 검증 (Kali → Windows)

단계별 화면: `screenshots/09-01` ~ `09-03`

| 항목 | 결과 |
|---|---|
| 에이전트 OS | `range-win` os.platform = **windows** (SOAR의 netsh 분기 조건) |
| 공격 | Kali(192.168.3.20)에서 `.40` Administrator에 SMB 로그인 반복 실패 (`attack-smb-bruteforce.sh`, nxc) |
| 탐지 | Windows 4625 다수 → 규칙 **60122**(개별 실패, level 5), **60204**(Multiple Windows Logon Failures, **level 10**) |
| SOAR 연동 | 60204가 메인 세션의 SOAR integration rule_id에 포함됨 → 승인→차단 흐름 대상 |

### TS-B01 Windows 로그온 실패 경보에 `srcip`가 없음 (차단 대상 IP 누락)
- **증상:** 규칙 60204/60122 경보에 `data.srcip` 필드가 없다. 공격자 IP(192.168.3.20)는 `data.win.eventdata.ipAddress`에만 있다 (`workstationName=RANGE-KALI`).
- **영향:** Wazuh 표준 Active Response(netsh, firewalld-drop)는 경보의 `srcip`로 차단 대상을 정한다. Windows 경보에는 이 필드가 없어서, netsh에 차단할 IP가 전달되지 않을 수 있다. (리눅스 공격은 경보에 srcip가 있어 firewalld-drop이 정상 동작했다.)
- **해결 방향(메인 세션 담당):** SOAR 워크플로가 Windows 분기일 때 `win.eventdata.ipAddress`를 꺼내 AR 호출에 명시적으로 넘기거나, Windows 로그온 실패 경보에서 그 값을 `srcip`로 복사하는 규칙을 추가한다.
- **상태:** 이 처리가 반영되기 전까지 시나리오 B의 netsh 차단 E2E는 보류. 승인(soar-approve.sh)과 AR은 아직 실행하지 않았다.

## 5. 메인 Vagrantfile에 추가할 "win" 머신 (메인 세션 담당)

```ruby
# role: :target 공통 처리(리눅스 에이전트 sh)와 분리한다
w.vm.box          = "range/win2008r2"
w.vm.guest        = :windows
w.vm.communicator = "winrm"
w.winrm.username  = "vagrant"; w.winrm.password = "vagrant"
w.winrm.transport = :plaintext; w.winrm.basic_auth_only = true
w.vm.boot_timeout = 600
w.vm.synced_folder "..", "/vagrant", disabled: true
w.vm.network "private_network", ip: "#{LAB_NET}.40", netmask: "255.255.255.0"
# provider: memsize standard 2048 / lite 1536, numvcpus 2, HGFS 끄기(.vmx) 공통 규칙 적용
w.vm.provision "lab-ip", type: "shell", path: "../scripts/guest/set-lab-ip-windows.ps1", env: { "LAB_IP" => "#{LAB_NET}.40" }
w.vm.provision "file",  source: "<lab>/_cache/downloads/wazuh-agent-4.14.11-1.msi", destination: "C:\\Windows\\Temp\\wazuh-agent.msi"
w.vm.provision "wazuh-agent", type: "shell", path: "../scripts/guest/install-wazuh-agent.ps1",
  env: { WAZUH_MANAGER, WAZUH_REGISTRATION_PASSWORD, WAZUH_AGENT_VERSION, WAZUH_AGENT_NAME => "range-win" }
```
