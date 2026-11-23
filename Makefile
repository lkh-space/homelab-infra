# ==============================================================================
# Homelab Infra - 운영 자동화 Makefile
# ==============================================================================

SHELL := /bin/bash
NAMESPACE := infra

# 색상 정의 (tput 사용으로 맥/리눅스 호환성 극대화)
CYAN   := $(shell tput setaf 6 2>/dev/null || echo "")
GREEN  := $(shell tput setaf 2 2>/dev/null || echo "")
YELLOW := $(shell tput setaf 3 2>/dev/null || echo "")
RED    := $(shell tput setaf 1 2>/dev/null || echo "")
RESET  := $(shell tput sgr0 2>/dev/null || echo "")

.PHONY: help status start stop restart secrets deploy hosts check ca certs \
        start-postgres stop-postgres check-postgres \
        start-mongo stop-mongo check-mongo \
        start-rustfs stop-rustfs check-rustfs \
        start-opensearch stop-opensearch check-opensearch \
        start-rabbitmq stop-rabbitmq check-rabbitmq \
        start-redis stop-redis check-redis \
        start-qdrant stop-qdrant check-qdrant \
        start-kubeview stop-kubeview check-kubeview \
        start-sonarqube stop-sonarqube check-sonarqube \
        scan-infra scan-secrets scan-sast scan-all k8s-scan-infra sbom-rustfs sbom-sonarqube \
        check-monitoring check-backend \
        mem stop-apps start-apps stop-heavy start-heavy sleep wake \
        audit-users

## -----------------------------------------------------------------------------
## 📖 도움말
## -----------------------------------------------------------------------------
help:
	@echo ""
	@echo "🏠 $(CYAN)Homelab Infra - 운영 명령어 모음$(RESET)"
	@echo "================================================================="
	@echo "  $(YELLOW)[전체 일괄 제어]$(RESET)"
	@echo "    make status            - 파드, PVC, Ingress 상태 한눈에 조회"
	@echo "    make start             - 6대 서비스 및 KubeView 전체 기동 (Scale Up)"
	@echo "    make stop              - 6대 서비스 및 KubeView 일시 정지 (Scale to 0)"
	@echo "    make restart           - 전체 서비스 재기동"
	@echo "    make check             - 6대 서비스 및 KubeView 헬스체크 일괄 실행"
	@echo "    make audit-users       - 전체 인프라 계정 및 권한 전수 감사 (이상 계정 탐지)"
	@echo ""
	@echo "  $(YELLOW)[⚡️ 호스트 리소스 절약 (Resource Saver)]$(RESET)"
	@echo "    make mem               - 메모리 점유율 및 파드별 자원 랭킹 조회"
	@echo "    make stop-apps         / make start-apps   (My Space 앱 On/Off, ~140MB 절약)"
	@echo "    make stop-heavy        / make start-heavy  (OpenSearch+Mongo On/Off, ~1.8GB 절약)"
	@echo "    make sleep             / make wake         (전체 딥슬립 / 전체 기동, ~3.5GB+ 절약)"
	@echo ""
	@echo "  $(YELLOW)[개별 서비스 On / Off]$(RESET)"
	@echo "    make start-postgres    / make stop-postgres"
	@echo "    make start-mongo       / make stop-mongo   (3노드 정족수 보장)"
	@echo "    make start-rustfs      / make stop-rustfs"
	@echo "    make start-opensearch  / make stop-opensearch"
	@echo "    make start-rabbitmq    / make stop-rabbitmq"
	@echo "    make start-redis       / make stop-redis"
	@echo "    make start-qdrant      / make stop-qdrant"
	@echo "    make start-kubeview    / make stop-kubeview"
	@echo "    make start-sonarqube   / make stop-sonarqube"
	@echo ""
	@echo "  $(YELLOW)[개별 서비스 헬스체크]$(RESET)"
	@echo "    make check-postgres    / make check-mongo"
	@echo "    make check-rustfs      / make check-opensearch"
	@echo "    make check-rabbitmq    / make check-redis"
	@echo "    make check-qdrant      / make check-sonarqube"
	@echo ""
	@echo "  $(YELLOW)[🛡️ 보안 취약점 스캔 & SBOM (DevSecOps)]$(RESET)"
	@echo "    make scan-infra        - k8s 매니페스트 보안 설정 오류(Misconfig) 스캔 (Trivy)"
	@echo "    make scan-secrets      - 형상 관리 대상 내 시크릿/토큰 유출 스캔 (Trivy)"
	@echo "    make scan-sast         - 인프라 스크립트 보안 취약점 스캔 (Semgrep)"
	@echo "    make scan-all          - 인프라 전체 종합 보안 진단 일괄 실행"
	@echo "    make k8s-scan-infra    - K8s 클러스터 내부 파드로 인프라 진단 (One-Shot Job)"
	@echo "    make sbom-rustfs       - RustFS 이미지 CycloneDX SBOM 생성 (Trivy)"
	@echo "    make sbom-sonarqube    - SonarQube 이미지 CycloneDX SBOM 생성 (Trivy)"
	@echo ""
	@echo "  $(YELLOW)[배포 및 시크릿 / 네트워크 / TLS]$(RESET)"
	@echo "    make secrets           - .env 파일들로부터 k8s Secret 일괄 갱신"
	@echo "    make deploy            - 모든 k8s 매니페스트 및 Ingress 배포"
	@echo "    make hosts             - 맥북 /etc/hosts에 도메인 자동 등록"
	@echo "    make ca                - 맥북 키체인에 루트 CA 인증서 등록 (브라우저 초록 자물쇠)"
	@echo "    make certs             - cert-manager 및 TLS 인증서 발급 상태 확인"
	@echo "================================================================="
	@echo ""

