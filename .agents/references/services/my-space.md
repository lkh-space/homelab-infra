# my-space 애플리케이션 리소스 스펙 및 개발자 런북 (`my-space.md`)

이 문서는 Homelab Kubernetes(k3s) 클러스터에 배포된 **`my-space` 애플리케이션 스택(API, AI Workspace, Frontend)**의 컴퓨팅 리소스 할당량(CPU/Memory), 네트워크 포트, 내부 FQDN, 헬스체크, 환경변수 및 운영 런북을 정의합니다.

---

## 1. 워크로드 및 리소스 할당 스펙 (Resource Quotas)

모노리포(`apps/api`, `apps/ai`) 아키텍처에 맞춰 각 컨테이너를 독립 워크로드로 격리 배포합니다.

| 워크로드 | 컨테이너 | CPU Request | CPU Limit | Memory Request | Memory Limit | 비고 |
| :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| **`my-space-api`**<br>(NestJS Main API) | `api` | **50m**<br>(0.05 core) | **500m**<br>(0.5 core) | **128Mi** | **512Mi** | PDF 조작, 비즈니스 로직, S3/DB 연동 |
| **`my-space-ai`**<br>(NestJS AI Engine) | `ai` | **50m**<br>(0.05 core) | **500m**<br>(0.5 core) | **128Mi** | **512Mi** | RAG 청킹, Qdrant 벡터 검색, Gemini 연동 |
| **`my-space-frontend`**<br>(Nginx SPA) | `frontend` | **20m**<br>(0.02 core) | **200m**<br>(0.2 core) | **32Mi** | **128Mi** | 정적 파일 서빙 및 런타임 env 주입 |

> [!NOTE]
> - **Request (최소 보장 자원)**: 파드가 노드에 스케줄링되기 위해 반드시 확보되어야 하는 자원입니다.
> - **Limit (최대 제한 자원)**: 메모리가 Limit을 초과하면 OOMKilled가 발생하며, CPU는 Limit 초과 시 스로틀링(Throttling)됩니다.

---

## 2. 네트워크 및 엔드포인트 명세

| 구분 | my-space-api (메인 API) | my-space-ai (AI 마이크로서비스) | my-space-frontend (웹) |
| :--- | :--- | :--- | :--- |
| **네임스페이스** | `apps` | `apps` | `apps` |
| **외부 접근 URL** | `https://api.homelab.local`<br>(또는 `https://my-space.homelab.local/api`) | `https://my-space.homelab.local/api/v1/ai`<br>(Frontend Ingress 서브패스 라우팅) | `https://my-space.homelab.local` |
| **내부 Service FQDN** | `my-space-api.apps.svc.cluster.local:3000` | `my-space-ai.apps.svc.cluster.local:3000` | `my-space-frontend.apps.svc.cluster.local:80` |
| **통신 방식** | 외부 클라이언트 ➡️ API | **브라우저 직접 SSE 스트리밍 & 내부 RabbitMQ** | 브라우저 ➡️ Frontend |
| **컨테이너 포트** | `3000` (Node.js) | `3001` (Node.js, Service 3000 ➡️ TargetPort 3001) | `80` (Nginx) |
| **TLS 인증서 Secret** | `backend-tls` (cert-manager 자동 갱신) | `frontend-tls` (Frontend Ingress 경유) | `frontend-tls` (cert-manager 자동 갱신) |
| **주요 엔드포인트** | - Swagger UI: `/docs`<br>- Health: `/health`<br>- Version: `/version` | - Health: `/health`<br>- PTT 음성/SSE: `/api/v1/ai/voice/stream`<br>- 추론 중단: `/api/v1/ai/chat/interrupt`<br>- 시맨틱 검색: `/api/v1/ai/search` | - Web App: `/` |
| **인증 게이트웨이** | `apps-authelia-forwardauth`, `apps-forward-auth-secret` 미들웨어 체인 적용 | `apps-authelia-forwardauth`, `apps-forward-auth-secret` 미들웨어 체인 적용 | `apps-authelia-forwardauth`, `apps-forward-auth-secret` 미들웨어 체인 적용 |

---

## 3. 환경변수 및 시크릿 스키마

