# 05. SOC 프로비저닝 기록 (5a, 5b, 5c 완료, TS-020 조치)

설계: [05-soc-design.md](05-soc-design.md) (디스크 A안 승인) / 단계별 화면: [screenshots/README.md](screenshots/README.md)의 `05-01` ~ `05-23`

## 실행 방법 (재현)

```powershell
. E:\CHUCHU\security-lab\ai-cyber-range\scripts\env.ps1
cd E:\CHUCHU\security-lab\ai-cyber-range\vagrant
vagrant up soc            # 이미 켜져 있으면 생략
vagrant provision soc     # ansible/soc.yml 실행 (다시 실행해도 안전, changed=0)
```

검증:

```powershell
vagrant ssh soc -c 'bash /vagrant/scripts/guest/verify-soc-base.sh'
vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/verify-wazuh.sh 192.168.3.10'
vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/verify-shuffle.sh 192.168.3.10'
```

## 구성 파일

| 파일 | 역할 |
|---|---|
| `vagrant/Vagrantfile` | SOC에 `ansible_local` 연결. VM 안에 `ansible-core==2.17.14`를 설치하고, `lab_ip`를 extra_vars로 넘긴다 |
| `ansible/soc.yml` | 역할 순서: base → disk → docker → wazuh → shuffle |
| `ansible/vars/soc.yml` | 시간대, sysctl, 패키지, 경로 |
| `ansible/roles/base` | 시간대 Asia/Seoul, chrony, `vm.max_map_count=262144`, `vm.swappiness=1` |
| `ansible/roles/disk` | 루트 LV를 VG 여유 공간까지 확장 (`lvextend -r -l +100%FREE`) |
| `ansible/roles/docker` | Docker CE 공식 apt 저장소, compose plugin, vagrant를 docker 그룹에 추가 |
| `ansible/roles/wazuh` | wazuh-docker 4.14.11 single-node. 비밀번호·해시·인증서는 1회만 생성 |
| `soc/wazuh/docker-compose.yml.j2` | upstream compose를 수정한 버전 (포트 바인딩, 9200 비공개, 비밀번호, mem_limit) |
| `ansible/roles/shuffle` | Shuffle 2.3.0. `shuffle_enabled`로 켜고 끈다(lite 대비). 비밀번호·키는 1회만 생성 |
| `soc/shuffle/docker-compose.yml.j2`, `env.j2` | upstream을 수정한 버전 (태그·digest 고정, 포트 바인딩, OpenSearch 비공개·힙 축소, TZ, APP_REPLICAS 1) |
| `soc/secrets/` | 생성된 비밀번호, 해시, `ACCESS-wazuh.txt`, `ACCESS-shuffle.txt` (**git 제외**) |
| `scripts/guest/*.sh` | VM 안에서 실행하는 점검·검증 스크립트 (PASS/FAIL) |

## 5a: base, disk, docker

| 항목 | 결과 |
|---|---|
| 첫 실행 | 2.7분, ok=19 changed=9 failed=0 |
| 재실행 | 0.4분, **changed=0** (멱등) |
| 루트 FS | 31 GB → **61 GB** (VG 여유 0) |
| Docker | Engine 29.10.1, Compose v5.8.1, `hello-world` 성공 |
| 검증 | `verify-soc-base.sh` **8/8 PASS** |

## 5b: Wazuh 4.14.11

| 항목 | 결과 |
|---|---|
| 1차 시도 | YAML 문법 오류로 시작 전에 실패 (TS-011). 따옴표로 수정 + `--syntax-check` 도입 |
| 2차 실행 | 4.0분, ok=34 changed=13 failed=0. 대시보드는 약 30초 만에 응답 |
| 재실행 | 1.0분, **changed=0** (비밀번호, 해시, 인증서를 다시 만들지 않음) |
| 검증 | `verify-wazuh.sh` **8/8 PASS** |

검증 세부:
- 생성한 admin 비밀번호 → 인덱서 200. 기본값 `SecretPassword` → **401로 거부**.
- 대시보드 `https://192.168.3.10` 200, 대시보드 인증 200, Wazuh API 토큰 발급 200.
- SOC에서 열린 포트는 `192.168.3.10`의 1514, 1515, 443, 55000(tcp)과 514(udp)뿐이다. **9200은 열려 있지 않다.**
- 호스트에서: 443 접속 성공, 9200 접속 실패(의도한 대로).

메모리 실측 (`docker stats`, 시작 2분 후 유휴 상태):

| 컨테이너 | 사용 / 제한 |
|---|---|
| wazuh.indexer | 1.42 GiB / 2 GiB |
| wazuh.manager | 0.55 GiB / 1 GiB |
| wazuh.dashboard | 0.17 GiB / 1 GiB |
| **합계** | **약 2.1 GiB** |

- SOC 게스트 전체: used 2.26 GB, buff/cache 6.4 GB, available 6.36 GB
- 호스트 (SOC만 실행): 사용 16.8 / 23.7 GB. vmware-vmx WorkingSet 수치를 해석할 때의 주의점은 TS-015 참고.

## 대시보드 접속 (사용자 확인용)

1. Edge에서 `https://192.168.3.10` 접속
2. 인증서 경고가 뜨면 "고급 → 계속" (실습용 자체 서명 인증서, TS-014)
3. 사용자 `admin`. 비밀번호는 `ai-cyber-range\soc\secrets\ACCESS-wazuh.txt`에 있다.