## -----------------------------------------------------------------------------
## 📊 상태 조회 (Status)
## -----------------------------------------------------------------------------
status:
	@echo "$(CYAN)=== 1. 클러스터 노드 ===$(RESET)"
	@kubectl get nodes -o wide
	@echo ""
	@echo "$(CYAN)=== 2. 인프라 파드 (${NAMESPACE}) ===$(RESET)"
	@kubectl get pods -n $(NAMESPACE) -o wide
	@echo ""
	@echo "$(CYAN)=== 3. 영속 볼륨 (PVC) ===$(RESET)"
	@kubectl get pvc -n $(NAMESPACE)
	@echo ""
	@echo "$(CYAN)=== 4. Ingress 도메인 라우팅 ===$(RESET)"
	@kubectl get ingress -n $(NAMESPACE)
	@echo ""
	@echo "$(CYAN)=== 5. TLS 인증서 (cert-manager) ===$(RESET)"
	@kubectl get certificate -n $(NAMESPACE)

## -----------------------------------------------------------------------------
## 🚀 전체 서비스 기동 / 정지 (Scale to 0 / Scale Up)
## -----------------------------------------------------------------------------
start:
	@echo "$(GREEN)🚀 전체 인프라 서비스를 기동합니다...$(RESET)"
	@kubectl scale deployment postgres rustfs opensearch-dashboards kubeview prometheus kube-state-metrics loki grafana authelia --replicas=1 -n $(NAMESPACE)
	@kubectl scale statefulset opensearch rabbitmq redis qdrant --replicas=1 -n $(NAMESPACE)
	@kubectl scale statefulset mongodb --replicas=3 -n $(NAMESPACE)
	@echo "$(GREEN)✔ 전체 서비스 기동 명령 완료 (파드가 뜨기까지 수 초가 소요됩니다)$(RESET)"

stop:
	@echo "$(YELLOW)🛑 전체 인프라 서비스를 일시 정지(Scale to 0)합니다...$(RESET)"
	@kubectl scale deployment postgres rustfs opensearch-dashboards kubeview prometheus kube-state-metrics loki grafana authelia --replicas=0 -n $(NAMESPACE)
	@kubectl scale statefulset mongodb opensearch rabbitmq redis qdrant --replicas=0 -n $(NAMESPACE)
	@echo "$(YELLOW)✔ 전체 서비스 정지 완료 (PVC 볼륨 데이터는 안전하게 보존됩니다)$(RESET)"

restart: stop start

## -----------------------------------------------------------------------------
## ⚡️ 호스트 리소스 절약 (Resource Saver)
## -----------------------------------------------------------------------------
mem:
	@./scripts/resource-saver.sh status

stop-apps:
	@./scripts/resource-saver.sh apps-off

start-apps:
	@./scripts/resource-saver.sh apps-on

stop-heavy:
	@./scripts/resource-saver.sh heavy-off

start-heavy:
	@./scripts/resource-saver.sh heavy-on

sleep:
	@./scripts/resource-saver.sh sleep

wake:
	@./scripts/resource-saver.sh wake

