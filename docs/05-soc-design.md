# 05. SOC 프로비저닝 설계안 (승인 대기)

작성: 2026-12-04 / 상태: **제안. 사용자 승인 전에는 구현하지 않는다.**

## 0. 현재 상태 (실측, 화면 `05-01`)

| 항목 | 값 |
|---|---|
| 디스크 | sda 64GB. LVM 볼륨 그룹 62GB 중 루트 LV 31GB만 사용 중이고, **VFree 31GB** |
| RAM / swap | 8933 MB / 2967 MB |
| `vm.max_map_count` | 65530 (OpenSearch 요구치는 262144 이상) |
| Docker, Ansible | 없음 |

조사한 최신 버전 (2026-12-04 기준, GitHub releases):

| 구성 요소 | 버전 | 비고 |
|---|---|---|
| Wazuh (wazuh-docker) | **v4.14.11** (2026-11-25) | single-node compose. 인덱서 힙 기본값 1GB |
| Shuffle | **v2.3.0** (2026-09-28) | 공식 compose가 `:latest` 태그를 쓴다 → 2.3.0 태그로 고정한다. OpenSearch 힙 기본값이 **3GB**이고 **9200 포트**를 연다 |

## 1. 구현 방식

- Vagrantfile의 SOC에 `ansible_local` 프로비저너를 붙인다. 호스트(Windows)에는 아무것도 설치하지 않는다.
  - VM 안에 Ansible을 설치한다. `ansible-core`는 pip로 설치하고 버전을 고정한다.
  - 플레이북은 저장소의 `ansible/` 폴더를 `/vagrant/ansible`로 공유해서 실행한다.
- 결과적으로 `vagrant up soc --provision` 한 줄로 아래 내용이 모두 재현된다. 이 명령은 그대로 원클릭 스크립트의 일부가 된다.
- 외부 Ansible 컬렉션은 쓰지 않는다. `ansible.builtin` 모듈만 사용한다. 의존성을 줄여 재현성을 높이기 위해서다.

```
ansible/
├─ soc.yml                 # 플레이북 (역할을 순서대로 실행)
└─ roles/
   ├─ base/                # 시간대, 기본 패키지, sysctl
   ├─ disk/                # LV 확장 (멱등)
   ├─ docker/              # Docker CE + compose plugin (공식 apt 저장소)
   ├─ wazuh/               # wazuh-docker 4.14.11 single-node
   └─ shuffle/             # Shuffle 2.3.0 (고정 태그)
soc/
├─ wazuh/                  # compose, 설정 (템플릿)
├─ shuffle/                # compose, .env (템플릿)
└─ secrets/                # 자동 생성 비밀번호 (git 제외, 호스트에서 확인 가능)
```

## 2. 결정이 필요한 항목

### 결정 1: SOC 디스크 크기

| 안 | 방법 | 결과 | 장단점 |
|---|---|---|---|
| **A (추천)** | VM 안에서 `lvextend -l +100%FREE` + `resize2fs` | 루트 31GB → **약 62GB** | VM 디스크를 늘리지 않아 호스트 작업이 없다. 원클릭에서도 가장 단순하다. 실습 로그 보존 기간을 7일로 정하면 충분할 것으로 추정한다 |
| B | VM을 끈 상태에서 `vmware-vdiskmanager -x 120GB`로 디스크를 늘린 뒤, VM 안에서 `growpart` + `pvresize` + `lvextend` | 루트 **약 118GB** (원래 계획) | 계획과 일치한다. 대신 호스트 단계(VM 종료 → 디스크 확장)가 하나 더 생긴다. 동적 할당이라 D: 공간은 실제로 쓴 만큼만 든다 |

추천 이유: 지금 단계에서는 A로도 충분하다. 공간이 부족해지면 나중에 B를 추가로 적용할 수 있다. A를 했다고 B를 못 하게 되는 것은 아니다.

### 결정 2: 대용량 다운로드 승인 (SOC VM 안에서)

| 항목 | 예상 크기 |
|---|---|
| apt 패키지 (Docker CE 등) | 약 0.2 GB |
| Wazuh 이미지 3개 (manager, indexer, dashboard) | 약 2.5 GB (추정) |
| Shuffle 이미지 (backend, frontend, orborus, OpenSearch 3.2.0) | 약 2–3 GB (추정) |
| **합계** | **약 5–6 GB** |

- SOC VM의 디스크(D:)에 저장된다. 정확한 크기는 받은 뒤에 기록한다.

## 3. 핵심 설계 (승인되면 이대로 구현)

### 3.1 메모리 예산 (SOC 8.9GB 안에서)

