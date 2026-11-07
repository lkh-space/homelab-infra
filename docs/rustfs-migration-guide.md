# 🪣 오브젝트 스토리지 전환 가이드: MinIO ➔ RustFS (`docs/rustfs-migration-guide.md`)

이 문서는 `homelab-infra` 클러스터(`infra` 네임스페이스)의 S3 호환 오브젝트 스토리지를 기존 **MinIO**에서 **RustFS (Apache 2.0)**로 전환하는 **아키텍처 의사결정 배경(Why)**, **리소스 상세 명세(What)**, 그리고 **단계별 무손실 전환 및 롤백 절차(How)**를 통합 정리한 인프라 가이드입니다.

- **AI 에이전트 전용 서비스 참조 문서**: [`.agents/references/services/rustfs.md`](file:///Users/limkeunhyeok/workspace/homelab-infra/.agents/references/services/rustfs.md)
- **범위**: 본 문서는 `homelab-infra` 클러스터 리소스, 데이터 마이그레이션, 연계 인프라(`loki`, `ingress`, 운영 스크립트)만 다루며, 백엔드(`my-space-backend`) 코드 전환은 별도로 진행합니다.

---

## 1. 전환 배경 및 의사결정 (Architecture Decision)

### 1.1 왜 MinIO를 교체하는가? (Context & Problem)
현재 홈랩 클러스터는 마크다운 문서/에셋(`my-space-markdown`, `my-space-assets`) 및 Grafana Loki 로그 청크(`loki-data`) 저장소로 **MinIO**(`minio/minio:latest`, `minio-pvc` 100Gi)를 사용하고 있습니다. 그러나 최근 MinIO의 정책 변경으로 다음 문제가 발생했습니다:
1. **무료 커뮤니티 배포판의 보안(CVE) 패치 및 정기 릴리스 중단**: 상용 엔터프라이즈(AIStor) 중심 정책으로 전환되면서 무료 오픈소스 버전에 대한 보안 패치 지원이 중단되었고, 내장 웹 콘솔(Web UI) 관리 기능이 대폭 축소·제거되었습니다.
2. **AGPLv3 라이선스 및 상용화 리스크**: 장기적인 홈랩 무중단 운영과 보안 유지보수를 위해 **영구 무료 오픈소스(Permissive License)** 대안으로의 전환이 필수적입니다.

### 1.2 후보군 비교 및 RustFS 선정 사유 (Alternatives & Decision)

| 비교 항목 | **RustFS (선정)** | Garage | SeaweedFS | VersityGW | MinIO (기존) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **라이선스** | **Apache 2.0** (완전 무료) | AGPLv3 | Apache 2.0 | Apache 2.0 | AGPLv3 (패치 중단) |
| **구현 언어 / 자원** | **Rust** (초경량, No GC) | Rust (경량) | Go (중량) | Go (경량) | Go |
| **S3 API & Presigned URL** | **완벽 지원 (SigV4)** | 지원 | 지원 | 지원 (일부 제한) | 지원 |
| **내장 웹 콘솔 (GUI)** | **기본 내장 (`:9001`)** | 미제공 (별도 구축) | 기본 Filer UI만 제공 | 미제공 | 기능 축소/제거됨 |
| **단일 노드(k3s) 적합성** | **매우 높음 (1:1 대체)** | 초기 레이아웃 설정 복잡 | Master/Volume/Filer 분리로 복잡 | POSIX 게이트웨이 전용 | 높음 |

**최종 결정**:
- **Apache 2.0 라이선스**로 상용화·보안 패치 중단 우려가 없고,
- **AWS Signature V4 기반 Presigned URL(`GET`/`PUT`/`POST`/Multipart)** 및 표준 S3 SDK(`@aws-sdk/client-s3`)와 100% 호환되며,
- 기존 MinIO와 동일한 **포트 체계(`9000` S3 API / `9001` 내장 웹 콘솔)**를 제공하여 인프라 변경 충격을 최소화할 수 있는 **`RustFS` (`rustfs/rustfs:latest`)**를 채택합니다.

---

## 2. 전환 전·후 인프라 아키텍처 및 리소스 명세 (Specification)

### 2.1 전환 전·후 비교표

| 구분 | 기존 (MinIO) | 전환 목표 (RustFS) | 비고 |
| :--- | :--- | :--- | :--- |
| **컨테이너 이미지** | `minio/minio:latest` | `rustfs/rustfs:latest` | Apache 2.0 공식 이미지 |
| **워크로드 / 네임스페이스** | `Deployment/minio` (`infra`) | `Deployment/rustfs` (`infra`) | `replicas: 1`, `strategy: Recreate` |
| **영속성 볼륨 (PVC)** | `minio-pvc` (`100Gi`, `local-path`) | `rustfs-pvc` (`100Gi`, `local-path`) | `minio-pvc`는 삭제하지 않고 백업 보존 |
| **마운트 경로** | `/data` | `/data` | `RUSTFS_VOLUMES=/data` |
| **Kubernetes Secret** | `minio-secret` | `rustfs-secret` | `k8s/rustfs/.env.rustfs` (Git 제외) |
| **클러스터 내부 FQDN** | `http://minio-service.infra.svc.cluster.local:9000` | `http://rustfs-service.infra.svc.cluster.local:9000` | S3 API 내부 통신 주소 |
| **외부 NodePort** | S3: `30900` (`:9000`)<br>Console: `30901` (`:9001`) | S3: `30900` (`:9000`)<br>Console: `30901` (`:9001`) | 호스트 포트포워딩(`portproxy.bat`) 무변경 |
| **Ingress 도메인** | `https://minio.homelab.local` (Console)<br>`https://s3.homelab.local` (S3 API) | `https://rustfs.homelab.local` (Console)<br>`https://s3.homelab.local` (S3 API) | Traefik + `homelab-ca-issuer` TLS |
| **헬스체크 경로** | `GET :9000/minio/health/ready` | `GET :9000/health` | Liveness / Readiness 프로브 |

---

### 2.2 환경 변수 및 Secret 규격 (`k8s/rustfs/.env.rustfs`)

- **Secret 이름**: `rustfs-secret` (`namespace: infra`)

| 환경변수 키 | 설명 | 설정값 예시 |
| :--- | :--- | :--- |
| `RUSTFS_ACCESS_KEY` | 루트 관리자 Access Key ID | `admin` |
| `RUSTFS_SECRET_KEY` | 루트 관리자 Secret Access Key | `<기존-또는-신규-보안-비밀번호>` |
| `RUSTFS_CONSOLE_ENABLE` | 내장 웹 콘솔(`:9001`) 활성화 여부 | `true` |
| `RUSTFS_VOLUMES` | 데이터 저장 루트 볼륨 경로 | `/data` |

---

### 2.3 Kubernetes 매니페스트 규격 (`k8s/rustfs/rustfs.yaml`)

> [!NOTE]
> `rustfs/rustfs` 컨테이너가 비루트(Non-root) 유저로 동작할 때 `local-path` 볼륨(`/data`)에 대한 쓰기 권한 오류(`Permission denied`)가 발생하지 않도록 `securityContext.fsGroup` 및 볼륨 권한 보정을 적용합니다.

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: rustfs-pvc
  namespace: infra
spec:
  accessModes:
    - ReadWriteOnce
  storageClassName: local-path
  resources:
    requests:
      storage: 100Gi
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: rustfs
  namespace: infra
spec:
  replicas: 1
  selector:
    matchLabels:
      app: rustfs
  strategy:
    type: Recreate
  template:
    metadata:
      labels:
        app: rustfs
    spec:
      securityContext:
        fsGroup: 10001
      initContainers:
        - name: fix-volume-permissions
          image: busybox:1.36
          command: ["sh", "-c", "chmod -R 777 /data || true"]
          volumeMounts:
            - name: rustfs-storage
              mountPath: /data
      containers:
        - name: rustfs
          image: rustfs/rustfs:latest
          imagePullPolicy: IfNotPresent
          envFrom:
            - secretRef:
                name: rustfs-secret
          ports:
            - containerPort: 9000
              name: s3-api
            - containerPort: 9001
              name: console
          readinessProbe:
            httpGet:
              path: /health
              port: 9000
            initialDelaySeconds: 5
            periodSeconds: 10
          livenessProbe:
            httpGet:
              path: /health
              port: 9000
            initialDelaySeconds: 15
            periodSeconds: 20
          volumeMounts:
            - name: rustfs-storage
              mountPath: /data
      volumes:
        - name: rustfs-storage
          persistentVolumeClaim:
            claimName: rustfs-pvc
---
apiVersion: v1
kind: Service
metadata:
  name: rustfs-service
  namespace: infra
spec:
  type: NodePort
  selector:
    app: rustfs
  ports:
    - name: s3-api
      port: 9000
      targetPort: 9000
      nodePort: 30900
    - name: console
      port: 9001
      targetPort: 9001
      nodePort: 30901
```

---

### 2.4 클러스터 내 연계 컴포넌트 변경 명세

#### 1) Grafana Loki 로그 스토리지 연동 ([`k8s/loki/loki.yaml`](file:///Users/limkeunhyeok/workspace/homelab-infra/k8s/loki/loki.yaml), [`k8s/loki/loki-config.yaml`](file:///Users/limkeunhyeok/workspace/homelab-infra/k8s/loki/loki-config.yaml))
- `k8s/loki/loki.yaml`: `envFrom.secretRef.name`을 `minio-secret` ➔ `rustfs-secret`으로 변경.
- `k8s/loki/loki-config.yaml`:
  ```yaml
  common:
    storage:
      s3:
        endpoint: rustfs-service.infra.svc.cluster.local:9000
        insecure: true
        bucketnames: loki-data
        access_key_id: "${RUSTFS_ACCESS_KEY}"
        secret_access_key: "${RUSTFS_SECRET_KEY}"
        s3forcepathstyle: true
  ```

#### 2) Traefik Ingress & TLS 라우팅 ([`k8s/ingress/infra-ingress.yaml`](file:///Users/limkeunhyeok/workspace/homelab-infra/k8s/ingress/infra-ingress.yaml))
- `spec.tls[0].hosts`: `minio.homelab.local` ➔ `rustfs.homelab.local` (`s3.homelab.local` 유지)
- `spec.rules`:
  - `rustfs.homelab.local` ➔ `rustfs-service:9001` (웹 콘솔)
  - `s3.homelab.local` ➔ `rustfs-service:9000` (S3 API & Presigned URL)

#### 3) 운영 자동화 (`Makefile`, `scripts/`)
- [`Makefile`](file:///Users/limkeunhyeok/workspace/homelab-infra/Makefile): `start-rustfs`, `stop-rustfs`, `check-rustfs` 타겟 구성 및 `start`, `stop`, `secrets`, `deploy`에 반영.
- [`scripts/resource-saver.sh`](file:///Users/limkeunhyeok/workspace/homelab-infra/scripts/resource-saver.sh): `sleep` / `wake` / `status` 대상 Deployment를 `rustfs`로 변경.
- [`scripts/rotate-password.sh`](file:///Users/limkeunhyeok/workspace/homelab-infra/scripts/rotate-password.sh): `rustfs` 비밀번호 변경 및 `loki` 자동 재기동 연동.
- [`scripts/setup-hosts.sh`](file:///Users/limkeunhyeok/workspace/homelab-infra/scripts/setup-hosts.sh): `/etc/hosts` 도메인 목록에 `rustfs.homelab.local` 등록.

---

## 3. 단계별 전환 실행 계획 (Step-by-Step Migration Plan)

```mermaid
flowchart LR
    P1["1단계<br>MinIO 버킷 백업 &<br>MinIO 서비스 중지"] --> P2["2단계<br>RustFS Secret &<br>매니페스트 배포"]
    P2 --> P3["3단계<br>버킷 3종 생성 &<br>데이터 복원·검증"]
    P3 --> P4["4단계<br>Loki · Ingress<br>연동 전환"]
    P4 --> P5["5단계<br>Makefile · 스크립트 ·<br>문서 업데이트"]
```

### [1단계] 기존 MinIO 데이터 백업 및 서비스 중지
MinIO와 RustFS는 디스크 내부 저장 포맷이 서로 다르고 동일한 NodePort(`30900`, `30901`)를 사용하므로, 먼저 기존 버킷 데이터를 안전하게 백업한 뒤 MinIO를 정지합니다.
1. `mc`(또는 `aws s3 sync`)를 이용해 `my-space-markdown`, `my-space-assets`, `loki-data` 3개 버킷을 로컬 백업 디렉토리로 미러링합니다.
2. `kubectl scale deployment minio --replicas=0 -n infra`로 MinIO 파드를 정지합니다.
3. NodePort(`30900`/`30901`) 충돌 해소를 위해 `kubectl delete service minio-service -n infra`를 실행합니다. (**주의: `minio-pvc`는 절대 삭제하지 않고 그대로 보존합니다.**)

### [2단계] RustFS Secret 생성 및 워크로드 배포
1. `k8s/rustfs/.env.rustfs.example` 및 `k8s/rustfs/.env.rustfs` 파일을 생성합니다.
2. `rustfs-secret`을 클러스터(`infra`)에 등록합니다.
3. `k8s/rustfs/rustfs.yaml`을 `--dry-run=client`로 검증한 뒤 배포하고, 파드 `Running` 및 헬스체크(`http://localhost:9000/health`) 응답을 확인합니다.

### [3단계] 버킷 초기화, 데이터 복원 및 Presigned URL 검증
1. RustFS에 `my-space-markdown`, `my-space-assets`, `loki-data` 버킷 3개를 생성합니다.
2. 1단계에서 백업한 데이터를 RustFS 버킷으로 복원(`mc mirror` / `aws s3 sync`)하고 파일 개수와 용량을 대조합니다.
3. S3 객체 업로드/다운로드 및 **SigV4 Presigned URL 생성·호출 테스트**를 수행합니다.

### [4단계] Loki 및 Ingress 전환
1. `k8s/loki/loki-config.yaml` 및 `k8s/loki/loki.yaml`을 `rustfs` 기준으로 수정·적용하고 `loki` 파드를 재기동하여 `/ready` 상태를 확인합니다.
2. `k8s/ingress/infra-ingress.yaml`을 적용하여 `https://rustfs.homelab.local` 및 `https://s3.homelab.local` 라우팅과 TLS 인증서를 갱신합니다.
3. `k8s/apps/api/.env.api` 및 `k8s/apps/ai/.env.ai` 내 클러스터 내부 엔드포인트 주소를 `http://rustfs-service.infra.svc.cluster.local:9000`으로 갱신해 둡니다.

### [5단계] 운영 자동화 스크립트 및 가이드 문서 갱신
1. `Makefile`, `scripts/resource-saver.sh`, `scripts/rotate-password.sh`, `scripts/setup-hosts.sh`, `k8s/grafana/infra-anomaly-dashboard.yaml`을 `rustfs` 기준으로 업데이트합니다.
2. `.agents/AGENTS.md`, `.agents/references/services/README.md`, `README.md`의 서비스 요약표를 업데이트합니다.

---

## 4. 비상 롤백 계획 (Rollback Procedure)

전환 과정에서 예기치 않은 문제가 발생할 경우, **`minio-pvc`가 보존되어 있으므로 1분 이내에 즉시 기존 MinIO로 원복**할 수 있습니다:

```bash
# 1. RustFS 중지 및 Service 제거
kubectl scale deployment rustfs --replicas=0 -n infra
kubectl delete service rustfs-service -n infra

# 2. 기존 MinIO 매니페스트 재적용 (Service 복원 및 파드 기동)
kubectl apply -f k8s/minio/minio.yaml
kubectl scale deployment minio --replicas=1 -n infra
```

