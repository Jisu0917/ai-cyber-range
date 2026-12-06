# 06. lite / standard 프로필

설계와 근거: [automation-notes.md](automation-notes.md)의 섹션 E / 단계별 화면: `docs/screenshots/`(로컬에만 보관, 저장소 제외)의 `06-01` ~ `06-06`

## 사용 방법

```powershell
. E:\CHUCHU\security-lab\ai-cyber-range\scripts\env.ps1
cd E:\CHUCHU\security-lab\ai-cyber-range\vagrant
# 기본이 lite다. standard(큰 VM)를 쓰려면: $env:RANGE_PROFILE = 'standard'
vagrant up soc --provision         # 이미 켜져 있으면: vagrant reload soc --provision
vagrant up kali rocky
```

- 모든 vagrant 명령은 첫 줄에 `[range] profile=... soc=...MB/...vCPU kali=...MB target=...MB shuffle=... pin_boxver=...`를 출력한다(stderr).
- `RANGE_PROFILE`은 지금 PowerShell 창에서만 유효하다. 새 창에서는 다시 지정해야 한다. **지정하지 않으면 lite로 부팅된다**(2026-12 기본 변경). standard가 필요하면 매 창에서 `$env:RANGE_PROFILE='standard'`.
- 프로필을 바꾸려면 VM을 다시 만들 필요 없이 `vagrant reload <이름> --provision`이면 된다(검증함, `06-03`, `06-06`).

| 변수 | 값 | 효과 |
|---|---|---|
| `RANGE_PROFILE` | `lite`(기본), `standard` | VM 메모리, 컨테이너 힙·제한, GUI 기본값, 박스 버전 핀 기본 |
| `RANGE_GUI` | `on`, `off` | **(v2)** VM 창(바탕화면+터미널) 강제. 미지정 시 프로필 기본(lite=on, standard=off) |
| `RANGE_SOC_MEM` | MB | SOC 메모리만 덮어쓰기 |
| `RANGE_SOC_CPUS` | 숫자 | SOC vCPU 덮어쓰기. 기본은 호스트 스레드 8개 이상이면 4, 아니면 2 |
| `RANGE_SHUFFLE` | `on`, `off` | Shuffle 켜기/끄기. `off`면 `docker compose down` |

## 프로필 값 (v2)

| 항목 | standard | lite | 정의 위치 |
|---|---|---|---|
| GUI(VM 창) | off(헤드리스) | **on (XFCE+자동로그인)** | `vagrant/Vagrantfile` `PROFILES`/`GUI` |
| SOC VM | 9216 MB | 6144 MB | `vagrant/Vagrantfile` `PROFILES` |
| Kali VM | 2048 MB | 2048 MB (v1 1536) | 〃 |
| 타깃 VM (Rocky/Ubuntu) | 1536 MB | 1280 MB (v1 1024) | 〃 |
| 시나리오 A 합계 | 12.5 GB | **약 10 GB** (v1 8.5) | GUI 비용 포함 |
| Wazuh 인덱서 힙 / 제한 | 1g / 2g | 768m / 1536m | `ansible/vars/profile-*.yml` |
| Wazuh manager / dashboard 제한 | 1g / 1g | 768m / 768m | 〃 |
| Shuffle OpenSearch 힙 / 제한 | 1g / 2g | 512m / 1280m | 〃 |
| Shuffle | 켬 | 켬 (`RANGE_SHUFFLE=off`로 끌 수 있음) | 사용자 결정 2026-12-04 |

## 검증 결과 (이 노트북 23.7 GB에서 간접 검증, 2026-12-04)

| 항목 | 결과 |
|---|---|
| 프로필 출력·잘못된 값 거부 | `vagrant status`로 확인 (`06-01`) |
| lite 부팅 + 프로비저닝 | 3.5분, failed=0. 재실행 changed=0 (`06-03`) |
| lite 검증 | SOC 기본 8/8, Wazuh 8/8, Shuffle 13/13 (`06-04`) |
| 부하 | Kali → Rocky 전체 포트 스캔(130초) + SOC 서비스 스캔. 격리망 안에서만 |
| 호스트 메모리 | VM 없음 7.7 GB → lite 시나리오 A 16.1 GB. **VM 비용 8.4 GB** (할당량 8.5 GB) (`06-02`, `06-05`) |
| SOC 게스트 (lite) | total 5921 MB, used 3206 MB, **available 2248 MB**. 컨테이너 합계 3070 MiB |
| 안정성 | OOM 0건, 컨테이너 재시작 0회 |
| standard로 복귀 | 3.8분, failed=0. Wazuh 8/8, Shuffle 13/13. 컨테이너 합계 4083 MiB (`06-06`) |

lite 컨테이너 메모리 (부하 후):