## -----------------------------------------------------------------------------
## 🎯 개별 서비스 제어 (On / Off)
## -----------------------------------------------------------------------------
# PostgreSQL
start-postgres:
	@echo "$(GREEN)🚀 PostgreSQL 기동...$(RESET)"
	@kubectl scale deployment postgres --replicas=1 -n $(NAMESPACE)

stop-postgres:
	@echo "$(YELLOW)🛑 PostgreSQL 일시 정지...$(RESET)"
	@kubectl scale deployment postgres --replicas=0 -n $(NAMESPACE)

# MongoDB (3-Node ReplicaSet 정족수 보장)
start-mongo:
	@echo "$(GREEN)🚀 MongoDB Replica Set 기동 (3노드)...$(RESET)"
	@kubectl scale statefulset mongodb --replicas=3 -n $(NAMESPACE)

stop-mongo:
	@echo "$(YELLOW)🛑 MongoDB Replica Set 일시 정지...$(RESET)"
	@kubectl scale statefulset mongodb --replicas=0 -n $(NAMESPACE)

# RustFS (S3 Object Storage)
start-rustfs:
	@echo "$(GREEN)🚀 RustFS 기동...$(RESET)"
	@kubectl scale deployment rustfs --replicas=1 -n $(NAMESPACE)

stop-rustfs:
	@echo "$(YELLOW)🛑 RustFS 일시 정지...$(RESET)"
	@kubectl scale deployment rustfs --replicas=0 -n $(NAMESPACE)

# OpenSearch & Dashboards
start-opensearch:
	@echo "$(GREEN)🚀 OpenSearch 및 Dashboards 기동...$(RESET)"
	@kubectl scale statefulset opensearch --replicas=1 -n $(NAMESPACE)
	@kubectl scale deployment opensearch-dashboards --replicas=1 -n $(NAMESPACE)

stop-opensearch:
	@echo "$(YELLOW)🛑 OpenSearch 및 Dashboards 일시 정지...$(RESET)"
	@kubectl scale statefulset opensearch --replicas=0 -n $(NAMESPACE)
	@kubectl scale deployment opensearch-dashboards --replicas=0 -n $(NAMESPACE)

# RabbitMQ
start-rabbitmq:
	@echo "$(GREEN)🚀 RabbitMQ 기동...$(RESET)"
	@kubectl scale statefulset rabbitmq --replicas=1 -n $(NAMESPACE)

stop-rabbitmq:
	@echo "$(YELLOW)🛑 RabbitMQ 일시 정지...$(RESET)"
	@kubectl scale statefulset rabbitmq --replicas=0 -n $(NAMESPACE)

# Redis
start-redis:
	@echo "$(GREEN)🚀 Redis 기동...$(RESET)"
	@kubectl scale statefulset redis --replicas=1 -n $(NAMESPACE)

stop-redis:
	@echo "$(YELLOW)🛑 Redis 일시 정지...$(RESET)"
	@kubectl scale statefulset redis --replicas=0 -n $(NAMESPACE)

# Qdrant (Vector DB)
start-qdrant:
	@echo "$(GREEN)🚀 Qdrant 기동...$(RESET)"
	@kubectl scale statefulset qdrant --replicas=1 -n $(NAMESPACE)

stop-qdrant:
	@echo "$(YELLOW)🛑 Qdrant 일시 정지...$(RESET)"
	@kubectl scale statefulset qdrant --replicas=0 -n $(NAMESPACE)

# KubeView
start-kubeview:
	@echo "$(GREEN)🚀 KubeView 기동...$(RESET)"
	@kubectl scale deployment kubeview --replicas=1 -n $(NAMESPACE)

stop-kubeview:
	@echo "$(YELLOW)🛑 KubeView 일시 정지...$(RESET)"
	@kubectl scale deployment kubeview --replicas=0 -n $(NAMESPACE)

# SonarQube (코드 정적 분석 & 품질 게이트)
start-sonarqube:
	@echo "$(GREEN)🚀 SonarQube 기동...$(RESET)"
	@kubectl scale deployment sonarqube --replicas=1 -n $(NAMESPACE)

stop-sonarqube:
	@echo "$(YELLOW)🛑 SonarQube 일시 정지...$(RESET)"
	@kubectl scale deployment sonarqube --replicas=0 -n $(NAMESPACE)

## -----------------------------------------------------------------------------
## 🩺 헬스체크 (Health Checks)
## -----------------------------------------------------------------------------
check: check-postgres check-mongo check-rustfs check-opensearch check-rabbitmq check-redis check-qdrant check-kubeview
	@echo ""
	@echo "$(GREEN)✨ 모든 서비스 검증 완료!$(RESET)"

