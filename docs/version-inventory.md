# 버전 인벤토리

단계마다 갱신한다. 최종 보고서(.hwpx)의 "실습 환경과 버전" 표는 이 문서를 그대로 쓴다.
표에는 **실제로 확인한 값만** 적는다. 확인 방법(명령)과 근거 화면을 함께 남긴다.
아직 설치하거나 검증하지 않은 항목은 상태 열에 표시한다.

최종 갱신: 2026-12-04 (07 ML API까지)

## 1. 호스트

| 항목 | 값 | 확인 방법 / 근거 |
|---|---|---|
| OS | Windows 11 Education (10.0.26300) | 사전 점검 |
| CPU | Intel Core i5-1135G7 (4코어 8스레드) | 사전 점검 |
| RAM | 23.7 GB | `Win32_OperatingSystem` (`01` 단계) |
| GPU | GTX 1650 Ti Max-Q 4GB (VM에서 사용 불가) | 사전 점검 |
| 디스크 C: | NVMe, 여유 14 GB → 사용하지 않음 | `Get-PSDrive` (`01-03`) |
| 디스크 D: | NVMe, 여유 178 GB (VM 생성 전) → VM 디스크 | `Get-PSDrive` (`01-03`), VM 3대 생성 후 146 GB (`04-11`) |
| 디스크 E: | TOSHIBA USB 3.0 외장 2 TB, 여유 1.4 TB → ISO, box, 캐시, 문서 | `Get-PSDrive` (`01-03`) |
| VBS / HVCI | 켜짐. 하이퍼바이저가 감지됨 (VMware가 Hyper-V 위에서 동작) | 사전 점검. 설정은 바꾸지 않음 |
| Python (호스트) | 설치되지 않음 (WindowsApps 0바이트 스텁만 있음) | `01-02` |

## 2. 호스트 소프트웨어

| 소프트웨어 | 버전 | 비고 / 근거 |
|---|---|---|
| VMware Workstation | 17.0.0 build-20800274 | 지원하는 최대 가상 HW 버전이 20이다 (TS-001), `01-03` |
| Vagrant | 2.4.9 | `vagrant --version`, `01-03` |
| vagrant-vmware-utility | 1.0.24 | 이번에 설치. SHA256과 서명 검증, `02-01`, `02-02` |
| vagrant-vmware-desktop (플러그인) | 3.0.5 | `vagrant plugin list`, `02-03` |
| Git | (설치되어 있음) | `01-03` 화면 참고 |
| Packer | 사용 안 함 (Windows VM 단계에서 검토) | |
| Docker Desktop (호스트) | 설치되어 있으나 **사용하지 않음** (실습할 때는 종료) | |

## 3. Vagrant box

| box | 버전 | provider / arch | 가상 HW 버전 | 크기 (압축 해제 후) | 근거 |
|---|---|---|---|---|---|
| bento/ubuntu-22.04 | 202510.26.0 | vmware_desktop / amd64 | 21 → Vagrantfile에서 20으로 지정 | 2.50 GB | `02-04`, `02-05`, `03-04` |
| bento/rockylinux-8 | 202510.26.0 | vmware_desktop / amd64 | 21 → 20 | 1.54 GB | 〃 |
| kalilinux/rolling | 2026.2.0 | vmware_desktop / amd64 | 8 (그대로) | 14.92 GB | 〃 |

## 4. VM

실습망은 VMware vmnet1 (host-only, 192.168.3.0/24)이고, 관리망은 vmnet8 (NAT)이다.

| VM | box | 게스트 OS (실측) | vCPU | RAM 할당 / 인식 | 루트 디스크 | 실습망 IP | 근거 |
|---|---|---|---|---|---|---|---|
| soc | bento/ubuntu-22.04 | Ubuntu 22.04.5 LTS | 4 | 9216 MB / 8933 MB | 61 GB (LV 확장 후) | 192.168.3.10 | `04-07`, `05-05` |
| kali | kalilinux/rolling | Kali GNU/Linux Rolling (2026.2) | 2 | 2048 MB / 1960 MB | 79 GB | 192.168.3.20 | `04-08` |
| rocky | bento/rockylinux-8 | Rocky Linux 8.10 (Green Obsidian) | 1 | 1536 MB / 1274 MB | 61 GB | 192.168.3.31 | `04-09` |
| ubuntu (타깃) | bento/ubuntu-22.04 | — | 1 | 1536 MB | — | 192.168.3.30 | 아직 만들지 않음 |
| windows (타깃) | — | Windows Server 2016 (예정) | 2 | 3 GB | — | 192.168.3.40 (예정) | 시나리오 B 단계 |

- 위 값은 standard 프로필 기준이다.
- lite 프로필 실측(2026-12-04, `06-04`, `06-05`): soc 6144 MB / 인식 5921 MB, kali 1536 MB / 1456 MB, rocky 1024 MB / 770 MB. vCPU는 같다. 프로필 정의와 검증: [06-profiles.md](06-profiles.md).

## 5. SOC VM 안의 도구와 컨테이너