| 구성 요소 | 설정 | 예상 사용량 |
|---|---|---|
| OS + Docker | | 약 0.6 GB |
| Wazuh indexer | 힙 1GB (기본값 유지) | 약 1.8 GB |
| Wazuh manager | | 약 0.8 GB |
| Wazuh dashboard | | 약 0.6 GB |
| Shuffle OpenSearch | 힙 **3GB → 1GB로 축소** | 약 1.8 GB |
| Shuffle backend, frontend, orborus | | 약 0.6 GB |
| ML API (다음 단계) | | 약 0.3 GB 예약 |
| **합계** | | **약 6.5 GB** (여유 약 2.4GB) |

- 위 수치는 추정이다. 각 단계를 올린 뒤 `docker stats`로 실측해서 기록한다.
- OpenSearch 두 개가 한 VM에서 돈다. 메모리가 가장 걱정되는 부분이다. 부족하면 Shuffle을 Wazuh와 동시에 띄우지 않는 방안을 대안으로 둔다.

### 3.2 포트와 노출 범위

- 모든 서비스는 **실습망 IP 192.168.3.10에만 바인딩**한다. NAT 인터페이스(관리망)에는 열지 않는다.

| 서비스 | 포트 | 접근 주체 |
|---|---|---|
| Wazuh dashboard | 443 | 호스트 브라우저 → https://192.168.3.10 |
| Wazuh manager (에이전트 등록·수신) | 1514, 1515 | 타깃 VM의 Wazuh 에이전트 |
| Wazuh API | 55000 | Shuffle (컨테이너 간 통신) |
| Shuffle UI | 3443 | 호스트 브라우저 → https://192.168.3.10:3443 |
| Wazuh indexer | 9200 | **외부에 노출하지 않음** (컨테이너 내부만) |
| Shuffle OpenSearch | 9200 | **외부에 노출하지 않음** (9200 충돌 해결) |

### 3.3 커널·OS 설정

| 설정 | 이유 |
|---|---|
| `vm.max_map_count=262144` | OpenSearch 필수 요건. 영구 적용 (`/etc/sysctl.d/`) |
| `vm.swappiness=1` | 검색 엔진이 swap으로 밀려나 느려지는 것을 줄인다. swap 자체는 끄지 않는다(메모리 부족 시 안전장치) |
| 시간대 Asia/Seoul, chrony | 로그 시간 정렬. 탐지·상관 분석에 필수 |

### 3.4 비밀번호와 인증서

- Wazuh의 기본 비밀번호(`admin/SecretPassword` 등)는 **쓰지 않는다**. 첫 프로비저닝 때 무작위 비밀번호를 생성해서 `soc/secrets/`에 저장한다. 이 폴더는 git에서 제외하고, 호스트에서 열어 볼 수 있다.
- Wazuh 인증서는 공식 `wazuh-certs-generator` 컨테이너로 생성한다. 실습용 자체 서명 인증서라서 브라우저 경고가 뜨는 것은 정상이다.
- 학생마다 비밀번호가 다르게 생성된다. 원클릭 스크립트가 마지막에 접속 정보를 안내한다.

### 3.5 버전 고정 (재현성)

- Wazuh 이미지는 `4.14.11`, Shuffle 이미지는 `2.3.0`, OpenSearch는 `3.2.0`으로 고정한다. Docker CE는 설치한 버전을 기록하고, 필요하면 고정한다.
- 업스트림 compose 파일을 그대로 가져다 쓰지 않는다. 저장소 안에 우리 버전(포트 바인딩, 힙, 태그를 수정한 것)을 둔다. 업스트림에서 무엇을 바꿨는지는 문서에 남긴다.

## 4. 진행 순서 (단계마다 검증하고 화면을 남긴다)

| 단계 | 내용 | 검증 기준 |
|---|---|---|
| 5a | base + disk + docker | `df -h /`가 약 62GB, `docker run hello-world` 성공, sysctl 값 확인 |
| 5b | Wazuh | 컨테이너 3개 healthy. 호스트 브라우저에서 대시보드 로그인. 메모리 실측 |
| 5c | Shuffle | 컨테이너 정상, UI 접속, 두 스택 동시 메모리 실측 |
| 5d | (다음) Rocky·Kali에 Wazuh 에이전트 설치, 에이전트 연결 확인 | |
| 이후 | ML API, Shuffle ↔ Wazuh 연동, 승인 기반 Active Response | 별도 설계안 |

- 각 단계 끝에서 `vagrant up soc --provision`을 **두 번** 실행한다. 두 번째 실행에서 아무것도 바뀌지 않는지(changed=0) 확인해서, 다시 실행해도 안전한지(멱등성) 검증한다.