check-postgres:
	@echo -n "🐘 PostgreSQL 상태 점검: "
	@kubectl exec -n $(NAMESPACE) deploy/postgres -- pg_isready -q && echo "$(GREEN)정상 (Ready)$(RESET)" || echo "$(RED)응답 없음$(RESET)"

check-mongo:
	@echo -n "🍃 MongoDB ReplicaSet 점검: "
	@kubectl exec -n $(NAMESPACE) mongodb-0 -c mongodb -- /bin/bash -c 'mongosh -u "$$MONGO_INITDB_ROOT_USERNAME" -p "$$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin --quiet --eval "rs.status().ok"' 2>/dev/null | grep -q "1" && echo "$(GREEN)정상 (ReplicaSet OK)$(RESET)" || echo "$(RED)확인 필요$(RESET)"

check-rustfs:
	@echo -n "🪣 RustFS 헬스체크: "
	@kubectl exec -n $(NAMESPACE) deploy/rustfs -c rustfs -- curl -s -f http://localhost:9000/health >/dev/null && echo "$(GREEN)정상 (Ready)$(RESET)" || echo "$(RED)확인 필요$(RESET)"

check-opensearch:
	@echo -n "🔍 OpenSearch 클러스터 점검: "
	@kubectl exec -n $(NAMESPACE) opensearch-0 -- curl -s -k -o /dev/null -w "%{http_code}" https://localhost:9200 | grep -E -q "(200|401)" && echo "$(GREEN)정상 (Cluster Active)$(RESET)" || echo "$(RED)확인 필요$(RESET)"

check-rabbitmq:
	@echo -n "🐇 RabbitMQ 브로커 점검: "
	@kubectl exec -n $(NAMESPACE) rabbitmq-0 -- rabbitmq-diagnostics -q check_running 2>/dev/null && echo "$(GREEN)정상 (Running)$(RESET)" || echo "$(RED)확인 필요$(RESET)"

check-redis:
	@echo -n "⚡ Redis PING 점검: "
	@kubectl exec -n $(NAMESPACE) redis-0 -- /bin/sh -c 'redis-cli -a "$$REDIS_PASSWORD" ping' 2>/dev/null | grep -q "PONG" && echo "$(GREEN)정상 (PONG)$(RESET)" || echo "$(RED)확인 필요$(RESET)"

check-qdrant:
	@echo -n "🧠 Qdrant 벡터 DB 점검: "
	@kubectl exec -n $(NAMESPACE) qdrant-0 -- curl -s -f http://localhost:6333/readyz >/dev/null 2>&1 && echo "$(GREEN)정상 (Ready)$(RESET)" || echo "$(RED)확인 필요$(RESET)"

check-kubeview:
	@echo -n "👁️  KubeView 헬스체크: "
	@kubectl exec -n $(NAMESPACE) deploy/kubeview -- wget -q -O - http://localhost:8000/health >/dev/null 2>&1 && echo "$(GREEN)정상 (Ready)$(RESET)" || echo "$(RED)확인 필요$(RESET)"

check-sonarqube:
	@echo -n "🔎 SonarQube 헬스체크: "
	@kubectl exec -n $(NAMESPACE) deploy/sonarqube -c sonarqube -- curl -s http://localhost:9000/api/system/status 2>/dev/null | grep -q '"status":"UP"' && echo "$(GREEN)정상 (UP)$(RESET)" || echo "$(RED)확인 필요$(RESET)"

check-backend:
	@echo -n "🚀 Backend 헬스체크: "
	@curl -k -s -f https://api.homelab.local/health >/dev/null 2>&1 && echo "$(GREEN)정상 (Ready)$(RESET)" || echo "$(RED)확인 필요$(RESET)"

