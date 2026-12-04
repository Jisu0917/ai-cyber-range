# 01. 호스트 점검 및 작업 폴더 준비 (2026-12-04)

## 1. 메모리 사용 주체

측정 시점: 실습 VM 0대, Claude 앱과 Edge 실행 중.

| 항목 | 값 |
|---|---|
| 전체 RAM | 23.7 GB |
| 여유 RAM | 12.7 GB |
| 커밋된 메모리 | 14.0 GB |
| 커널 풀 (paged + nonpaged) | 약 1.1 GB |

**결론: Docker Desktop과 WSL2 탓이 아니다.** `vmmem` 프로세스는 없다. WSL 배포판 `Ubuntu`와 `docker-desktop`은 둘 다 `Stopped` 상태다. 메모리를 쓰는 주체는 다음과 같다.

| 프로세스 그룹 | 메모리 (Working Set) | 비고 |
|---|---|---|
| msedge (19개) + msedgewebview2 (18개) | 약 3.0 GB | 브라우저 |
| claude (12개) | 약 2.4 GB | 이 작업 도구 |
| svchost (86개) | 약 1.4 GB | Windows 서비스 |
| Steam, Epic Games Launcher, EOS Overlay | 약 1.1 GB | 자동 시작으로 실행 중 |
| MsMpEng (Defender), explorer, dwm 등 | 약 1.5 GB | |

자동 시작 항목(HKCU Run): **Docker Desktop, Steam, EpicGamesLauncher**.
- 지금은 Docker Desktop이 떠 있지 않다. 하지만 로그인할 때 자동으로 실행되도록 등록되어 있다. 실행되면 WSL2 VM이 수 GB를 더 쓴다.
- 원칙에 따라 자동 시작 설정은 바꾸지 않는다. 실습 전에 아래 앱을 **수동으로 종료**한다: Docker Desktop, Steam, Epic, 쓰지 않는 Edge 탭.
- 이렇게 하면 실습 때 쓸 수 있는 RAM은 약 16~17 GB로 예상된다. 시나리오 하나에 SOC 10 + Kali 2 + 타깃 1.5~3 GB, 합계 13.5~15 GB가 필요하므로 들어간다. 다만 여유가 크지 않다. 실제 수치는 VM을 띄우는 단계에서 다시 측정한다.

## 2. Rocky ISO 버전

ISO9660 볼륨 디스크립터를 직접 읽어서 확인했다. 마운트는 하지 않았다.

- Volume ID: `Rocky-8-6-x86_64-dvd` → **Rocky Linux 8.6** (2022-05-15 빌드), 10.44 GB DVD
- 8.6은 지원이 끝난 마이너 버전이다. 설치한 뒤 `dnf update`를 하면 8.10으로 올라간다. 이번 실습의 "취약 타깃" 용도로는 그대로 써도 된다.

## 3. Python

- `python.exe`와 `python3.exe`는 `WindowsApps` 폴더의 **0바이트 스텁**이다. 실제 Python은 **설치되어 있지 않다**. 레지스트리와 일반 설치 경로를 모두 확인했다.
- 영향: 없음. ML 학습, FastAPI, Ansible은 모두 VM 안(SOC VM, ansible_local)에서 실행한다. 호스트에 Python을 설치할 필요가 없다.

## 4. 기타 확인

| 항목 | 결과 |
|---|---|
| Vagrant | 2.4.9 (`C:\Program Files\Vagrant`) |
| vagrant-vmware-utility 서비스 | **설치 안 됨** → VM 단계에서 관리자 권한으로 설치 필요 (승인 대상) |
| vagrant-vmware-desktop 플러그인 | 아직 확인 안 함. VAGRANT_HOME을 E:로 바꿨으므로 그쪽에 새로 설치해야 함 |
| VMware Workstation | 17.0.0 build-20800274, VMAuthd/NAT/DHCP 서비스 실행 중 |
| Packer | 없음 |
| 디스크 여유 | C: 14 GB / D: 178 GB / E: 1411 GB |
| 실행 중인 VM | 없음 |

### 기존 자산 (수정 금지, 참고만)

- `E:\CHUCHU\security-lab\VM\kali-linux-2025.4-vmware-amd64`: **Kali 2025.4 VMware VM이 이미 있다.** Kali box를 내려받지 않고 이 VM을 활용할 수도 있다. 다만 IaC 재현성 측면에서는 공식 box를 쓰는 편이 낫다. 다음 단계에서 결정한다.
- `VM\metasploitable-2.0`: `.lck` 파일이 남아 있다. vmx 프로세스는 없으므로 이전에 비정상 종료되면서 남은 잠금 파일로 보인다. 건드리지 않았다.
- `Project\`, `Shared\`: 이전 프로젝트 파일이다. 건드리지 않았다.

## 5. 생성한 폴더 구조

기존 폴더와 섞이지 않도록 새 하위 폴더를 만들었다.

```
E:\CHUCHU\security-lab\
├─ ai-cyber-range\        ← IaC 저장소 (git 대상)
│  ├─ scripts\env.ps1     ← 세션 환경변수
│  ├─ vagrant\  packer\  ansible\  soc\  ml\  docs\
│  └─ .gitignore
├─ _cache\                ← 대용량 캐시 (git 제외)
│  ├─ vagrant-home\       (VAGRANT_HOME: box, 플러그인)
│  ├─ packer-cache\  packer-plugins\  packer-config\  tmp\
├─ _tools\packer\         ← packer.exe 놓을 위치 (설치 없이 사용)
├─ _backup\
├─ ISO\  VM\  Project\  Shared\   (기존, 변경 없음)
D:\security-lab-vms\      ← VMware 클론(VM 디스크) 위치
```

## 6. 환경변수 스크립트

```powershell
. E:\CHUCHU\security-lab\ai-cyber-range\scripts\env.ps1
```

- 현재 PowerShell 세션에만 적용된다. 사용자 환경변수와 시스템 환경변수는 바꾸지 않는다.
- 설정하는 변수: `VAGRANT_HOME`, `VAGRANT_VMWARE_CLONE_DIRECTORY`(D:), `PACKER_CACHE_DIR`, `PACKER_PLUGIN_PATH`, `PACKER_CONFIG_DIR`, `TMPDIR`. 그리고 `_tools\packer`를 세션 PATH 앞에 추가한다.
- 경로는 스크립트 위치를 기준으로 계산한다. 그래서 다른 노트북으로 옮겨도 동작한다. VM 디스크 위치는 `$env:RANGE_VM_DIR`로 바꿀 수 있다.

**검증 결과** (자식 PowerShell에서 실행):
- 변수 6개가 E:와 D:를 가리키는 것을 출력으로 확인했다. `vagrant --version` → 2.4.9.
- 실행 후 사용자/시스템 `VAGRANT_HOME`은 비어 있었다. `%USERPROFILE%\.vagrant.d`도 생기지 않았다. 즉 C:와 영구 설정을 건드리지 않았다.
- 아직 검증하지 않은 것: `VAGRANT_VMWARE_CLONE_DIRECTORY`가 실제로 D:에 VM을 만드는지. 플러그인을 설치하고 VM을 처음 만들 때 확인한다.
