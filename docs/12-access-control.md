# 12. 접근통제 자동화 (Keycloak IdP/SSO + HashiCorp Vault)

SOC에 **접근통제(access control)** 계층을 추가한다. 블루팀 방어 컴포넌트다.

- **Keycloak** — IdP/SSO. Wazuh 대시보드와 Shuffle 로그인에 OIDC 기반 SSO를 적용하고, 역할(`soc-admin`/`soc-analyst`)을 둔다.
- **HashiCorp Vault** — 시크릿 매니저. `soc/secrets/`에 평문 파일로 두던 비밀(Wazuh 등록 비번, Slack 봇 토큰, 각 비번/키)을 Vault KV v2(`secret/range/*`)에 모으고, 프로비저닝과 스크립트가 Vault에서 읽게 한다(파일 폴백 유지).

## 핵심: 기본 OFF, 플래그로 ON

접근통제는 **옵트인**이다. 기본값은 **off**이고, off이면 `vault`·`keycloak` 역할이 **전혀 실행되지 않아** 기존 레인지가 그대로 동작한다(동작·멱등성 변화 0, 신규 컨테이너 0개).

```powershell
$env:RANGE_ACCESS_CONTROL = 'on'      # 이 PowerShell 창에서만. 끄려면 'off' 또는 창을 새로 연다
vagrant up soc --provision            # 이미 켜져 있으면: vagrant reload soc --provision
```

Vagrantfile이 `RANGE_ACCESS_CONTROL`을 읽어 Ansible 변수 `range_access_control`로 넘긴다(`RANGE_SHUFFLE` 패턴과 동일). `ansible/soc.yml`의 두 역할은 `when: range_access_control | default(false) | bool`로 게이트된다.

### 메모리 근거 (왜 기본 off인가)

lite(학생 16GB PC)에서 SOC는 6GB다. 실측(`docs/automation-notes.md` E.6)상 Wazuh+Shuffle 컨테이너가 이미 약 3.07 GiB를 쓰고, SOC 게스트 가용 메모리는 약 2.2 GiB다. Wazuh 인덱서(1.14/1.5 GiB, 76%)와 Shuffle OpenSearch(1.02/1.25 GiB, 81%)가 이미 빠듯하다.

| 컴포넌트 | 런타임 | 실측 메모리(lite) | lite mem_limit | standard mem_limit |
|---|---|---|---|---|
| Vault | Go | 37–93 MiB | 256m | 256m |
| Keycloak | JVM(Quarkus) | 558–605 MiB (heap 384m + 비힙 ~220 MiB) | 768m(heap 384m) | 1024m(heap 512m) |

처음 설계는 lite 640m였지만, 실측에서 Keycloak이 605 MiB(94%)까지 올라가 OOM kill 위험이 있어 768m로 올렸다. mem_limit은 상한일 뿐 미리 잡아두는 양이 아니다.

→ Vault는 가볍고, **Keycloak(JVM)** 이 실측 약 560 MiB를 쓴다(아래 측정값).

**중요: 호스트 RAM은 늘지 않는다.** Keycloak·Vault는 SOC VM **안의** 컨테이너라서, SOC VM에 이미 할당된 6 GB(lite) 안에서 돈다. VM 크기는 바뀌지 않으므로 호스트(16GB 노트북) 사용량은 접근통제를 켜도 그대로다. 줄어드는 것은 **SOC 게스트 안의 여유 메모리**다(lite 실측 약 2.2 GiB → 약 1.25 GB).

**권장 운영:**
- **standard(24GB+)**: 제약 없이 `RANGE_ACCESS_CONTROL=on`.
- **lite(16GB)**: on 가능. 평소 lite 운영(SOC+Kali+타깃 1대)을 그대로 쓴다. 다만 SOC 게스트 여유가 약 1.1–1.25 GB로 줄고 Keycloak이 약 600 MiB를 쓰므로, 대시보드를 무겁게 쓰는 시연 중에는 `free -m`/`docker stats`를 지켜본다. 여유가 부족하면 Keycloak 시연 후 `docker compose -f /opt/range/keycloak/docker-compose.yml stop`으로 잠시 내린다(Vault는 계속 켜 둬도 50–90 MiB).

## 구성 요소

