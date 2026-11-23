# 인프라를 몰라도 한눈에 이해하는 `my-space` v2 전환 가이드

이 문서는 Kubernetes(k3s)나 인프라 운영이 익숙하지 않아도 **`my-space` v1을 v2로 바꿀 때 무엇을 왜 바꾸는지**, 그리고 **전환 당일 어떤 순서로 작업하면 되는지** 그림과 쉬운 비유로 정리한 실전 안내서입니다.

> [!TIP]
> **개인 홈랩의 가장 큰 장점 — "복잡하게 무중단으로 바꾸지 않아도 됩니다!"**
> 실무 대규모 서비스에서는 서버를 1초도 멈추지 않기 위해 v1과 v2를 동시에 호환시키는 복잡한 작업을 합니다. 하지만 `my-space`는 개인 홈랩이므로 **v1을 잠깐 끄고 → 데이터를 백업한 뒤 → v2 설정으로 한 번에 교체(Cutover)**하는 방식이 훨씬 단순하고 안전합니다.

---

## 1. 시작 전에 알아두는 핵심 인프라 용어 6가지 (1분 요약)

| 용어 | 쉬운 비유 | `my-space`에서의 역할 |
| :--- | :--- | :--- |
| **Ingress (인그레스)** | **건물 정문 & 안내 데스크** | 브라우저가 주소를 입력해 들어올 때, 어느 서버(Web, API, AI)로 보낼지 교통정리를 하는 문입니다. (우리 홈랩에서는 `Traefik`이 담당) |
| **ForwardAuth (포워드 오스)** | **정문 보안 검색대** | 정문(Traefik)에서 먼저 `Authelia`에게 "이 사람 로그인했나요?"라고 물어보고, 통과된 사람에게만 출입증 헤더(`Remote-User`)를 붙여 안으로 보냅니다. |
| **Secret (시크릿)** | **비밀번호 금고** | DB 비밀번호나 API 키를 코드에 적지 않고 Kubernetes 내부 금고에 넣어두었다가 서버가 켜질 때만 몰래 꺼내 쓰는 장치입니다. |
| **Image Digest (다이제스트)** | **컨테이너의 고유 지문 (`@sha256:...`)** | `:latest`라는 이름표는 언제든 내용물이 바뀔 수 있지만, `sha256` 지문은 전 세계에 단 하나뿐이라 **항상 똑같은 버전이 실행됨**을 보장합니다. |
| **Argo CD (아르고 시디)** | **자동 배달·동기화 로봇** | Git 저장소(`homelab-infra`)에 적힌 설정 파일을 보고, 홈랩 서버 상태를 Git과 똑같이 자동으로 맞춰줍니다. (GitOps) |
| **Cutover (컷오버)** | **가게 문 잠깐 닫고 리모델링 후 재오픈** | v1 서버를 잠깐 멈춘 뒤 백업하고, v2 설정과 이미지로 한 번에 갈아끼워 다시 켜는 단순·명쾌한 전환 방식입니다. |

---

## 2. 그림으로 보는 v1 → v2 핵심 변경점 3가지

### 변경 1. 정문을 하나로 합치기 (네트워크 & Ingress)

![v1 vs v2 네트워크 및 Ingress 비교](images/my-space-v2-network-cutover.jpg)

- **v1에서는 왜 위험했나요?**
  - v1에는 정문이 **2개**(`my-space.homelab.local`, `api.homelab.local`) 있었습니다.
  - 특히 `api.homelab.local`은 모든 경로(`/`)를 `api` 서버로 그대로 통과시켰습니다.
  - v2에서는 AI 서버가 노트를 대신 저장할 때 쓰는 **내부 전용 비밀 통로(`POST /internal/v1/documents`)**가 생기는데, `api.homelab.local` 정문이 남아 있으면 외부 브라우저에서도 이 내부 통로로 들어올 수 있게 됩니다.
