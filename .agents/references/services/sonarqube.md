# SonarQube Community Build 운영 명세서 (`sonarqube.md`)

- **매니페스트 경로**: `k8s/sonarqube/sonarqube.yaml`
- **환경 변수 경로**: `k8s/sonarqube/.env.sonarqube` (Git 제외)
- **네임스페이스**: `infra`

---

## 1. 아키텍처 및 리소스 구성

- **워크로드 유형**: Deployment (`sonarqube`)
- **기본 복제본 수**: 1 (미사용 시 `make stop-sonarqube` 또는 `make stop-heavy`로 Scale to 0 절전 가능)
- **배포 전략**: `Recreate`
- **컨테이너 이미지**: `sonarqube:community` (`imagePullPolicy: IfNotPresent`)
- **데이터베이스 연동**:
  - 클러스터 내부 PostgreSQL (`postgres-service.infra.svc.cluster.local:5432`)의 `sonarqube` 전용 데이터베이스 사용
- **스토리지 (PVC)**:
  - PVC 이름: `sonarqube-pvc`
  - 요청 용량: `10Gi`
  - StorageClass: `local-path`
  - 마운트 경로 (`subPath` 분리):
    - `/opt/sonarqube/data` (`subPath: data` - 내장 Elasticsearch 인덱스)
    - `/opt/sonarqube/extensions` (`subPath: extensions` - 플러그인)
    - `/opt/sonarqube/logs` (`subPath: logs` - 서버/ES/CE 로그)
- **서비스 (ClusterIP)**:
  - 서비스 이름: `sonarqube-service`
  - 내부 포트: `9000`
- **접속 엔드포인트**:
  - 클러스터 내부 API/UI: `http://sonarqube-service.infra.svc.cluster.local:9000`
  - 외부(맥북) Ingress (HTTPS): `https://sonarqube.homelab.local`
  - 초기 기본 계정: `admin` / `admin` (최초 웹 로그인 시 비밀번호 변경 필수)

---

## 2. 환경 변수 및 시크릿 스키마

- **Kubernetes Secret 이름**: `sonarqube-secret`
- **필수 환경변수 키 (`.env.sonarqube`)**:
  | 환경변수 키 | 설명 | 현재 설정 예시/기본값 |
  | :--- | :--- | :--- |
  | `SONAR_JDBC_URL` | PostgreSQL JDBC 연결 URL | `jdbc:postgresql://postgres-service.infra.svc.cluster.local:5432/sonarqube` |
  | `SONAR_JDBC_USERNAME` | DB 접속 사용자명 | `postgres` |
  | `SONAR_JDBC_PASSWORD` | DB 접속 비밀번호 (`postgres-secret`과 동일) | `<your-postgres-password>` |
  | `SONAR_WEB_JAVAOPTS` | Web 프로세스 JVM 힙 제한 | `-Xmx512m -Xms128m -XX:+HeapDumpOnOutOfMemoryError` |
  | `SONAR_CE_JAVAOPTS` | Compute Engine JVM 힙 제한 | `-Xmx512m -Xms128m -XX:+HeapDumpOnOutOfMemoryError` |
  | `SONAR_SEARCH_JAVAOPTS` | 내장 Elasticsearch JVM 힙 제한 | `-Xmx512m -Xms512m -XX:MaxDirectMemorySize=256m -XX:+HeapDumpOnOutOfMemoryError` |
  | `SONAR_SEARCH_JAVAADDITIONALOPTS` | WSL2 환경 mmap 호환 옵션 | `-Dnode.store.allow_mmap=false` |

---

## 3. 검증 및 헬스체크

```bash
# 1. 클러스터 내부 파드 시스템 상태 확인 ("status":"UP" 반환 시 정상)
kubectl exec -n infra deploy/sonarqube -c sonarqube -- curl -s http://localhost:9000/api/system/status

# 2. Makefile 단축 명령어
make check-sonarqube
```

---

## 4. 운영 및 관리 런북 (Operations & Runbook)

### 4.1 On-Demand 기동 및 절전 (Scale to 0)
SonarQube는 Web + Compute Engine + Elasticsearch 3개 JVM 프로세스를 구동하므로 약 `1.5GB`의 메모리를 사용합니다. 코드 분석이 필요할 때만 켜고 평소에는 꺼두면 호스트 메모리를 크게 절약할 수 있습니다:
```bash
# SonarQube 기동 (초기 부팅 약 60~90초 소요)
make start-sonarqube

# SonarQube 일시 정지 (메모리 ~1.5GB 즉시 반환, DB 및 PVC 데이터 안전 보존)
make stop-sonarqube
```

### 4.2 로컬 프로젝트(`my-space-front`, `my-space-backend`) 스캔 실행 예시
1. `https://sonarqube.homelab.local` 접속 ➔ 프로젝트 생성(`my-space-backend`, `my-space-front`) 및 분석 토큰(`sqp_...`) 발급.
2. 각 레포지토리에서 `npx @sonar/scan`(또는 `sonar-scanner`) 실행:
   ```bash
   npx @sonar/scan \
     -Dsonar.host.url=https://sonarqube.homelab.local \
     -Dsonar.token=<YOUR_SONAR_TOKEN> \
     -Dsonar.projectKey=my-space-backend
   ```