### Vault (`ansible/roles/vault`)
- SOC에 Docker 컨테이너(`hashicorp/vault`)로 뜬다. **파일 스토리지 백엔드**(named volume `vault_data`), 데이터는 재부팅/컨테이너 재생성에도 영속.
- **포트**: `{{lab_ip}}:8200`과 `127.0.0.1:8200`에만 바인딩(0.0.0.0/NAT 노출 안 함). TLS는 비활성(격리 실습망+루프백 한정).
- **초기화/언실(1회)**: 역할이 `operator init`(키 share 1개)을 호출하고, unseal key와 root token을 **VM 로컬 root 전용**(`/opt/range/vault/unseal.key`, `root.token`)과 **공유 폴더**(`soc/secrets/vault_unseal_key`, `vault_root_token`, git-ignored)에 저장한다. 그 뒤 자동 언실.
- **재부팅**: Vault는 부팅 시 항상 sealed 상태다. `range-vault-unseal.service`(systemd, docker 뒤 oneshot)가 `/opt/range/vault/unseal.sh`로 자동 언실한다. `vagrant reload`/VM 리부트 모두 커버.
- **시딩(멱등, additive)**: 기존 파일 생성 로직은 **소스 오브 트루스 그대로**. `scripts/guest/vault-seed.sh`가 `soc/secrets/<name>` 파일을 읽어 `secret/range/<name>`에 넣는다(값이 같으면 skip → `changed=0`). 없는 파일은 건너뛴다.
  - `vault` 역할은 비번 생성 역할(wazuh/shuffle/ml)보다 **뒤**(soar 다음)에 돌아서, 첫 실행에도 이미 생성된 파일을 시드한다.

> **라이선스 주의:** Vault는 BUSL-1.1(비상용·비경쟁)이다. 격리된 교육용 레인지는 이에 해당한다. 상용/운영 용도라면 OpenBao(MPL 포크)로 교체를 검토한다.

### Keycloak (`ansible/roles/keycloak`)
- SOC에 Docker 컨테이너(`quay.io/keycloak/keycloak`)로 뜬다. `start-dev --import-realm`, **임베디드 H2(파일)** 로 별도 DB 컨테이너 없이(메모리 절약) 동작. 데이터는 volume `keycloak_data`에 영속. HTTP, 포트 `{{lab_ip}}:8080`/루프백 한정.
- realm **`range`** 를 import JSON으로 선언적 생성:
  - 클라이언트 2개: `wazuh-dashboard`, `shuffle` (OIDC confidential). 시크릿은 Vault가 생성(`secret/range/oidc_*_client_secret`).
  - 역할: `soc-admin`, `soc-analyst` (realm role → `roles` 클레임 매퍼).
  - 데모 유저: `socadmin`(soc-admin), `analyst`(soc-analyst). 비번은 생성되어 `soc/secrets/keycloak_demo_*`에 저장(응답/커밋 비노출). 레포의 다른 비번과 같은 규칙으로, 파일 값 뒤에 `.Aa9`를 붙인 것이 실제 비번이다. 완성된 비번은 `soc/secrets/ACCESS-keycloak.txt`에 있다(git-ignored).
- Keycloak admin: `admin` / `soc/secrets/ACCESS-keycloak.txt` 참고.
- 컨테이너 사용자: Vault는 `vault` 사용자, Keycloak은 uid 1000으로 돈다. 그래서 Vault 설정 파일(비밀 없음)은 `0644`, Keycloak realm import(클라이언트 시크릿 포함)는 uid 1000 소유 `0600`으로 둔다. root 전용(`0640`/`0600 root`)이면 두 컨테이너 모두 설정을 못 읽어 재시작을 반복한다(실측).

### OIDC 연동 흐름
- **Wazuh 대시보드(OpenSearch Dashboards + opensearch-security):**
  1. 백엔드: `scripts/guest/wazuh-oidc-apply.sh`가 현재 보안 설정을 REST로 **읽고**(admin은 읽기 가능), `jq`로 `openid_auth_domain`(기존 `basic_internal_auth_domain` 유지)과 역할 매핑(`all_access←soc-admin`, `readall/kibana_user←soc-analyst`, `kibana_user←soc-admin`)을 더한 뒤, **`securityadmin.sh` + admin 인증서**로 해당 타입(`config`, `rolesmapping`)만 올린다. 이미 있으면 skip(**멱등**).
     - 왜 REST PATCH가 아닌가: opensearch-security는 `securityconfig` 변경과 예약(reserved) 매핑(`all_access`) 변경을 REST에서 **403으로 거부**한다(실측). Wazuh SSO 공식 절차도 `securityadmin.sh`를 쓴다.
     - wazuh 역할은 보안 인덱스를 첫 부팅 때 한 번만 시드하고 `internal_users.yml`만 마운트하므로, 이후 provision이 이 변경을 덮어쓰지 않는다.
  2. 대시보드: `opensearch_dashboards.yml`에 OIDC 블록을 `blockinfile`로 추가(`auth.type: ["basicauth","openid"]` → **SSO 버튼 + basic 폴백 동시**). 대시보드 재시작으로 적용.
  - 로그인: `https://{{lab_ip}}` → "Log in with single sign-on" → Keycloak(`socadmin`/`analyst`). 비번은 `soc/secrets/ACCESS-keycloak.txt`.
  - 실패해도 provision은 멈추지 않는다(basic 로그인은 그대로). 대신 경고를 출력하고, `verify-access-control.sh`가 FAIL로 잡는다.