- **v2에서는 어떻게 바꾸나요?**
  1. **`api.homelab.local` 정문(`k8s/apps/api/ingress.yaml`)을 아예 없앱니다.**
  2. 이제 모든 브라우저 요청은 **`my-space.homelab.local` 정문 1개(동일 출처, Same-Origin)**로만 들어옵니다.
     - `/` ➔ 웹 화면(`frontend`)
     - `/api` ➔ 메인 서버(`api`)
     - `/api/v1/ai` ➔ AI 서버(`ai`)
  3. `/internal/v1/documents`는 정문 목록에 없으므로 **외부에서는 절대 접근할 수 없고**, 오직 클러스터 안에서 `AI 서버 → API 서버`로만 전용 비밀키(`X-Internal-Service-Secret`)를 들고 통신합니다.
  4. 프론트엔드 설정(`VITE_API_BASE_URL`)도 더 이상 `api.homelab.local`을 쓰지 않고 같은 도메인(`/api` 또는 `https://my-space.homelab.local`)으로 바꿉니다.

> [!NOTE]
> **홈랩 LAN 관리 포트(`NodePort`, `infra-ingress`)와의 구분**
> `rustfs.homelab.local`이나 `NodePort(30900)`처럼 운영자가 집 LAN 안에서 관리용으로 쓰는 주소는 `my-space` 웹앱의 공개 경로와 분리되어 있습니다. 다만 클러스터 내부 파드끼리의 우회 접근을 막기 위해 v2 배포 전 k3s의 `NetworkPolicy` 집행 여부를 한 번 확인합니다.

---

### 변경 2. `:latest` 자동 덮어쓰기 끄고 "지문(Digest) 고정"으로 안전하게 배포하기

![v2 일괄 컷오버 및 Digest 고정 GitOps 파이프라인](images/my-space-v2-cutover-gitops.jpg)

- **v1에서는 왜 꼬일 수 있었나요?**
  1. **테스트 실패해도 배포됨**: 프론트엔드는 테스트 단계가 아예 없었고, 백엔드는 테스트(`ci.yml`)와 도커 빌드(`docker-publish.yml`)가 따로 놀아서 테스트가 깨져도 새 이미지가 만들어졌습니다.
  2. **롤백을 로봇이 덮어씀**: Argo CD에 붙어 있던 `Image Updater`가 `latest` 전략으로 자동 업데이트를 돌리고 있어서, 문제가 생겨 이전 버전으로 되돌려도 로봇이 몇 분 뒤 다시 `latest`로 덮어써 버리는 문제가 있었습니다.
- **v2에서는 어떻게 바꾸나요?**
  1. **CI 관문 잠그기**: 테스트·린트·빌드가 모두 초록불(Pass)일 때만 도커 이미지를 만들도록 GitHub Actions 워크플로에 `needs` 순서를 연결합니다.
  2. **자동 덮어쓰기 로봇 끄기**: Argo CD Application 파일 3개(`my-space-frontend.yaml`, `my-space-api.yaml`, `my-space-ai.yaml`)에서 `argocd-image-updater.*` 어노테이션을 **모두 제거**합니다. (기존에 Argo CD에 남아 있던 강제 오버라이드도 초기화합니다.)
  3. **고유 지문(`@sha256:...`) 고정**: 각 `deployment.yaml`에 `:latest` 대신 CI가 뽑아준 정확한 지문(`@sha256:...`)을 적고, `imagePullPolicy`를 `IfNotPresent`로 바꿉니다.
  4. **롤백이 쉬워집니다**: v2 운영 중 새 버전에 버그가 나면 Git에서 직전 지문으로 되돌려 커밋하기만 하면 Argo CD가 정확히 그 버전으로 복구하며, 아무도 이를 덮어쓰지 않습니다.

---

### 변경 3. 앱마다 꼭 필요한 열쇠만 쥐여주기 (시크릿 & 최소 권한)

![v2 시크릿 및 최소 권한 경계](images/my-space-v2-secrets-boundary.jpg)

- **v1에서는 왜 과한 권한이 있었나요?**
  - v1에서는 `ai` 서버에도 DB 최고 관리자(`postgres`), RustFS 최고 관리자(`admin`), 심지어 쓰지도 않을 `OpenSearch` 관리자 비밀번호까지 한꺼번에 들어 있었습니다.
  - 또한 프론트엔드 설정 이름이 `frontend-secret`이지만, 실제로는 컨테이너가 켜질 때 브라우저 파일(`env-config.js`)로 변환되어 **누구나 개발자 도구(F12)로 볼 수 있는 공개 설정**입니다.