| 컨테이너 | 사용 / 제한 | standard 때 |
|---|---|---|
| wazuh.indexer | 1.14 GiB / 1.5 GiB (76%) | 1.44 GiB / 2 GiB |
| shuffle-opensearch | 1.02 GiB / 1.25 GiB (81%) | 1.56 GiB / 2 GiB |
| wazuh.manager | 0.50 GiB / 768 MiB (66%) | 0.45 GiB / 1 GiB |
| wazuh.dashboard | 0.18 GiB / 768 MiB | 0.17 GiB / 1 GiB |
| Shuffle 나머지 4개 | 0.16 GiB | 약 0.2 GiB |

## 빠른 시작: 이미 가진 박스/ISO 재사용 (다운로드 시간 단축)

대부분의 학생은 Rocky/Ubuntu/Kali Vagrant 박스를 이미 가지고 있다. **lite에서는 박스 버전을
고정하지 않으므로(기본), 로컬에 같은 이름의 박스가 있으면 버전과 무관하게 그대로 재사용**하고
다운로드를 건너뛴다. standard는 재현성을 위해 정확한 버전을 고정(다운로드)한다.

| 변수 | 값 | 효과 |
|---|---|---|
| `RANGE_PIN_BOXVER` | `on`, `off` | 박스 버전 고정. 미지정 시 프로필 기본(**standard=on, lite=off**) |
| `RANGE_WIN_ISO` | ISO 전체 경로 | 내 2008 R2 ISO로 Windows 박스 빌드 (파일명 무관) |
| `RANGE_ISO_SHA256` | 해시 또는 `none` | Windows ISO 체크섬. `RANGE_WIN_ISO` 지정 시 자동 `none`(검증 생략) |

```powershell
# 리눅스 박스: lite는 자동으로 로컬 박스 재사용(다운로드 생략)
$env:RANGE_PROFILE = 'lite'
powershell -ExecutionPolicy Bypass -File .\scripts\prepare.ps1 -Profile lite
#   -> "bento/rockylinux-8 로컬 박스 재사용(버전 무관) → 다운로드 건너뜀"

# 내 Windows 2008 R2 ISO로 박스 빌드 (ISO 재다운로드 없이)
$env:RANGE_WIN_ISO = 'D:\MyISOs\Win2008R2.iso'
powershell -ExecutionPolicy Bypass -File .\scripts\build-win2008r2.ps1 -AddBox

# standard처럼 버전을 고정하고 싶으면(재현성):
$env:RANGE_PIN_BOXVER = 'on'
```

### 버전이 학생마다 달라도 되나?
- **리눅스(Rocky/Ubuntu/Kali): 대체로 OK.** 프로비저닝은 배포판 계열(Ubuntu 22.04 / Rocky 8 /
  Kali rolling)을 대상으로 하지, 정확한 point 버전에 묶여 있지 않다. 패치/마이너 버전 차이는 무방.
  단 **메이저가 다르면(예: Ubuntu 24.04, Rocky 9) 패키지·파이썬 차이로 깨질 수 있다** → 같은
  메이저/계열 박스를 쓴다.
- **Windows: 버전이 자유롭지 않다.** Packer 템플릿(`Autounattend.xml`, `guest_os_type`,
  드라이버)이 **2008 R2 전용**이라, 학생이 가진 Windows 7/2016 ISO는 이 템플릿으로 그대로
  빌드되지 않는다. → **2008 R2 ISO(빌드/에디션 무관)** 로 빌드하거나, 강사 배포 box(`-WindowsBox`)를
  받는다. 다른 Windows 버전을 쓰려면 별도 템플릿이 필요하다.
- 이미 **설치된(Vagrant가 아닌) VM**은 Vagrant가 바로 가져다 쓸 수 없다. Vagrant 박스로
  패키징(`vagrant package`)했거나 `.box` 파일이 있으면 `vagrant box add <이름> <.box>`로 등록해
  재사용한다.

## Vagrant 미설치 PC / 같은 box 여러 버전

**Vagrant가 없어도 된다.** 많은 PC에 VMware Workstation Pro 17은 있어도 Vagrant는 없다.
`prepare.ps1`은 **Vagrant가 없으면 자동 설치**한다(HashiCorp MSI, 체크섬·서명 검증 후 UAC 설치 →
`Ensure-Vagrant`). 설치 후 PATH를 못 잡으면 "새 PowerShell 창에서 다시 실행" 안내가 나온다.
(vagrant-vmware-utility·플러그인은 기존대로 2·3단계에서 설치.)

**같은 box가 여러 버전 설치돼 있으면 고를 수 있다.** 예: `bento/ubuntu-22.04`가 2개 버전 있을 때
`prepare.ps1`(lite)이 목록을 보여주고 **기존 버전 선택 / 새로 받기(새 VM)** 를 묻는다.
선택은 `_cache\box-choices.env`에 **머신별 `RANGE_BOXVER_<NAME>`**(예: `RANGE_BOXVER_SOC`)로 저장되고,
`env.ps1`이 매 세션 로드해 Vagrantfile이 그 버전으로 고정한다. (버전 1개뿐이면 묻지 않고 그대로 재사용.)

