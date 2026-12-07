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

| 컴포넌트 | 런타임 | 대략 메모리(idle) | lite mem_limit | standard mem_limit |
|---|---|---|---|---|
| Vault | Go | ~70 MB | 256m | 256m |
| Keycloak | JVM(Quarkus) | ~400–600 MB | 640m(heap 384m) | 768m(heap 512m) |

→ Vault는 가볍지만 **Keycloak(JVM)** 이 추가 ~0.7–1 GB를 쓴다. lite의 2.2 GiB 여유로는 **모든 VM을 동시에 켠 채로는 무리**다.

**권장 운영:**
- **standard(24GB+)**: 제약 없이 `RANGE_ACCESS_CONTROL=on`.
- **lite(16GB)**: 접근통제는 **타깃을 끈 상태(SOC+Kali만)** 로 시연한다. 원래도 lite는 "SOC+Kali+타깃 1대"만 동시에 켜는 운영이므로, SSO/Vault 데모 시에는 타깃 대신 그 몫(1.0–1.3 GB)을 Keycloak에 쓴다. 즉 `vagrant up soc kali`(+필요 시 provision) 로 SOC+Kali만 띄운다.
- 실제 16GB 노트북 수용 여부는 켠 뒤 `verify-access-control.sh`의 `docker stats` 출력과 호스트 사용량으로 확정한다(측정값을 이 문서 하단에 기록).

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
  - 데모 유저: `socadmin`(soc-admin), `analyst`(soc-analyst). 비번은 생성되어 `soc/secrets/keycloak_demo_*`에 저장(응답/커밋 비노출).
- Keycloak admin: `admin` / `soc/secrets/keycloak_admin_password`.

### OIDC 연동 흐름
- **Wazuh 대시보드(OpenSearch Dashboards + opensearch-security):**
  1. 백엔드: `scripts/guest/wazuh-oidc-apply.sh`가 인덱서 컨테이너 안에서 보안 REST API로 `openid_auth_domain`을 **추가**(기존 `basic_internal_auth_domain` 유지)하고, 역할 매핑을 추가한다(`all_access←soc-admin`, `readall/kibana_user←soc-analyst`). PATCH라 **멱등**(이미 있으면 skip).
  2. 대시보드: `opensearch_dashboards.yml`에 OIDC 블록을 `blockinfile`로 추가(`auth.type: ["basicauth","openid"]` → **SSO 버튼 + basic 폴백 동시**). 대시보드 재시작으로 적용.
  - 로그인: `https://{{lab_ip}}` → "Log in with single sign-on" → Keycloak(`socadmin`/`analyst`).
- **Shuffle:** `scripts/guest/shuffle-oidc-apply.sh`가 Shuffle API로 org SSO(OpenID)를 best-effort 설정한다. Shuffle 릴리스마다 API 모양이 달라서 `failed_when: false`다. **확정되지 않으면 UI에서 마무리**: Shuffle 로그인 → Admin → SSO/OpenID → 아래 값 입력. 클라이언트/역할/유저는 Keycloak에 이미 있으니 org SSO 필드만 채우면 된다.
    - Authorization URL: `http://{{lab_ip}}:8080/realms/range/protocol/openid-connect/auth`
    - Token URL: `http://{{lab_ip}}:8080/realms/range/protocol/openid-connect/token`
    - Client ID: `shuffle`, Client Secret: `soc/secrets/oidc_shuffle_client_secret`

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

## 측정값 기록 (실행 후 채움)

| 항목 | lite | standard |
|---|---|---|
| Vault 메모리(docker stats) | _채움_ | _채움_ |
| Keycloak 메모리(docker stats) | _채움_ | _채움_ |
| SOC 게스트 가용(접근통제 on) | _채움_ | _채움_ |
| 16GB 수용 판정 | _채움_ | — |