| 구성 요소 | 버전 | 상태 | 확인 방법 / 근거 |
|---|---|---|---|
| ansible-core | 2.17.14 (pip) | 설치됨 | Vagrantfile `pip_args`, `05-02`, `05-03` |
| Docker Engine | 29.10.1 | 설치됨 | `docker --version`, `05-05` |
| Docker Compose (plugin) | v5.8.1 | 설치됨 | `docker compose version`, `05-05` |
| Wazuh manager / indexer / dashboard | 4.14.11 | 설치·검증 완료 (8/8 PASS) | wazuh-docker v4.14.11 single-node, `05-08`, `05-09` |
| wazuh-certs-generator | 0.0.5 | 인증서 생성에 사용 | upstream `generate-indexer-certs.yml` |
| Wazuh agent (Rocky `range-rocky`) | 4.14.11-1 (rpm) | 설치·등록·검증 완료 (7/7 PASS), 등록 비밀번호 사용 | packages.wazuh.com 4.x yum, 설치 후 저장소 끔, `05-25`, `05-28` |
| ML API (`range/ml-api`, FastAPI) | 1.0.0 (fastapi 0.115.6, scikit-learn 1.6.1, python 3.11-slim) | 배포·검증 완료 (9/9 PASS) | 모델 RandomForest, 합성 데이터, `07-01` ~ `07-03` |
| Shuffle backend / frontend / orborus / worker | 2.3.0 | 설치·검증 완료 (13/13 PASS, TS-020 조치 후) | ghcr.io 태그로 고정, `05-12`, `05-16`, `05-22` |
| shuffle-security | digest `sha256:809fe822…8549f7` (2026-12-04 시점 latest) | 설치됨 | 버전 태그 없음 (TS-012) |
| OpenSearch (Shuffle용) | 3.2.0 | 설치됨 (힙 1g, 제한 2g) | Shuffle v2.3.0 compose 기준 |
| Shuffle 자동 다운로드 앱 | `frikky/shuffle:app_sdk`, `http_1.4.0`, `email_1.3.0`, `shuffle-tools_1.2.0`, `shuffle-subflow_1.0.0/1.1.0`, `sigma_1.0.0`, `shuffle-ai_1.1.0`, `yara_1.0.0` | Shuffle이 첫 실행 때 자동으로 빌드. 유지함 | `05-18`, `05-23`, TS-020 (버전은 받은 시점에 따라 달라질 수 있음) |
| tenzir/tenzir | (없음) | `SHUFFLE_SKIP_PIPELINES=true`, `SHUFFLE_PIPELINE_ENABLED=false`로 비활성화, 잔재 삭제 | `05-22`, `05-23`, TS-020 |
| HashiCorp Vault | 1.17.6 | 접근통제(옵트인, `RANGE_ACCESS_CONTROL=on`). 파일 스토리지, KV v2 `secret/range/*`. BUSL-1.1. 설치·검증 완료, lite 실측 37–93 MiB | [12-access-control.md](12-access-control.md) (2026-12-07 실측) |
| Keycloak | 26.0.7 | 접근통제(옵트인). realm `range`, OIDC 클라이언트 wazuh-dashboard/shuffle, 역할 soc-admin/soc-analyst. 설치·검증 완료(Wazuh SSO 로그인 확인), lite 실측 558–605 MiB | 〃 |

## 6. 변경 이력

| 날짜 | 단계 | 변경 |
|---|---|---|
| 2026-12-04 | 01–04 | 호스트, 호스트 소프트웨어, box, VM 3대 기록 |
| 2026-12-04 | 05a | ansible-core, Docker Engine/Compose 추가. SOC 루트 디스크 31 → 61 GB |
| 2026-12-04 | 05b | Wazuh 4.14.11 설치·검증. 컨테이너 메모리 실측: indexer 1.42 GB, manager 0.55 GB, dashboard 0.17 GB |
| 2026-12-04 | 05c | Shuffle 2.3.0 설치·검증. Wazuh와 동시 실행 메모리 실측 합계 3.95 GB. SOC Docker 이미지 합계 16.9 GB (Shuffle 자동 다운로드 포함) |
| 2026-12-04 | 05c (TS-020) | orborus 파이프라인(Tenzir) 비활성화, `tenzir/tenzir:main` 삭제. 검증 13/13. SOC Docker 이미지 합계 16.96 → 15.08 GB, 컨테이너 메모리 합계 3881 MiB |
| 2026-12-04 | 06 | lite/standard 프로필 추가 (`RANGE_PROFILE`). lite: VM 8.5 GB, Wazuh 인덱서 힙 768m, Shuffle OpenSearch 힙 512m. lite 검증 8/8·8/8·13/13, VM 호스트 비용 8.4 GB. standard로 되돌려 재검증 통과 |
| 2026-12-04 | 05d | Rocky에 Wazuh agent 4.14.11 설치. 매니저 등록 비밀번호 사용, 타깃 VM의 `/vagrant` 공유 해제. Kali → Rocky SSH 공격 탐지(5712·5551 레벨 10 포함), 검증 7/7. 에이전트 메모리 약 80 MiB |
| 2026-12-04 | 05d (TS-023) | Kali·타깃 VM의 `.vmx`에서 HGFS 끔(남은 공유 항목 제거). Kali 스크립트는 복사 방식. Kali 점검 6/6, 공격 재탐지 7/7 |
| 2026-12-04 | 07 | ML API 추가 (FastAPI + RandomForest, 합성 데이터 학습). 실제 Kali 공격 경보를 공격 확률 1.00으로 판정, 검증 9/9. 컨테이너 약 99 MiB |
| 2026-12-07 | 12 | 접근통제(옵트인) 추가: Keycloak 26.0.7(IdP/SSO) + Vault 1.17.6(시크릿). 기본 off(기존 동작 무변경). lite 실측: Keycloak 558–605 MiB, Vault 37–93 MiB, SOC 게스트 여유 약 1.1 GB, 호스트 RAM 변화 없음. Wazuh SSO 검증 완료, Shuffle 2.3.0 SSO는 미지원(저장 안 됨). [12-access-control.md](12-access-control.md) |