- **v2 컷오버 시 Secret별 변경 요약** (값은 로컬 `.env.*` 및 클러스터 금고에서 관리)

| 대상 Secret | 성격 | v2 컷오버 시 변경할 내용 |
| :--- | :--- | :--- |
| **`frontend-secret`** | ⚠️ **브라우저 공개 설정** (비밀 금지!) | • `VITE_API_BASE_URL` 등을 동일 출처(`/api` 또는 `https://my-space.homelab.local`)로 수정<br>• API 키·토큰·비밀번호는 **절대 넣지 않음** |
| **`api-secret`** | 🔒 백엔드 핵심 금고 (쓰기 주체) | • **신규 추가**: `ai → api` 내부 인증 키(`X-Internal-Service-Secret` 대응), `SLACK_WEBHOOK_URL`, `HOLIDAY_API_KEY`<br>• **정리**: `CORS_ORIGINS`에서 `api.homelab.local` 제거, `AUTH_FORWARDED_SECRET` 필수 확인<br>• **유지**: PostgreSQL·RustFS 쓰기, OpenSearch, RabbitMQ 발행 자격 증명 |
| **`ai-secret`** | 🔒 AI 전용 금고 (최소 권한) | • **신규 추가**: `ai → api` 내부 인증 키(`X-Internal-Service-Secret` 대응)<br>• **제거**: `OPENSEARCH_*` 키 전체 삭제 (`ai`는 OpenSearch에 접근하지 않음)<br>• **권한 축소**: DB는 노트 메타데이터 읽기 + AI 대화/상태 전용 계정으로, RustFS는 원문 읽기 전용 키로 교체<br>• **유지**: `GEMINI_API_KEY`, `QDRANT_*`, `RABBITMQ_*`, `AUTH_FORWARDED_SECRET` |

> [!IMPORTANT]
> **v2 기동 시 안전장치 (구현 예정 요구사항)**
> v2 백엔드(`api`, `ai`)는 서버가 켜질 때 필수 시크릿(`AUTH_FORWARDED_SECRET` 등)이나 허용 Origin이 빠져 있으면 보호 경로를 열지 않고 즉시 중단(Fail-Closed)되도록 구현됩니다. 따라서 v2를 켜기 전에 위 Secret 키가 빠짐없이 준비되어 있어야 합니다.

---

## 3. 실전! v1 → v2 일괄 전환(Cutover) 체크리스트

v2 코드 구현이 끝나고 홈랩에 올릴 날이 오면, 아래 4단계를 위에서 아래로 차근차근 따라 하면 됩니다.

### Step 1. v1 앱 잠시 멈추기 (Scale to 0 + Argo CD 자동 복구 일시 해제)
- [ ] 홈랩 k3s 클러스터(`192.168.0.10:6443`) 정상 응답 확인
- [ ] **`make stop-apps`** 실행 (단순 `kubectl scale`만 치면 Argo CD의 `selfHeal`이 몇 초 만에 앱을 다시 살리므로, 반드시 Argo CD 자동 동기화를 잠시 끄고 내려야 합니다)
- [ ] `kubectl -n apps get pods`에서 `my-space-api`·`my-space-ai`·`my-space-frontend` 파드가 `Terminating` 포함 **0건**인지 확인

### Step 2. 원본 데이터 안전 백업 (돌아갈 안전망 확보)
- [ ] **PostgreSQL** (`postgres:18`의 `homelab_db`) 전체 덤프 백업 (상세 기준: [`INF-009`](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-009-backup-recovery.md), 후속 `BE-015`)
- [ ] **RustFS** 버킷 2종(`my-space-markdown`, `my-space-assets`) 백업 (`loki-data`는 제외)
- [ ] *(참고)* OpenSearch와 Qdrant는 원본에서 다시 만들 수 있는 파생 색인이므로 백업 필수 대상이 아닙니다. 단, **Loki 로그도 RustFS(`loki-data`)를 쓰므로 RustFS 작업 중에는 `kubectl logs`로 직접 로그를 확인**합니다.

