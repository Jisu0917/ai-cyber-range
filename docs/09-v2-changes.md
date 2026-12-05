# 09. v2 변경점 (GUI · 수동 실행 · Ollama)

v2 는 **16GB 노트북 전용 lite 프로필**을 학생 실습에 더 맞게 바꾼 버전이다. v1(헤드리스, 호스트에서 명령 전송)은 `git checkout v1.0` 으로 그대로 쓸 수 있다. standard 프로필의 동작은 v1 과 같다(헤드리스).

## 1) lite 를 GUI 로

- **동작:** lite 프로필이면 모든 VM 이 VMware 창으로 뜬다(`v.gui = true`). Kali·SOC·타깃에 가벼운 **XFCE 데스크톱 + 자동 로그인(vagrant)** 을 프로비저닝으로 설치한다. 화면에 마우스 커서와 터미널 창이 보인다.
- **어디서:** `vagrant/Vagrantfile` 의 `PROFILES[...][:gui]`, `GUI` 변수, provider 의 `v.gui = GUI`. 데스크톱 설치는 `scripts/guest/desktop-setup.sh`.
- **강제 지정:** `RANGE_GUI=on|off` (프로필 기본값보다 우선). 예) standard 를 GUI 로 보려면 `$env:RANGE_GUI='on'`.
- **배포판별:** Kali=`kali-desktop-xfce`(대개 이미 있음), Ubuntu=`xfce4`+`lightdm`(no-recommends), Rocky=EPEL `Xfce` 그룹 + `lightdm`. 모두 자동 로그인 + 화면잠금/절전 off.
- **멱등:** `/etc/range-desktop.done` 마커가 있으면 설치를 건너뛰고 디스플레이 매니저만 확인한다. GUI off 로 먼저 만든 VM 도 다음 `vagrant up` 때 데스크톱이 붙는다.
- **메모리:** 데스크톱은 VM 당 약 0.3~0.5GB 추가. 그래서 lite VM 할당을 조정했다.

| VM | v1 lite | v2 lite | 비고 |
|---|---|---|---|
| SOC | 6144 MB | 6144 MB | 그대로 (v1 측정 시 2.2GB 여유) |
| Kali | 1536 MB | 2048 MB | 데스크톱+브라우저 여유 |
| 타깃(Rocky/Ubuntu) | 1024 MB | 1280 MB | 데스크톱 여유 |
| 시나리오 A 합계 | 8.5 GB | **약 10 GB** | |

> 16GB 노트북에서 여유가 빠듯하다. 실습 중 호스트의 브라우저 탭·Steam·Epic·Docker Desktop 을 종료한다. 아직 실측 전이므로, 반 친구의 실제 16GB 노트북에서 한 번 확인할 것(09-01 측정 예정).

## 2) 공격·방어를 학생이 직접 실행

- `setup.ps1` 은 VM 을 켜고 검증만 한다. **공격/방어 스크립트를 자동 실행하지 않는다**(v1 과 같되, 문서·배치를 수동 실행 중심으로 정리).
- 학생용 스크립트는 `scripts/lab/<역할>/` 에 있고, `vagrant up` 때마다 각 VM 의 `~/lab/` 로 복사된다(`scripts/guest/lab-install.sh`). **복사만 하고 실행은 하지 않는다.**
- 각 VM 바탕화면에 `README.txt` 와 **"Lab Terminal"** 실행 아이콘(`~/lab` 에서 터미널 열기)이 생긴다. 터미널에도 안내 한 줄이 뜬다.
- 래퍼 스크립트는 기존 `scripts/guest/*`(attack-ssh-bruteforce.sh 등)를 그대로 호출한다. 로직 중복 없음.

| 자리(VM) | `~/lab` 안에서 |
|---|---|
| Kali | `./01-scan.sh` → `./02-attack-ssh.sh`(A)/`./02-attack-smb.sh`(B) → `./03-reach-test.sh` |
| SOC | `sudo ./01-watch-pending.sh` → `sudo ./02-approve.sh yes\|no` → `sudo ./03-show-block.sh` |
| 타깃 | `sudo ./show-block.sh` (차단 규칙 확인만) |

- "직접 승인" 원칙은 v1 그대로다: 차단은 사람이 `02-approve.sh yes` 를 실행한 뒤에만 일어난다.

## 3) Ollama(무료 LLM) 선택 연동

- ML API 의 판정(공격 확률·차단 권고)은 **그대로 scikit-learn 모델**이 한다(결정적). LLM 은 그 수치를 바꾸지 않고, 보고서에 **한국어 설명 2~3문장만** 덧붙인다.
- **기본 꺼짐.** `LLM_PROVIDER=none` 이면 v1 과 동일한 규칙 기반 보고서만 나온다.
- 켜는 법 (호스트에서 Ollama 를 띄운 경우). `ansible/vars/soc.yml` 이나 extra 변수에 지정하고 `vagrant provision soc`:

  ```yaml
  ml_llm_provider: ollama
  ml_ollama_url: "http://host.docker.internal:11434"   # 컨테이너→Windows 호스트
  ml_ollama_model: "llama3.2:1b"                        # 작은 모델만 (16GB lite)
  ```

- 컨테이너는 `host.docker.internal`(= `host-gateway`)로 호스트의 Ollama 에 접속한다. 코드: `ml/app.py` 의 `llm_note()`, 템플릿: `soc/ml/docker-compose.yml.j2`, 기본값: `ansible/roles/ml_api/defaults/main.yml`.
- **실패해도 안전:** Ollama 가 응답하지 않으면(타임아웃·미설치) 조용히 규칙 기반 보고서로 돌아간다. `/health` 에 `llm: off|<모델명>`, `/report` 응답에 `llm_used: true|false` 가 나온다.
- **주의:** 16GB lite 는 VM 안에 LLM 을 띄울 여유가 없다. Ollama 는 **호스트에서** 작은 모델(1~2B)로만. 여유가 없으면 켜지 않아도 실습에 지장 없다.

## 호환성

- standard 프로필: 변경 없음(헤드리스, 자동 추천 그대로).
- ML 이미지 버전이 `2.0.0` 으로 올라가 다음 provision 때 한 번 재빌드된다(모델 재학습, 고정 시드).
- `scripts/guest/*` 의 기존 검증·공격 스크립트는 그대로 유지(래퍼가 호출).
