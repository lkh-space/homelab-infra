# 🛡️ Homelab 보안 정적 분석 및 공급망 보안 가이드 (Security & SBOM)

이 문서는 `homelab-infra` 클러스터 및 마이크로서비스 애플리케이션(`my-space-front`, `my-space-backend`)의 **보안 취약점 탐지(SAST)**, **인프라 설정 오류(Misconfig)**, **시크릿 유출 방지**, 그리고 **소프트웨어 자재 명세서(SBOM)** 생성·관리 표준 절차를 정의합니다.

---

## 1. 보안 도구 체계 및 역할 분담 (DevSecOps Stack)

우리 홈랩은 SonarQube를 포함하여 총 3가지 오픈소스 보안 도구를 조합하여 엔터프라이즈급 보안 거버넌스를 구축합니다:

| 도구 | 주력 분석 영역 | 실행 방식 | 연동 대상 |
| :--- | :--- | :--- | :--- |
| **SonarQube** (`Community`) | **코드 품질 & 커버리지 대시보드**<br>• 코드 스멜, 중복도, 인지 복잡도<br>• Vitest 테스트 커버리지(`lcov`) 시각화 | 웹 플랫폼<br>(`https://sonarqube.homelab.local`) | `my-space-backend`<br>`my-space-front` |
| **Semgrep OSS** | **소스코드 보안 (SAST)**<br>• OWASP Top 10, Injection, XSS, SSRF<br>• NestJS/React 보안 안티패턴 | 로컬 CLI / CI | `apps/`, `libs/`, `src/` (TS/JS/Python) |
| **Trivy** (`Apache 2.0`) | **인프라/공급망 보안 (IaC / SCA / Secret / SBOM)**<br>• K8s 매니페스트 보안 설정 오류(Misconfig)<br>• 시크릿/토큰 유출 검사<br>• 의존성 패키지 CVE 취약점<br>• **CycloneDX 표준 포맷 SBOM 명세서 생성** | 로컬 CLI / K8s 일회성 Job | `homelab-infra/k8s/`<br>컨테이너 이미지<br>`pnpm-lock.yaml` |

---

## 2. 인프라(`homelab-infra`) 보안 검사 실행 런북

`Makefile`을 통해 단 한 줄의 명령어로 로컬 CLI 및 K8s 파드 환경에서 즉시 검사할 수 있습니다.

### 2.1 로컬 초고속 보안 검사 (3초 컷)
```bash
# 1. K8s 매니페스트 보안 설정 오류(Misconfig) 스캔
make scan-infra

# 2. 형상 관리 대상 내 시크릿/토큰 유출 스캔
make scan-secrets

# 3. 인프라/스크립트 소스 보안 검사 (Semgrep)
make scan-sast

# 4. 종합 보안 검사 일괄 실행
make scan-all
```

### 2.2 쿠버네티스 파드로 실행 (K8s One-Shot Job)
맥북에 Trivy가 없거나 클러스터 내부 관점에서 검사하고자 할 때:
```bash
# K8s 클러스터 내부 리소스 보안 진단
make k8s-scan-infra
```

---

## 3. SBOM (소프트웨어 자재 명세서) 생성 런북

보안 감사, 공급망 보안 검증 및 CVE 추적을 위해 **국제 표준인 CycloneDX 포맷**으로 SBOM 명세서를 생성합니다.

### 3.1 컨테이너 이미지 SBOM 생성
홈랩에서 구동 중인 주요 컨테이너 이미지의 SBOM을 즉시 추출할 수 있습니다:
```bash
# RustFS 컨테이너 SBOM 생성
make sbom-rustfs

# SonarQube 컨테이너 SBOM 생성
make sbom-sonarqube
```
생성된 `*.cdx.json` 파일에는 컨테이너 내부의 모든 OS 라이브러리(Alpine/Debian), 런타임 버전, 라이선스, PURL 고유 식별자가 구조화되어 기록됩니다.

---

## 4. 백엔드(`my-space-backend`) & 프론트엔드(`my-space-front`) 연동 규격

각 애플리케이션 레포지토리에서는 `package.json`의 `scripts`에 아래 명령어를 등록하여 사용합니다:

### 백엔드 (`my-space-backend`)
```json
{
  "scripts": {
    "security:sast": "semgrep scan --config p/typescript --config p/nodejs --config p/security-audit apps/ libs/",
    "security:sca": "trivy fs --scanners vuln,secret .",
    "sbom": "trivy fs --format cyclonedx --output sbom.cdx.json ."
  }
}
```

### 프론트엔 (`my-space-front`)
```json
{
  "scripts": {
    "security:sast": "semgrep scan --config p/react --config p/security-audit apps/web/src/",
    "security:sca": "trivy fs --scanners vuln,secret .",
    "sbom": "trivy fs --format cyclonedx --output sbom.cdx.json ."
  }
}
```