- **Shuffle — 알려진 한계 (Shuffle 2.3.0 오픈소스):** Keycloak에 `shuffle` 클라이언트는 만들어 두지만, **Shuffle이 org SSO 설정을 저장하지 않는다.** `scripts/guest/shuffle-oidc-apply.sh`는 Shuffle UI(Admin → Organization → SSO)가 보내는 것과 **같은 요청**(`POST /api/v1/orgs/<id>`, `sso_config`의 `client_id`/`client_secret`/`openid_authorization`/`openid_token`)을 보낸다. API는 `success: true`를 돌려주고 백엔드 로그도 "Org updated"라고 남기지만, Shuffle OpenSearch의 org 문서에는 SSO 필드가 모두 빈 값으로 남는다(2026-12-07 실측). UI도 같은 호출이라 결과가 같을 것으로 본다. 그래서 스크립트는 저장 후 **다시 읽어 확인**하고, 저장되지 않았으면 성공으로 표시하지 않고 경고만 남긴다. Shuffle 로그인은 기존 admin 비밀번호로 그대로 된다. Shuffle 쪽 SSO가 필요하면 SSO를 지원하는 Shuffle 버전/에디션에서 Admin → SSO에 아래 값을 넣는다.
    - Authorization URL: `http://{{lab_ip}}:8080/realms/range/protocol/openid-connect/auth`
    - Token URL: `http://{{lab_ip}}:8080/realms/range/protocol/openid-connect/token`
    - Client ID: `shuffle`, Client Secret: Vault `secret/range/oidc_shuffle_client_secret`(또는 `soc/secrets/oidc_shuffle_client_secret`를 소문자로)

## Vault를 쓰는 스크립트 (파일 폴백)

`scripts/guest/shuffle-soar.py`와 `slack-soar-bridge.py`의 `secret()`은 **`VAULT_ADDR`+`VAULT_TOKEN`이 환경에 있으면 Vault에서** 읽고, 없거나 오류면 **기존 파일로 폴백**한다. 접근통제 off에서는 두 변수가 없으니 예전과 완전히 동일하게 동작한다.

SOC에서 수동으로 Vault를 쓰려면:
```bash
source /opt/range/vault/range-vault.env     # VAULT_ADDR, VAULT_TOKEN (root 전용)
/opt/range/vault/vault-get.sh slack_bot_token
# 또는 스크립트 실행 시 위 env를 함께 주면 slack-soar-bridge.py가 Vault에서 토큰을 읽는다
```

## 검증

```bash
vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/verify-access-control.sh <lab_ip>'
```
Vault(기동/init/unseal/KV 시드/언실 서비스/포트 바인딩), Keycloak(기동/realm discovery/포트), Wazuh OIDC(대시보드 블록·인덱서 openid 도메인), 그리고 `docker stats` 메모리를 출력한다.

**off 회귀(가장 중요):** `RANGE_ACCESS_CONTROL`을 끄고 `vagrant provision soc`를 다시 돌리면 기존 검증(`verify-wazuh` 8/8, `verify-shuffle` 13/13, `verify-agents`)이 그대로여야 하고, SOC 2회차 `changed=0`, Vault/Keycloak 컨테이너 0개여야 한다.

## 롤백 / 끄기

- 끄기: `RANGE_ACCESS_CONTROL=off`로 두면 다음 provision에서 두 역할이 skip된다. 이미 떠 있던 Keycloak/Vault 컨테이너는 `docker compose -f /opt/range/{keycloak,vault}/docker-compose.yml down`으로 내린다.
- Wazuh 대시보드는 `basicauth`를 계속 지원하므로(멀티 auth) basic 로그인은 끈 뒤에도 그대로 된다. 대시보드 yml의 OIDC 블록을 완전히 제거하려면 `blockinfile` 마커 구간을 지우고 대시보드를 재시작한다.
- 비밀 재생성: `soc/secrets/`의 해당 파일을 지우고 provision하면 다시 생성·시드된다(인증서/해시 재생성 주의는 기존 문서 참고).