### 1) `my-space-api` (`api-secret`)
환경변수는 Kubernetes Secret `api-secret`([`k8s/apps/api/.env.api`](file:///Users/limkeunhyeok/workspace/homelab-infra/k8s/apps/api/.env.api))을 통해 주입됩니다.

| 키 이름 | 기본값 / 설정 예시 | 설명 |
| :--- | :--- | :--- |
| `NODE_ENV` | `production` | Node.js 런타임 모드 |
| `PORT` | `3000` | 애플리케이션 수신 포트 |
| `IS_LOCAL` | `false` | 로컬 실행 여부 플래그 |
| `SWAGGER_ENABLED` | `true` | Swagger UI (`/docs`) 활성화 여부 (`true` / `false`) |
| `LOG_LEVEL` | `info` | 애플리케이션 로그 레벨 |
| `DATABASE_URL` | `postgresql://postgres:...@postgres-service.infra.svc.cluster.local:5432/homelab_db` | PostgreSQL 연결 URI (Prisma) |
| `MINIO_ENDPOINT` | `http://rustfs-service.infra.svc.cluster.local:9000` | RustFS(S3) 클러스터 내부 엔드포인트 (SDK 호환용 키 유지) |
| `MINIO_PORT` | `9000` | RustFS S3 API 포트 |
| `MINIO_USE_SSL` | `false` | 내부 HTTP 통신 사용 여부 |
| `MINIO_ACCESS_KEY` | `admin` | RustFS Access Key |
| `MINIO_SECRET_KEY` | *(Secret 관리)* | RustFS Secret Key |
| `MINIO_BUCKET_DOCS` | `my-space-markdown` | 마크다운 문서 저장용 버킷 |
| `MINIO_BUCKET_ASSETS`| `my-space-assets` | 이미지/에셋 저장용 버킷 |
| `MINIO_REGION` | `us-east-1` | S3 SDK 호환 더미 리전 |
| `MINIO_FORCE_PATH_STYLE` | `true` | S3 경로 스타일 필수 옵션 |
| `OPENSEARCH_NODE` | `https://opensearch-service.infra.svc.cluster.local:9200` | OpenSearch 클러스터 내부 HTTPS 주소 |
| `OPENSEARCH_USERNAME` | `admin` | OpenSearch 관리자 계정 |
| `OPENSEARCH_PASSWORD` | *(Secret 관리)* | OpenSearch 비밀번호 |
| `OPENSEARCH_REJECT_UNAUTHORIZED` | `false` | 사설 TLS 인증서 무시 옵션 |
| `RABBITMQ_URL` | `amqp://admin:...@rabbitmq-service.infra.svc.cluster.local:5672` | RabbitMQ AMQP 연결 브로커 URL |
| `RABBITMQ_INDEXING_QUEUE` | `markdown-indexing-queue` | 마크다운 색인 작업 비동기 큐 이름 |
| `CORS_ORIGINS` | `https://my-space.homelab.local,https://api.homelab.local` | 브라우저 교차 출처(CORS) 허용 도메인 목록 (쉼표 구분) |
| `AUTH_FORWARDED_SECRET` | *(Secret 관리)* | 리버스 프록시(`x-forwarded-auth-secret`) 검증용 64자리 공유 시크릿 |
| **`AI_SERVICE_URL`** | **`http://my-space-ai.apps.svc.cluster.local:3000`** | **내부 AI 워크스페이스 마이크로서비스 호출 엔드포인트** |

### 2) `my-space-ai` (`ai-secret`)
환경변수는 Kubernetes Secret `ai-secret`([`k8s/apps/ai/.env.ai`](file:///Users/limkeunhyeok/workspace/homelab-infra/k8s/apps/ai/.env.ai))을 통해 주입됩니다.

| 키 이름 | 기본값 / 설정 예시 | 설명 |
| :--- | :--- | :--- |
| `NODE_ENV` | `production` | Node.js 런타임 모드 |
| `PORT` | `3001` *(Deployment `containerPort: 3001`)* | 애플리케이션 수신 포트 (Service `3000` ➔ TargetPort `3001`) |
| `IS_LOCAL` | `false` | 로컬 실행 여부 플래그 |
| `SWAGGER_ENABLED` | `true` | Swagger UI (`/docs`) 활성화 여부 (`true` / `false`) |
| `LOG_LEVEL` | `info` | 애플리케이션 로그 레벨 |
| **`GEMINI_API_KEY`** | *(Secret 관리)* | Google Gemini API 인증 키 (필수) |
| `GEMINI_MODEL` | `gemini-3.8-flash` | 기본 LLM 생성 모델 |
| `GEMINI_EMBEDDING_MODEL` | `text-embedding-004` | 텍스트 임베딩 모델 |
| **`QDRANT_URL`** | **`http://qdrant-service.infra.svc.cluster.local:6333`** | Qdrant Vector DB 클러스터 내부 엔드포인트 |
| **`QDRANT_API_KEY`** | *(Secret 관리)* | Qdrant REST/gRPC 인증 API Key |
| `QDRANT_COLLECTION` | `personal-documents` | Qdrant 벡터 컬렉션 이름 |
| `DATABASE_URL` | `postgresql://postgres:...@postgres-service.infra.svc.cluster.local:5432/homelab_db` | PostgreSQL 연결 URI (v1 현행; v2 컷오버 시 최소 권한 계정으로 교체 예정) |
| `MINIO_*` | `http://rustfs-service.infra.svc.cluster.local:9000` 등 | RustFS(S3) 본문 조회 설정 (v2 컷오버 시 읽기 전용 키로 교체 예정) |
| `RABBITMQ_URL`, `RABBITMQ_INDEXING_QUEUE` | `amqp://...`, `markdown-indexing-queue` | 비동기 인덱싱 이벤트 소비 브로커 및 큐 이름 |
| `CORS_ORIGINS` | `https://my-space.homelab.local,https://api.homelab.local` | 브라우저 교차 출처(CORS) 허용 도메인 목록 (v2에서 단일 출처로 정리 예정) |
| `AUTH_FORWARDED_SECRET` | *(Secret 관리)* | 리버스 프록시(`x-forwarded-auth-secret`) 검증용 64자리 공유 시크릿 |

> [!NOTE]
> v1 템플릿(`.env.ai.example`)에 남아 있는 `OPENSEARCH_*` 키는 `ai` 책임 경계(`ARC-007`, `INF-007`)에 따라 **v2 컷오버 시 `ai-secret`에서 제거**합니다.

### 3) `my-space-frontend` (`frontend-secret`)
환경변수는 Kubernetes Secret `frontend-secret`([`k8s/apps/frontend/.env.frontend`](file:///Users/limkeunhyeok/workspace/homelab-infra/k8s/apps/frontend/.env.frontend))을 통해 주입됩니다.

> [!WARNING]
> **`frontend-secret`은 브라우저 공개 설정입니다 (비밀 저장 금지)**
> 프론트엔드 Nginx 컨테이너 기동 시(`40-generate-env.sh`) `VITE_*` 환경변수가 `/usr/share/nginx/html/env-config.js`로 출력되어 사용자 브라우저에 평문 공개됩니다. API 키·토큰·비밀번호 등 민감 정보는 절대 포함하지 마십시오.

| 키 이름 | 기본값 / 현재값 (v1) | 설명 |
| :--- | :--- | :--- |
| `VITE_API_BASE_URL` | `https://api.homelab.local` | 메인 REST API 베이스 URL (**v2 컷오버 시 동일 출처 `/api` 또는 `https://my-space.homelab.local`로 전환**) |
| `VITE_BACKEND_URL` | `https://api.homelab.local` | 백엔드 통신 호스트 URL (**v2 컷오버 시 동일 출처로 전환**) |
| `VITE_APP_ENV` | `production` | 애플리케이션 실행 환경 |

---

## 4. 프로브 및 장애 감지 (Health Probes)

| 서비스 | 프로브 종류 | 경로 / 방식 | 초기 지연 | 검사 주기 | 타임아웃 / 임계치 |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **`my-space-api`** | Readiness Probe | HTTP `/health` (Port 3000) | 5초 | 10초 | 3초 / 실패 3회 |
| **`my-space-api`** | Liveness Probe | HTTP `/health` (Port 3000) | 15초 | 20초 | 3초 / 실패 3회 |
| **`my-space-ai`** | Readiness Probe | TCP Socket (Port 3001) | 5초 | 10초 | 3초 / 실패 3회 |
| **`my-space-ai`** | Liveness Probe | TCP Socket (Port 3001) | 15초 | 20초 | 3초 / 실패 3회 |
| **`my-space-frontend`** | Readiness Probe | HTTP `/` (Port 80) | 3초 | 10초 | 3초 / 실패 3회 |
| **`my-space-frontend`** | Liveness Probe | HTTP `/` (Port 80) | 10초 | 15초 | 3초 / 실패 3회 |

---

## 5. v2 전환(Cutover) 예정 변경 사항

개인 홈랩 특성상 v1을 잠시 중단(`scale to 0`)하고 PostgreSQL·RustFS를 백업한 뒤 아래 항목을 한 번에 전환합니다. 그림과 단계별 체크리스트는 **[`my-space` v2 인프라 전환 가이드](file:///Users/limkeunhyeok/workspace/homelab-infra/docs/my-space-v2-infra-guide.md)**를 참조하십시오.

- **단일 출처(Ingress) 통합**: `k8s/apps/api/ingress.yaml`(`api.homelab.local`)을 삭제해 `my-space.homelab.local` 단일 호스트로 통합하고 내부 전용 `POST /internal/v1/documents` 외부 노출 차단 ([INF-003](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-003-network-access.md)).
- **시크릿·권한 정비**: `api-secret`·`ai-secret`에 내부 서비스 인증(`X-Internal-Service-Secret` 대응) 키 추가, `api-secret`에 `SLACK_WEBHOOK_URL`·`HOLIDAY_API_KEY` 추가, `ai-secret`에서 `OPENSEARCH_*` 제거 및 DB·RustFS 최소 권한 계정 교체 ([INF-007](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-007-secrets.md)).
- **Digest 고정 GitOps 전환**: Argo CD Application 3건의 `argocd-image-updater.*` 어노테이션 제거·오버라이드 초기화 및 Deployment `:latest`/`Always` ➔ 고정 digest/`IfNotPresent` 전환 ([INF-005](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-005-ci-cd.md)).

---

## 6. 개발자 운영 런북 및 모니터링

### 1) 실시간 로그 확인
```bash
# 메인 API 서버 로그
kubectl logs -n apps deploy/my-space-api -f

# AI 워크스페이스 서버 로그
kubectl logs -n apps deploy/my-space-ai -f

# 프론트엔드 로그
kubectl logs -n apps deploy/my-space-frontend -f
```

### 2) 파드 재기동 (새 이미지 반영)
```bash
kubectl rollout restart deploy/my-space-api -n apps
kubectl rollout restart deploy/my-space-ai -n apps
kubectl rollout restart deploy/my-space-frontend -n apps
```
