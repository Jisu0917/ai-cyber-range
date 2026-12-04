# 03. Vagrantfile 작성과 첫 VM(Rocky 타깃) 검증 (2026-12-04)

## 1. 실습망 설계

기존 VMware 가상 네트워크를 읽기만 해서 확인했다. 새 어댑터는 만들지 않았고, 호스트 네트워크 설정도 바꾸지 않았다.

| vmnet | 종류 | 서브넷 | DHCP 범위 | 용도 |
|---|---|---|---|---|
| vmnet1 | host-only | 192.168.3.0/24 (호스트 .1) | .128–.254 | **실습망** (공격 트래픽) |
| vmnet8 | NAT | 192.168.100.0/24 (GW .2) | .128–.254 | Vagrant 관리용 (ssh, 패키지 설치) |

- 기존 VM(Kali 2018/2025, Metasploitable 등)은 모두 NAT만 쓴다. vmnet1을 쓰는 VM은 없다.
- 실습 VM의 고정 IP는 DHCP 범위 밖으로 잡았다: SOC `.10`, Kali `.20`, Ubuntu `.30`, Rocky `.31`. Windows는 나중에 `.40` 예정이다.
- **격리 관련 주의:** Vagrant는 첫 번째 NIC로 NAT를 반드시 요구한다. 그래서 지금은 타깃 VM도 인터넷에 나갈 수 있다. 프로비저닝이 끝난 뒤 타깃의 NAT를 차단하는 하드닝은 Ansible 단계에서 제안할 예정이다.

## 2. Vagrantfile (`vagrant/Vagrantfile`)

- 4대 모두 `autostart: false`로 둔다. 그냥 `vagrant up`만 쳐도 아무것도 켜지지 않는다. 시나리오마다 켤 VM을 이름으로 지정한다. 예: `vagrant up soc kali rocky`
- `linked_clone = false`: box는 느린 외장 HDD(E:)에 있다. linked clone을 쓰면 원본 디스크를 계속 E:에서 읽게 된다. full clone을 쓰면 전체 디스크가 D:에 만들어진다.
- 저장소 전체(`..`)를 게스트의 `/vagrant`에 공유한다. 나중에 ansible_local에서 쓰기 위해서다.
- SOC 메모리는 기본 9GB이고, `$env:RANGE_SOC_MEM`으로 바꿀 수 있다.

## 3. 오류: `vmrun start` → "The operation was canceled"

단계별 화면(로컬 `docs/screenshots/`, 저장소 제외): `03-03-rocky-up-fail.png`, `03-04-cause-hw-version.png`, `03-05-fix-vagrantfile.png`

- **증상:** 클론은 D:에 정상적으로 만들어졌다. 그런데 `Starting the VMware VM...` 단계에서 실패했다. vmware.log 파일도 생기지 않았다. 즉 VM 프로세스가 아예 시작되지 않았다.
- **원인:** bento box의 `.vmx`에 `virtualhw.version = "21"`이 들어 있다. 21은 Workstation 17.5 이상용 하드웨어 버전이다. 설치된 **Workstation 17.0.0은 20까지만 지원한다.** Kali box는 버전 8이라 영향이 없다.
- **해결:** Vagrantfile에서 bento 계열 VM에만 `v.vmx["virtualHW.version"] = "20"`을 지정했다. 플러그인이 부팅할 때마다 vmx에 이 값을 적용한다. box 원본은 수정하지 않았다.
- **참고:** VMware를 17.5 이상으로 업데이트해도 해결된다. 하지만 빌린 노트북이라 시스템 소프트웨어는 바꾸지 않았다.

## 4. 재시도 결과: 성공

단계별 화면(로컬 `docs/screenshots/`, 저장소 제외): `03-06-rocky-up-success.png`, `03-07-rocky-guest-check.png`, `03-08-rocky-host-check.png`

| 검증 항목 | 결과 |
|---|---|
| `vagrant up rocky` | exit 0, 1.4분 (클론은 이미 만들어진 상태) |
| OS | Rocky Linux 8.10 (Green Obsidian), hostname `range-rocky` |
| 리소스 | vCPU 1, RAM 1274 MB 인식 (vmx `memsize=1536`, 차이는 커널 예약분) |
| VM 위치 | `D:\security-lab-vms\d3a3ddfe-…` (3.04 GB) → **`VAGRANT_VMWARE_CLONE_DIRECTORY`가 동작함** |
| 하드웨어 버전 | vmx `virtualhw.version = "20"` |
| 실습망 | `ens224` = 192.168.3.31/24 (vmnet1). 호스트에서 ping 응답 0 ms |
| 관리망 | `ens160` = 192.168.100.137 (vmnet8 NAT, 기본 게이트웨이) |
| 공유 폴더 | `/vagrant`에서 저장소 폴더가 보임 (HGFS) |
| SSH 키 | Vagrant 공개 키를 VM별로 새로 생성한 키로 자동 교체 |
| 종료 | `vagrant halt rocky`로 정상 종료 |

**참고 사항**
- 디스크: box의 기본 디스크는 **64GB(동적 할당)**이다. 계획했던 25GB보다 크다. 하지만 실제로 쓰는 공간은 약 3GB이고 동적 할당이라, D: 용량 문제는 없다. 그대로 두기로 했다.
- `Fixed port collision for 22 => 2222`: 호스트의 2222 포트를 다른 프로그램이 쓰고 있다. 그래서 Vagrant가 자동으로 2200 포트를 썼다. 동작에는 문제가 없다.

## 5. 증거 스크린샷 방식

`scripts/save-evidence.ps1`은 명령 출력을 **터미널처럼 보이는 PNG로 그려서** `docs/screenshots/`에 저장한다. 이유는 다음과 같다.
- 바탕화면 전체를 캡처하면 빌린 노트북의 다른 창이나 개인 정보가 찍힐 수 있다.
- 출력 내용은 실제 실행 로그를 그대로 쓴다. 단, 화면 캡처는 아니다.

```powershell
vagrant status | .\scripts\save-evidence.ps1 -Name 05-status -Title 'vagrant status'
.\scripts\save-evidence.ps1 -Name 05-log -Title 'vagrant up' -Path some.log
```