check-monitoring:
	@echo "$(CYAN)=== 📈 모니터링 & 로깅 스택 점검 ===$(RESET)"
	@echo -n "🔥 Prometheus 헬스체크: "
	@kubectl exec -n $(NAMESPACE) deploy/prometheus -- wget -q -O - http://localhost:9090/-/ready >/dev/null 2>&1 && echo "$(GREEN)정상 (Ready)$(RESET)" || echo "$(RED)확인 필요$(RESET)"
	@echo -n "🪵 Loki 헬스체크: "
	@kubectl exec -n $(NAMESPACE) deploy/loki -- wget -q -O - http://localhost:3100/ready >/dev/null 2>&1 && echo "$(GREEN)정상 (Ready)$(RESET)" || echo "$(RED)확인 필요$(RESET)"
	@echo -n "📊 Grafana 헬스체크: "
	@kubectl exec -n $(NAMESPACE) deploy/grafana -- wget -q -O - http://localhost:3000/api/health >/dev/null 2>&1 && echo "$(GREEN)정상 (Ready)$(RESET)" || echo "$(RED)확인 필요$(RESET)"
	@echo -n "🚚 Alloy 로그수집기 점검: "
	@kubectl get pods -n $(NAMESPACE) -l app=alloy --no-headers | grep -q "Running" && echo "$(GREEN)정상 (Running)$(RESET)" || echo "$(RED)확인 필요$(RESET)"

## -----------------------------------------------------------------------------
## 🔒 시크릿 / 배포 / 네트워크 관리
## -----------------------------------------------------------------------------
secrets:
	@echo "$(CYAN)🔑 .env 파일들로부터 Kubernetes Secret을 일괄 생성/갱신합니다...$(RESET)"
	@kubectl create namespace $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	@kubectl create secret generic postgres-secret --from-env-file=k8s/postgres/.env.postgres -n $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	@kubectl create secret generic mongo-secret --from-env-file=k8s/mongo/.env.mongo -n $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	@kubectl create secret generic rustfs-secret --from-env-file=k8s/rustfs/.env.rustfs -n $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	@kubectl create secret generic opensearch-secret --from-env-file=k8s/opensearch/.env.opensearch -n $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	@kubectl create secret generic rabbitmq-secret --from-env-file=k8s/rabbitmq/.env.rabbitmq -n $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	@kubectl create secret generic redis-secret --from-env-file=k8s/redis/.env.redis -n $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	@if [ -f k8s/qdrant/.env.qdrant ]; then \
		kubectl create secret generic qdrant-secret --from-env-file=k8s/qdrant/.env.qdrant -n $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f - ; \
	fi
	@if [ -f k8s/authelia/.env.authelia ]; then \
		kubectl create secret generic authelia-secret --from-env-file=k8s/authelia/.env.authelia -n $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f - ; \
	fi
	@if [ -f k8s/authelia/users_database.yml ]; then \
		kubectl create secret generic authelia-users --from-file=users_database.yml=k8s/authelia/users_database.yml -n $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f - ; \
	fi
	@if [ -f k8s/grafana/.env.grafana ]; then \
		kubectl create secret generic grafana-secret --from-env-file=k8s/grafana/.env.grafana -n $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f - ; \
	fi
	@if [ -f k8s/sonarqube/.env.sonarqube ]; then \
		kubectl create secret generic sonarqube-secret --from-env-file=k8s/sonarqube/.env.sonarqube -n $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f - ; \
	fi
	@if [ -f k8s/apps/api/.env.api ]; then \
		kubectl create secret generic api-secret --from-env-file=k8s/apps/api/.env.api -n apps --dry-run=client -o yaml | kubectl apply -f - ; \
	fi
	@if [ -f k8s/apps/ai/.env.ai ]; then \
		kubectl create secret generic ai-secret --from-env-file=k8s/apps/ai/.env.ai -n apps --dry-run=client -o yaml | kubectl apply -f - ; \
	fi
	@if [ -f k8s/apps/frontend/.env.frontend ]; then \
		kubectl create secret generic frontend-secret --from-env-file=k8s/apps/frontend/.env.frontend -n apps --dry-run=client -o yaml | kubectl apply -f - ; \
	fi
	@if [ -f k8s/apps/forward-auth-secret-middleware.yaml ]; then \
		kubectl apply -f k8s/apps/forward-auth-secret-middleware.yaml ; \
	fi
	@echo "$(GREEN)✔ 전체 서비스 Secret 등록/갱신 완료$(RESET)"

