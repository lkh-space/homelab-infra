# RustFS Object Storage 운영 명세서 (`rustfs.md`)

- **매니페스트 경로**: `k8s/rustfs/rustfs.yaml`
- **환경 변수 경로**: `k8s/rustfs/.env.rustfs` (Git 제외)
- **네임스페이스**: `infra`
- **관련 전환 가이드 문서**: [`docs/rustfs-migration-guide.md`](file:///Users/limkeunhyeok/workspace/homelab-infra/docs/rustfs-migration-guide.md)

---

## 1. 아키텍처 및 리소스 구성

- **워크로드 유형**: Deployment (`rustfs`)
- **기본 복제본 수**: 1
- **배포 전략**: `Recreate`
- **컨테이너 이미지**: `rustfs/rustfs:latest` (`imagePullPolicy: IfNotPresent`) — *(v1 현행; `my-space` v2 컷오버 전 검증된 고정 버전 또는 digest로 고정 예정, [`ADR-0010`](file:///Users/limkeunhyeok/workspace/my-space-docs/architecture/adr/adr-0010-rustfs-v2-adoption.md)·[`INF-001`](file:///Users/limkeunhyeok/workspace/my-space-docs/infrastructure/inf-001-infra-architecture.md))*
- **라이선스**: Apache License 2.0
- **스토리지 (PVC)**:
  - PVC 이름: `rustfs-pvc`
  - 요청 용량: `100Gi`
  - StorageClass: `local-path`
  - 마운트 경로: `/data`
- **서비스 (NodePort)**:
  - 서비스 이름: `rustfs-service`
  - **S3 API**: 내부 포트 `9000`, NodePort `30900`
  - **웹 콘솔 (Console)**: 내부 포트 `9001`, NodePort `30901`
- **접속 엔드포인트**:
  - 클러스터 내부 S3 API: `http://rustfs-service.infra.svc.cluster.local:9000`
  - 외부(맥북) S3 API (NodePort): `http://192.168.0.10:30900`
  - 외부(맥북) 웹 콘솔 (NodePort): `http://192.168.0.10:30901`
  - Ingress S3 API (HTTPS): `https://s3.homelab.local`
  - Ingress 웹 콘솔 (HTTPS): `https://rustfs.homelab.local`

---

## 2. 환경 변수 및 시크릿 스키마

- **Kubernetes Secret 이름**: `rustfs-secret`
- **필수 환경변수 키 (`.env.rustfs`)**:
  | 환경변수 키 | 설명 | 현재 설정 예시/기본값 |
  | :--- | :--- | :--- |
  | `RUSTFS_ACCESS_KEY` | 루트 관리자 ID (Access Key) | `admin` |
  | `RUSTFS_SECRET_KEY` | 루트 관리자 비밀번호 (Secret Key) | `<your-secure-password>` |
  | `RUSTFS_CONSOLE_ENABLE` | 내장 웹 콘솔(`:9001`) 활성화 플래그 | `true` |
  | `RUSTFS_VOLUMES` | 스토리지 데이터 루트 디렉토리 | `/data` |

---

## 3. 검증 및 헬스체크

```bash
# 1. 외부(맥북)에서 RustFS S3 API 헬스체크 응답 확인
curl -I http://192.168.0.10:30900/health

# 2. 클러스터 내부 파드 헬스체크
kubectl exec -n infra deploy/rustfs -- curl -s -f http://localhost:9000/health
```

---

## 4. 운영 및 관리 런북 (Operations & Runbook)

### 4.1 AWS CLI / MinIO Client (`mc`) 연동
RustFS는 표준 S3 API(Signature V4)를 지원하므로 `aws-cli`, `rclone`, `mc` 모두 사용 가능합니다.

```bash
# mc 클라이언트 별칭 등록
mc alias set rustfs http://192.168.0.10:30900 admin <your-secure-password>

# 또는 AWS CLI로 버킷 목록 조회
AWS_ACCESS_KEY_ID=admin AWS_SECRET_ACCESS_KEY=<your-secure-password> \
  aws --endpoint-url http://192.168.0.10:30900 s3 ls
```

### 4.2 필수 버킷 구성
- `my-space-markdown`: 마크다운 원본 및 리비전 스냅샷 저장용
- `my-space-assets`: 첨부 이미지 및 정적 에셋 저장용
- `loki-data`: Grafana Loki 로그 청크 및 인덱스 저장용

```bash
mc mb rustfs/my-space-markdown
mc mb rustfs/my-space-assets
mc mb rustfs/loki-data
```

### 4.3 Presigned URL 발급 테스트
```bash
# 1시간(3600초) 유효한 다운로드용 Presigned URL 생성 확인
AWS_ACCESS_KEY_ID=admin AWS_SECRET_ACCESS_KEY=<your-secure-password> \
  aws --endpoint-url https://s3.homelab.local s3 presign s3://my-space-assets/test.png --expires-in 3600
```

