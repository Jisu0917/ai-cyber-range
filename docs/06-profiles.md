# 06. lite / standard 프로필

설계와 근거: [automation-notes.md](automation-notes.md)의 섹션 E / 단계별 화면: `docs/screenshots/`(로컬에만 보관, 저장소 제외)의 `06-01` ~ `06-06`

## 사용 방법

```powershell
. E:\CHUCHU\security-lab\ai-cyber-range\scripts\env.ps1
cd E:\CHUCHU\security-lab\ai-cyber-range\vagrant
$env:RANGE_PROFILE = 'lite'        # 16GB 노트북. 지정하지 않으면 standard
vagrant up soc --provision         # 이미 켜져 있으면: vagrant reload soc --provision
vagrant up kali rocky
```

- 모든 vagrant 명령은 첫 줄에 `[range] profile=... soc=...MB/...vCPU kali=...MB target=...MB shuffle=...`를 출력한다(stderr).
- `RANGE_PROFILE`은 지금 PowerShell 창에서만 유효하다. 새 창에서는 다시 지정해야 한다. 지정하지 않으면 standard로 부팅되니 주의한다.
- 프로필을 바꾸려면 VM을 다시 만들 필요 없이 `vagrant reload <이름> --provision`이면 된다(검증함, `06-03`, `06-06`).

| 변수 | 값 | 효과 |
|---|---|---|
| `RANGE_PROFILE` | `standard`(기본), `lite` | VM 메모리, 컨테이너 힙·제한, GUI 기본값 |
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

## 16 GB 노트북에서 들어가는가 (추정)

- 실측: VM 비용은 할당량과 같다(8.4 ≈ 8.5 GB). vmware-vmx 프로세스 자체는 0.2 GB.
- **추정(실측 아님):** 16 GB 노트북에서 앱을 닫은 Windows가 3.5~5 GB를 쓴다고 보면 합계 약 12.2~13.7 GB. 판정 기준(14.5 GB 이하) 안이다.
- 남는 여유는 1~2 GB 정도로 크지 않다. 실습 중에는 브라우저 탭을 적게 열고, 시나리오에 필요한 VM만 켠다.
- **아직 확인하지 않은 것:**
  - 실제 16 GB 노트북에서의 측정. 반 친구 노트북으로 확인해야 한다.
  - Wazuh 에이전트(5d)가 이벤트를 보내는 상태의 부하.
  - Shuffle 워크플로 실행 시 앱 컨테이너 메모리.
  - 시나리오 B(Windows 타깃). lite에서는 Server Core 2 GB를 검토 중이다.