### Step 3. v2 인프라 설정·시크릿·매니페스트 한 번에 교체
- [ ] **RustFS 이미지 고정**: [`k8s/rustfs/rustfs.yaml`](file:///Users/limkeunhyeok/workspace/homelab-infra/k8s/rustfs/rustfs.yaml)의 `rustfs/rustfs:latest`를 검증된 고정 버전/digest로 변경 (`ADR-0010`)
- [ ] **별도 API Ingress 삭제**: [`k8s/apps/api/ingress.yaml`](file:///Users/limkeunhyeok/workspace/homelab-infra/k8s/apps/api/ingress.yaml) 삭제 및 [`k8s/apps/api/kustomization.yaml`](file:///Users/limkeunhyeok/workspace/homelab-infra/k8s/apps/api/kustomization.yaml)에서 `ingress.yaml` 줄 제거
- [ ] **Argo CD 자동 덮어쓰기 해제**: [`k8s/argocd/applications/my-space-*.yaml`](file:///Users/limkeunhyeok/workspace/homelab-infra/k8s/argocd/applications/) 3개에서 `argocd-image-updater.*` 어노테이션 제거 + 클러스터 Argo CD Application의 기존 파라미터 오버라이드 초기화
- [ ] **시크릿 일괄 갱신**: 로컬 `.env.frontend`, `.env.api`, `.env.ai`를 위 표(변경 3) 기준으로 갱신한 뒤 Kubernetes Secret 반영 (Git 커밋 금지!)
- [ ] **DB 스키마 마이그레이션**: v2 Prisma 스키마 마이그레이션 적용
- [ ] **v2 이미지 digest 반영**: `frontend`, `api`, `ai`의 `deployment.yaml`에 CI를 통과한 고정 digest(`@sha256:...`)와 `imagePullPolicy: IfNotPresent` 적용
- [ ] **네트워크 점검**: k3s CNI의 `NetworkPolicy` 집행 여부 확인 및 필요 시 `apps` 네임스페이스 정책 적용

### Step 4. v2 기동 및 최종 점검
- [ ] `make start-apps` (또는 Argo CD 자동 동기화 복구)로 세 앱(`my-space-frontend`, `my-space-api`, `my-space-ai`)과 `qdrant` StatefulSet `Running / Ready` 확인
- [ ] **접근 제어 확인 4가지**:
  1. 로그인 전 접속 시 Authelia 로그인 페이지로 이동하는가? (미인증 차단)
  2. `https://my-space.homelab.local`에서 로그인 후 노트 조회·저장이 정상 동작하는가? (동일 출처 성공)
  3. 외부에서 `https://api.homelab.local` 또는 `/internal/v1/documents` 호출 시 차단되는가? (내부 경로 보호)
  4. 방문자(`GUEST`) 계정으로 개인 노트 조회·쓰기 요청 시 `403`으로 거부되는가?

---

## 4. 더 자세한 기준 문서 찾아가기

- **v2 인프라 공식 명세 (`my-space-docs`)**:
  - [INF-001 인프라 아키텍처](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-001-infra-architecture.md)
  - [INF-002 환경 분리와 구성 관리](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-002-environments-config.md)
  - [INF-003 네트워크와 접근 제어](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-003-network-access.md)
  - [INF-005 CI/CD 파이프라인](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-005-ci-cd.md)
  - [INF-007 시크릿 관리](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-007-secrets.md)
  - [INF-009 백업과 복구](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-009-backup-recovery.md)
  - [INF-010 모니터링·로그·추적·알림](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-010-observability.md)
  - [INF-011 인프라 운영 절차](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-011-ops-procedures.md)
- **현행 v1 홈랩 운영 런북 (`homelab-infra`)**:
  - [my-space 애플리케이션 스펙](file:///Users/limkeunhyeok/workspace/homelab-infra/.agents/references/services/my-space.md)
  - [Argo CD 운영 런북](file:///Users/limkeunhyeok/workspace/homelab-infra/.agents/references/services/argocd.md)
  - [RustFS 운영 명세](file:///Users/limkeunhyeok/workspace/homelab-infra/.agents/references/services/rustfs.md)