```powershell
# 수동 오버라이드도 가능(선택 UI 없이 특정 버전 고정)
$env:RANGE_BOXVER_KALI = '2025.4.0'     # kali 머신을 이 버전으로
# 되돌리기: _cache\box-choices.env 에서 해당 줄 삭제 또는 env 변수 해제
```

> 이미 설치된 **non-Vagrant VM**(VMware에서 수동 생성한 것)은 Vagrant가 바로 못 가져온다 →
> `.box`로 패키징 후 `vagrant box add`로 등록하면 위 선택지에 나타난다.

## 설치 시간 예상 (lite)

도미넌트 비용은 **① SOC 컨테이너 이미지(~6GB, 1회)** 와 **② Windows 박스 빌드(1회)** 다.
이 둘이 끝나면("VM이 이미 있는" 상태) 매 수업 시작은 **부팅 시간뿐**이다.

| 상황 | 내용 | 예상 시간 |
|---|---|---|
| **A. 박스/ISO는 있고, 아직 프로비저닝 전** | `prepare.ps1` 1회 | **약 20~35분** |
| ├ 리눅스 박스 재사용(다운로드 생략) | box 준비 | ~1분 |
| ├ SOC 설치(부팅+ansible+이미지 6GB) | 인터넷 속도 지배적 | ~12~18분 |
| ├ lite GUI 데스크톱(Kali·Rocky) 설치 | apt/dnf | ~5~10분 |
| └ Windows: 강사 box 등록 / 내 ISO 빌드 | 택1 | +2분 / **+20~80분** |
| **B. VM이 이미 생성·프로비저닝됨** | `setup.ps1` 매 수업 | **약 5~8분** |
| ├ SOC 부팅(이미지 캐시됨) | | ~2~3분 |
| ├ Kali + 타깃 부팅 | | ~2~3분 |
| └ 검증 | | ~1분 |
| └ 시나리오 B(Windows) 추가 시 | 부팅+에이전트 | +3~6분 |

> Windows 박스 빌드는 디스크 압축 때문에 느릴 수 있다(이 노트북 실측 **~1시간 20분**, 문서상
> 최소 18분). **그래서 강사 배포 box(`-WindowsBox`) 를 받는 것을 권장** — 빌드 없이 ~2분.

## 버전 호환성 (학생별 ISO/VM 차이)

예상 학생 버전: **Rocky 8 / Ubuntu 22.04 또는 18.04 / Kali 2025.4 / Windows 2008 R2**

| OS | 학생 버전 | 재사용/호환 | 비고 |
|---|---|---|---|
| Rocky | 8 | ✅ 그대로 재사용 | `bento/rockylinux-8` 일치 |
| Ubuntu | 22.04 | ✅ 그대로 재사용 | `bento/ubuntu-22.04` 일치 |
| Ubuntu | **18.04** | ⚠️ SOC 불가 | SOC는 **22.04 필수**(ansible-core 2.17 = Python 3.10). 18.04(Python 3.6)로는 SOC 프로비저닝이 깨진다. 타깃(.30)으로도 박스 이름이 달라 자동 재사용 안 됨 → 22.04가 받아진다. |
| Kali | 2025.4 | ✅ 그대로 재사용 | `kalilinux/rolling`은 롤링 단일 박스, 버전 무관(lite) |
| Windows | 2008 R2 | ✅ 빌드 가능 | Packer 템플릿 2008 R2 전용. 7/2016 ISO는 이 템플릿으로 빌드 불가 |

결론: **Rocky8·Ubuntu22.04·Kali2025.4·Win2008R2는 그대로 OK.** Ubuntu 18.04만 예외(SOC는
반드시 22.04). 메이저 버전이 다르면(24.04, Rocky9 등) 프로비저닝이 깨질 수 있으니 같은 메이저를 쓴다.

## 16 GB 노트북에서 들어가는가 (추정)

- 실측: VM 비용은 할당량과 같다(8.4 ≈ 8.5 GB). vmware-vmx 프로세스 자체는 0.2 GB.
- **추정(실측 아님):** 16 GB 노트북에서 앱을 닫은 Windows가 3.5~5 GB를 쓴다고 보면 합계 약 12.2~13.7 GB. 판정 기준(14.5 GB 이하) 안이다.
- 남는 여유는 1~2 GB 정도로 크지 않다. 실습 중에는 브라우저 탭을 적게 열고, 시나리오에 필요한 VM만 켠다.
- **아직 확인하지 않은 것:**
  - 실제 16 GB 노트북에서의 측정. 반 친구 노트북으로 확인해야 한다.
  - Wazuh 에이전트(5d)가 이벤트를 보내는 상태의 부하.
  - Shuffle 워크플로 실행 시 앱 컨테이너 메모리.
  - 시나리오 B(Windows 타깃). lite에서는 Server Core 2 GB를 검토 중이다.
