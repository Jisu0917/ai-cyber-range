# 02. Vagrant VMware 프로바이더 설치와 box 준비 (2026-12-04)

## 결정 사항

- Kali는 **공식 box**(`kalilinux/rolling`)를 쓴다. 기존 VM(`VM\kali-linux-2025.4-vmware-amd64`)은 건드리지 않는다.
  - 두 방식 모두 같은 Kali이고 도구도 같다. 실행할 때 쓰는 RAM과 CPU는 Vagrantfile에서 정하므로 차이가 없다.
  - 디스크와 관리 면에서는 box가 가볍다. box는 다운로드가 5.4GB이고, 기존 VM은 E:의 HDD에서 18.4GB를 차지한다. box는 `destroy`/`up`으로 다시 만들 수 있다.
- 시나리오 A에 쓸 box (모두 `vmware_desktop`/`amd64`, 버전 고정):

| 용도 | box | 버전 | 크기 |
|---|---|---|---|
| SOC, Ubuntu 타깃 | `bento/ubuntu-22.04` | 202510.26.0 | 0.87 GB |
| Rocky 타깃 | `bento/rockylinux-8` | 202510.26.0 | 0.67 GB |
| Kali | `kalilinux/rolling` | 2026.2.0 | 5.39 GB |

  - Rocky box는 8.10이다. 가지고 있는 ISO는 8.6이지만 box를 쓰므로 ISO는 사용하지 않는다.
  - Windows Server 2016은 시나리오 B 단계에서 다룬다. 한국어 ISO로 Packer 빌드하는 방안을 그때 따로 제안한다.
  - 크기는 Vagrant Cloud API에서 다운로드 URL을 얻은 뒤, 1바이트 Range 요청으로 받은 `Content-Range` 헤더를 보고 쟀다.

## 1. vagrant-vmware-utility 1.0.24 설치 (관리자 권한)

```powershell
# 다운로드 (E:\CHUCHU\security-lab\_cache\downloads\vagrant-vmware-utility_1.0.24\)
Invoke-WebRequest https://releases.hashicorp.com/vagrant-vmware-utility/1.0.24/vagrant-vmware-utility_1.0.24_windows_amd64.msi -OutFile ...
Invoke-WebRequest https://releases.hashicorp.com/vagrant-vmware-utility/1.0.24/vagrant-vmware-utility_1.0.24_SHA256SUMS -OutFile ...
# 설치 (UAC는 사용자가 승인)
Start-Process msiexec.exe -ArgumentList '/i "<msi>" /qb /norestart /l*v "<dir>\install.log"' -Verb RunAs -Wait
```

검증 결과:
- SHA256 `8ee7bea0…6666d6`가 공식 SHA256SUMS와 **일치**했다. Authenticode 서명은 `HashiCorp, Inc.`이고 **Valid**였다.
- msiexec 종료 코드는 0이었다. 설치 로그는 같은 폴더의 `install.log`에 있다.
- `VagrantVMware` 서비스는 **Running**(자동 시작)이고, **127.0.0.1:9922**에서만 대기한다. 외부에는 노출되지 않는다.
- 시스템 변경 사항: Windows 서비스 1개가 추가됐다. 제거는 "앱 및 기능"에서 *Vagrant VMware Utility*를 삭제하면 된다.

## 2. vagrant-vmware-desktop 플러그인 3.0.5

```powershell
. .\scripts\env.ps1
vagrant plugin install vagrant-vmware-desktop
vagrant plugin list   # → vagrant-vmware-desktop (3.0.5, global)
```

- `VAGRANT_HOME`(E:\CHUCHU\security-lab\_cache\vagrant-home)에 설치됐다. `%USERPROFILE%\.vagrant.d`는 여전히 없다. 즉 C:는 그대로다.
- 설치 중에 나온 `Successfully uninstalled rspec…` 같은 메시지는 개발용 의존성을 정리하는 정상 출력이다. 오류가 아니다.

## 3. box 다운로드

```powershell
vagrant box add bento/ubuntu-22.04 --box-version 202510.26.0 --provider vmware_desktop --architecture amd64
vagrant box add bento/rockylinux-8 --box-version 202510.26.0 --provider vmware_desktop --architecture amd64
vagrant box add kalilinux/rolling  --box-version 2026.2.0    --provider vmware_desktop --architecture amd64
```

로그: `E:\CHUCHU\security-lab\_cache\downloads\box-add.log`

결과: 3개 모두 `Successfully added`. 다운로드와 압축 해제는 외장 USB HDD 기준으로 측정했다.

| box | 소요 | 압축 해제 후 (E:) |
|---|---|---|
| bento/ubuntu-22.04 | 1.6분 | 2.50 GB |
| bento/rockylinux-8 | 1.1분 | 1.54 GB |
| kalilinux/rolling | 8.8분 (다운로드 4.5분 + 압축 해제·체크섬 4분) | 14.92 GB |

단계별 화면: [screenshots/README.md](screenshots/README.md)의 `02-01` ~ `02-05`

남은 검증 항목(VMware 17.0.0 호환성, D:에 VM이 만들어지는지)은 [03-first-vm.md](03-first-vm.md)에서 확인했다.
