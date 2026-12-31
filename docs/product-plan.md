GPUNotch — 개발 계획

&#49;. 프로젝트 개요

원격 GPU 서버의 상태를 macOS 노치에서 실시간으로 확인할 수 있는 오픈소스 네이티브 앱.

SSH에 접속하여 nvidia-smi를 반복적으로 실행해야 하는 불편을 해소하고, GPU 가용 상태와 실험 종료 여부를 즉시 확인할 수 있도록 한다.

&#50;. 핵심 기능

- GPU 모니터링: GPU 사용률, VRAM, 온도, 전력 소비량 표시
- 멀티 서버: 여러 원격 GPU 서버 등록 및 통합 모니터링
- 프로세스 조회: GPU 점유 사용자, PID, 실행 프로세스 표시
- 노치 UI: 축소 상태에서 GPU 가용 현황 표시, 확장 상태에서 상세 정보 제공
- 알림: GPU 유휴 상태 전환 및 프로세스 종료 감지
- 메뉴바 모드: 노치가 없는 Mac 및 외부 모니터 지원

&#51;. 기술 스택

| 영역 | 기술 |
| --- | --- |
| Language | Swift |
| UI | SwiftUI, AppKit |
| 원격 연결 | OpenSSH, ControlMaster |
| 데이터 수집 | nvidia-smi |
| 비동기 처리 | Swift Concurrency |
| 설정 저장 | UserDefaults, Keychain(필요시) |
| 배포 | GitHub Releases, Homebrew |
| 라이선스 | MIT (잠정) |

&#52;. 개발 단계

Phase 1 — Core

- SSH 연결 및 기존 SSH Config 지원
- GPU 및 프로세스 데이터 수집·파싱
- 주기적 갱신 및 연결 복구

Phase 2 — UI

- 노치 확장·축소 인터페이스
- GPU별 상태 시각화
- 서버 등록 및 관리
- 메뉴바 모드

Phase 3 — Notifications

- GPU 유휴 상태 전환 감지
- 프로세스 종료 감지
- 사용자별 알림 설정

Phase 4 — Release

- 성능 및 안정성 개선
- README 및 설치 가이드 작성
- 코드 서명 및 공증
- GitHub Releases 및 Homebrew 배포

&#53;. 설계 원칙

- 서버 측 별도 프로그램 설치 불필요
- 관리자 권한 불필요
- 기존 SSH 인증 환경 활용
- 읽기 전용 모니터링
- 낮은 리소스 사용량
- 로컬 퍼스트