## 실측 검증 기록 (2026-12-07, lite)

환경: 호스트 RAM 31.5 GB, VMware Workstation 26.0.1, lite 프로필(SOC 6144 MB/4vCPU), 기존에 설치돼 있던 레인지에 `RANGE_ACCESS_CONTROL=on`을 적용. 검증 중에는 SOC만 켜고, `verify-agents`를 돌릴 때만 Rocky를 잠깐 켰다.

| 항목 | lite 실측 | standard |
|---|---|---|
| Vault 메모리(docker stats) | 37–93 MiB / 256m | 미측정 |
| Keycloak 메모리(docker stats) | 558–605 MiB (heap 384m) | 미측정 (heap 512m, 제한 1024m) |
| SOC 게스트 가용(`free -m` available) | on: 약 1.1–1.25 GB (off였던 이전 실측: 약 2.2 GiB) | 미측정 |
| 호스트 RAM 변화 | 없음 (컨테이너는 SOC VM의 고정 6 GB 안에서 돈다) | 없음 |
| 16GB 수용 판정 | **수용 가능.** 호스트 비용은 그대로이고, SOC 안 여유가 약 1.1 GB로 줄어든다. 무거운 대시보드 시연 때는 여유를 지켜볼 것 | — |

| 검증 | 결과 |
|---|---|
| `verify-access-control.sh` | 11/11 PASS |
| Wazuh SSO 로그인(스크립트로 OIDC 코드 흐름 전체 수행) | `socadmin` → `all_access`, `analyst` → `readall` (읽기 전용), admin basic 로그인 HTTP 200 |
| on 멱등성 | 연속 provision 2회차 `changed=0`, `failed=0` |
| off 회귀 | 플래그 off provision `changed=0`, `failed=0` (vault/keycloak 역할 skip) 2회 |
| 기존 검증 (접근통제 on 상태) | `verify-wazuh` 8/8, `verify-shuffle` 13/13 |
| `verify-agents` (ready) | 4/5. `range-rocky registered and Active` FAIL은 접근통제와 무관: 이 PC의 Rocky VM 에이전트가 이전 실습망(192.168.79.10)을 바라보도록 설치돼 있었다(TS-008 유형). Rocky에서 192.168.3.10:1514/1515는 열려 있음. Rocky를 이 PC 실습망으로 다시 provision하면 해결 |
| Shuffle SSO | 미적용 (Shuffle 2.3.0 OSS가 org SSO 설정을 저장하지 않음, 위 "알려진 한계") |

참고: Keycloak 컨테이너가 다시 만들어지는 provision 중에 `The SSH connection was unexpectedly closed by the remote end`로 한 번 중단된 적이 있다. OOM은 없었고(커널 로그·컨테이너 OOMKilled 모두 없음) SOC 부하(load 8–10, Wazuh manager CPU 사용 높음) 속의 일시적 SSH 끊김이었다. 같은 명령을 다시 실행하면 정상 완료된다(이어서 `changed=0`).

검증에서 찾아 고친 버그 (모두 이 PR에 포함):
1. Vault 설정 파일이 root `0640` → 컨테이너의 `vault` 사용자가 못 읽어 재시작 반복. `0644`로(비밀 없음), 저장 경로를 이미지가 `vault` 소유로 바꿔 주는 `/vault/file`로.
2. Keycloak realm import가 root `0600` → uid 1000이 못 읽어 "Failed to run import". uid 1000 소유 `0600`으로.
3. Wazuh OIDC 백엔드 적용이 REST에서 403으로 거부됐는데 HTTP 코드를 안 봐서 "changed"로 거짓 보고. `securityadmin.sh` 방식으로 다시 작성하고 HTTP 코드/결과를 확인.
4. `ACCESS-keycloak.txt`가 파일만 가리켜 `.Aa9` 접미사가 빠진 비번을 안내. 완성된 비번을 적도록 수정(다른 ACCESS 파일과 같은 방식).
5. Vault 언실 스크립트가 jq `.sealed // true`로 `false`를 `true`로 읽어 매번 재언실("changed"). 조건식으로 수정 → on 2회차 `changed=0`.
6. Keycloak lite 메모리 제한 640m가 실사용(605 MiB)에 비해 빠듯 → 768m(standard 1024m).
7. Shuffle SSO 스크립트의 필드 이름이 UI와 달랐고(`openid_client_id` 등), 저장 여부를 확인하지 않음. UI와 같은 필드로 고치고 다시 읽어 확인하도록.