## 업스트림 대비 변경 사항 (wazuh-docker v4.14.11 single-node)

| 항목 | upstream | 이 프로젝트 |
|---|---|---|
| 게시 포트 | `0.0.0.0`에 1514, 1515, 514/udp, 55000, 443, **9200** | `{{ lab_ip }}`에만 바인딩. **9200은 게시하지 않음** |
| 비밀번호 | `SecretPassword`, `kibanaserver`, `MyS3cr37P450r.*-` | 무작위 생성 (`soc/secrets`) |
| internal_users.yml | 기본 해시 | admin, kibanaserver 해시를 교체 (indexer `hash.sh`로 생성) |
| mem_limit | 없음 | indexer 2g, manager 1g, dashboard 1g |

## 5c: Shuffle 2.3.0

| 항목 | 결과 |
|---|---|
| 1차 실행 | 2.9분, failed=0. 그러나 검증에서 admin 로그인 403 (TS-016), OpenSearch 메모리 99.8% (TS-017) |
| 2차 검증 | 로그인 429. 검증 스크립트가 로그인을 너무 많이 시도해서 로그인 제한에 걸림 → 스크립트 수정 |
| 수정 후 실행 | admin 계정이 생길 때까지 대기하는 작업 추가, OpenSearch 제한 2g → 성공 |
| 재실행 | Docker Hub 429로 실패 (TS-019) → 이미지가 없을 때만 받도록 수정 → **changed=0, failed=0** |
| 검증 | `verify-shuffle.sh` **10/10 PASS** |

검증 세부:
- 프런트엔드 `https://192.168.3.10:3443` 200, 백엔드 헬스 200.
- admin 로그인: 생성한 비밀번호 200, 틀린 비밀번호 401.
- Shuffle OpenSearch: 생성한 비밀번호 200, upstream 기본값 `StrongShufflePassword321!` → **401로 거부**.
- 열린 포트는 `192.168.3.10`의 3001, 3002, 3443, 3444, 5001뿐이다. 9200은 열려 있지 않다.

메모리 실측 (Wazuh + Shuffle 동시 실행, 유휴 상태):

| 컨테이너 | 사용 / 제한 |
|---|---|
| shuffle-opensearch | 1.56 GiB / 2 GiB |
| wazuh.indexer | 1.44 GiB / 2 GiB |
| wazuh.manager | 0.45 GiB / 1 GiB |
| wazuh.dashboard | 0.17 GiB / 1 GiB |
| shuffle-backend | 0.12 GiB / 512 MiB |
| shuffle-security, orborus, frontend | 약 0.1 GiB 합계 |
| **합계** | **약 3.95 GiB** |

- SOC 게스트: used 4.17 GB, available 4.28 GB / 호스트 사용 16.6 / 23.7 GB (SOC만 실행)

### 5c 후속: Shuffle 자동 다운로드 줄이기 (TS-020, 사용자 결정 "조사 후 줄이기")

| 대상 | 원인 (소스 확인) | 조치 |
|---|---|---|
| `tenzir/tenzir:main` (1.88 GB, 버전 고정 안 됨) + `tenzir-node` 컨테이너 (시작 실패, 5초마다 재시도) | orborus는 `SHUFFLE_SKIP_PIPELINES`가 비어 있으면 파이프라인을 기본으로 켠다 | orborus에 `SHUFFLE_SKIP_PIPELINES=true`, `SHUFFLE_PIPELINE_ENABLED=false` 추가. 이전 설치의 컨테이너·이미지는 역할에서 삭제 |
| 기본 앱 이미지 `frikky/shuffle:*` 9개 (약 7.1 GB) | 백엔드는 앱이 10개 미만이면 GitHub python-apps를 clone한다. 끄는 설정은 없다 | **유지.** 자동 방어 흐름에 `shuffle-tools`, `http`가 필요하고, 지워도 사용할 때 다시 빌드된다 |

| 항목 | 결과 |
|---|---|
| 1차 실행 | 0.7분, changed=4 (compose 변경 → orborus만 재생성, Tenzir 컨테이너·이미지 삭제) |
| 재실행 | 처음에는 changed=1 (`docker rm -f`가 없는 컨테이너에도 0을 돌려줌) → 존재 확인 후 삭제하도록 수정 → **changed=0** |
| 검증 | `verify-shuffle.sh` **13/13 PASS** (Tenzir 검사 3개 추가) |
| 재발 여부 | orborus 2분 넘게 실행: Tenzir 컨테이너 0, 이미지 0, pull 0건 (`check-tenzir-gone.sh`) |
| Docker 이미지 합계 | 16.96 GB → **15.08 GB** |
| 메모리 | 컨테이너 합계 3881 MiB, SOC 게스트 used 4.09 GB (Tenzir는 시작하지 못했었으므로 변화 거의 없음) |

화면: `05-20`(조치 전) ~ `05-23`(조치 후). 상세는 [automation-notes.md](automation-notes.md)의 TS-020.

## Shuffle 접속 (사용자 확인용)

1. Edge에서 `https://192.168.3.10:3443` 접속 (인증서 경고가 뜨면 "고급 → 계속")
2. 사용자 `admin`. 비밀번호는 `ai-cyber-range\soc\secrets\ACCESS-shuffle.txt`에 있다.