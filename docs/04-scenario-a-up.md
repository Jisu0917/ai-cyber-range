# 04. 시나리오 A VM 3대 동시 실행 (2026-12-04)

단계별 화면: [screenshots/README.md](screenshots/README.md)의 `04-01` ~ `04-11`

## 1. 실행 전 메모리 확보

| 시점 | 여유 RAM |
|---|---|
| 사용자가 앱 창을 닫은 직후 | 12.9 GB (`04-01`) |
| Steam·Epic 백그라운드 프로세스 종료 후 | **16.2 GB** (`04-02`) |

- 창을 닫아도 Steam과 Epic은 트레이에서 계속 실행된다.
- 사용자 승인을 받고 다음과 같이 정리했다. 자동 시작 설정은 바꾸지 않았다.
  - Steam: `steam.exe -shutdown`으로 정상 종료
  - Epic: `Stop-Process`로 프로세스 종료

```powershell
# 실습 전에 직접 할 때
& "C:\Program Files (x86)\Steam\steam.exe" -shutdown
Get-Process EpicGamesLauncher, EpicWebHelper, EOSOverlayRenderer*, EpicOnlineServicesUserHelper -ErrorAction SilentlyContinue | Stop-Process
```

## 2. 실행

```powershell
. ..\scripts\env.ps1
vagrant up soc kali rocky      # 실제로는 soc → kali → rocky 순서로 하나씩 실행하고 로그를 남겼다
```

| VM | 소요 | 비고 |
|---|---|---|
| soc | 1.8분 | 처음 생성 (box를 D:로 full clone) |
| kali | 3.5분 | 처음 생성. 디스크 약 15GB를 E:에서 D:로 복사 |
| rocky | 1.3분 | 03 단계에서 만들어 둔 VM을 켜기만 함 |

**경고(무시 가능):** `ethernet0.pcislotnumber ... automatically overwritten`
- box에 들어 있는 NIC 위치 설정을 Vagrant가 덮어쓴다는 안내다.
- 네트워크가 정상 동작하는 것을 확인했으므로 그대로 둔다.
- 앞으로 Vagrant 버전이 바뀐 뒤 네트워크가 안 잡히면, 경고에 나온 값을 Vagrantfile의 `v.vmx[...]`에 지정하면 된다.

## 3. 검증 결과

| VM | OS | vCPU | RAM 인식 | 실습망 (vmnet1) | 관리망 (NAT) | 루트 디스크 |
|---|---|---|---|---|---|---|
| soc | Ubuntu 22.04.5 | 4 | 8933 MB / 9216 | eth1 192.168.3.10 | eth0 .100.138 | **31 GB** (LVM) |
| kali | Kali Rolling 2026.2 | 2 | 1960 MB / 2048 | eth1 192.168.3.20 | eth0 .100.139 | 79 GB |
| rocky | Rocky 8.10 | 1 | 1274 MB / 1536 | ens224 192.168.3.31 | ens160 .100.137 | 61 GB |

**실습망 통신** (`04-10`, Kali에서 eth1로만 ping)

| 경로 | 결과 |
|---|---|
| Kali → SOC (.10) | 0% loss |
| Kali → Rocky (.31) | 0% loss |
| Kali → 호스트 (.1) | **100% loss** |

- Kali → 호스트가 막히는 것은 Windows 방화벽이 외부에서 들어오는 ICMP를 막는 기본 동작으로 보인다. 공격 VM이 호스트에 닿지 않는 편이 격리에 유리하므로 방화벽은 바꾸지 않는다.
- 호스트 → VM 방향은 통신된다(`03-08`). Wazuh 대시보드는 이 방향으로 접속한다.

**호스트 자원** (`04-11`, VM 3대 실행 중)

| 항목 | 값 |
|---|---|
| 여유 RAM | 12.1 GB |
| D: VM 폴더 | soc 11.5 GB, kali 16.9 GB, rocky 3.0 GB |
| D: 여유 | 146 GB |

- 여유 RAM이 12.1GB나 남는 이유: VMware는 VM에 준 메모리를 처음부터 다 잡지 않는다. 게스트가 실제로 쓰는 만큼만 늘려서 쓴다.
- 그래서 SOC에 Wazuh를 올려 9GB를 실제로 쓰기 시작하면 여유 RAM은 크게 줄어든다. 그 시점에 다시 측정한다.

## 4. 확인된 과제

1. **SOC 디스크가 31GB다.**
   - bento Ubuntu box는 64GB 디스크 중 절반만 루트 LVM에 할당해 둔다.
   - Wazuh 인덱서는 디스크를 많이 쓴다. 그래서 SOC 프로비저닝 단계에서 다음 작업을 제안할 예정이다.
     - 남은 볼륨 그룹 공간으로 `lvextend` 실행
     - 계획했던 120GB까지 디스크를 늘리는 방법 검토
2. **타깃 VM도 NAT로 인터넷에 나갈 수 있다.** Vagrant 관리용 NIC 때문이다. 프로비저닝이 끝난 뒤 차단하는 방안을 Ansible 단계에서 제안한다.
3. **Windows PowerShell 5.1에서 `vagrant ssh -c "..."`를 쓸 때 주의할 점**
   - 명령 안에 큰따옴표가 있으면 인자가 깨져서 `An invalid option was specified` 오류가 난다.
   - 원격 명령은 작은따옴표로 감싸고, 안에는 큰따옴표를 쓰지 않는다.

## 5. 끄기 / 다시 켜기

```powershell
. ..\scripts\env.ps1
vagrant halt soc kali rocky    # 정상 종료 (데이터 유지)
vagrant up soc kali rocky      # 다시 켜기 (복사 없이 1~2분)
```

2026-12-04 작업 종료 시 확인 결과 (`04-12`):
- 3대 모두 정상 종료됐다. `vagrant status`는 `not running`, `vmrun list`는 `Total running VMs: 0`이다.
- 호스트 여유 RAM은 16.4GB로 돌아왔다.