deploy:
	@echo "$(CYAN)📦 모든 Kubernetes 매니페스트 및 Ingress를 적용합니다...$(RESET)"
	@kubectl apply -f k8s/cert-manager/cluster-issuer.yaml
	@kubectl apply -f k8s/postgres/postgres.yaml
	@kubectl apply -f k8s/mongo/mongo.yaml
	@kubectl apply -f k8s/rustfs/rustfs.yaml
	@kubectl apply -f k8s/opensearch/opensearch.yaml
	@kubectl apply -f k8s/rabbitmq/rabbitmq.yaml
	@kubectl apply -f k8s/redis/redis.yaml
	@kubectl apply -f k8s/qdrant/qdrant.yaml
	@kubectl apply -f k8s/kubeview/kubeview.yaml
	@kubectl apply -f k8s/sonarqube/sonarqube.yaml
	@kubectl apply -f k8s/prometheus/prometheus-rbac.yaml
	@kubectl apply -f k8s/prometheus/prometheus-config.yaml
	@kubectl apply -f k8s/prometheus/prometheus.yaml
	@kubectl apply -f k8s/node-exporter/node-exporter.yaml
	@kubectl apply -f k8s/kube-state-metrics/kube-state-metrics.yaml
	@kubectl apply -f k8s/loki/loki-config.yaml
	@kubectl apply -f k8s/loki/loki.yaml
	@kubectl apply -f k8s/alloy/alloy-config.yaml
	@kubectl apply -f k8s/alloy/alloy.yaml
	@kubectl apply -f k8s/grafana/grafana-datasources.yaml
	@kubectl apply -f k8s/grafana/grafana-dashboards.yaml
	@kubectl apply -f k8s/grafana/my-space-dashboard.yaml
	@kubectl apply -f k8s/grafana/infra-anomaly-dashboard.yaml
	@kubectl apply -f k8s/grafana/grafana.yaml
	@kubectl apply -f k8s/ingress/infra-ingress.yaml
	@if [ -f k8s/apps/forward-auth-secret-middleware.yaml ]; then \
		kubectl apply -f k8s/apps/forward-auth-secret-middleware.yaml ; \
	fi
	@echo "$(GREEN)✔ 전체 매니페스트 배포 완료$(RESET)"

hosts:
	@echo "$(CYAN)🌐 맥북 /etc/hosts 도메인 등록 스크립트를 실행합니다...$(RESET)"
	@sudo ./scripts/setup-hosts.sh 192.168.0.10

ca:
	@echo "$(CYAN)🔒 맥북 시스템 키체인에 루트 CA 인증서를 등록합니다...$(RESET)"
	@sudo ./scripts/install-ca.sh

certs:
	@echo "$(CYAN)📜 cert-manager ClusterIssuer 및 발급 인증서 현황...$(RESET)"
	@kubectl get clusterissuer,certificate -A

audit-users:
	@./scripts/audit-users.sh

## -----------------------------------------------------------------------------
## 🛡️ 보안 취약점 스캔 & SBOM 생성 (Trivy & Semgrep)
## -----------------------------------------------------------------------------
scan-infra:
	@echo "$(CYAN)🔍 [Trivy] Kubernetes 매니페스트 보안 설정 오류(Misconfig) 스캔...$(RESET)"
	@trivy config ./k8s --severity HIGH,CRITICAL --exit-code 0

scan-secrets:
	@echo "$(CYAN)🔑 [Trivy] 시크릿 및 민감 토큰 유출 스캔...$(RESET)"
	@trivy fs --scanners secret .

scan-sast:
	@echo "$(CYAN)🛡️  [Semgrep] 인프라 스크립트 보안 정적 분석 (SAST)...$(RESET)"
	@semgrep scan --config p/security-audit --config p/ci scripts/

scan-all: scan-infra scan-secrets scan-sast
	@echo ""
	@echo "$(GREEN)✨ 인프라 보안 종합 진단 완료!$(RESET)"

k8s-scan-infra:
	@echo "$(CYAN)☸️  [K8s Job] 쿠버네티스 일회성 파드로 클러스터 리소스 진단...$(RESET)"
	@kubectl run trivy-scanner --rm -i --restart=Never --image=aquasec/trivy:latest -- k8s --report summary cluster

sbom-rustfs:
	@echo "$(CYAN)📦 [Trivy] RustFS 컨테이너 이미지 CycloneDX SBOM 생성...$(RESET)"
	@trivy image --format cyclonedx --output sbom-rustfs.cdx.json rustfs/rustfs:latest
	@echo "$(GREEN)✔ sbom-rustfs.cdx.json 생성 완료$(RESET)"

sbom-sonarqube:
	@echo "$(CYAN)📦 [Trivy] SonarQube 컨테이너 이미지 CycloneDX SBOM 생성...$(RESET)"
	@trivy image --format cyclonedx --output sbom-sonarqube.cdx.json sonarqube:community
	@echo "$(GREEN)✔ sbom-sonarqube.cdx.json 생성 완료$(RESET)"

