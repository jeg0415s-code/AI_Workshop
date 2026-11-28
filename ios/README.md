# 숨편한날 (AsthmaAlert) — iOS

천식 환자를 위한 날씨·대기 기반 준비물 알림 앱 (아이디어 시연용).
명세: [../asthma_ios_prompt.md](../asthma_ios_prompt.md)

## 구조
| 폴더 | 내용 |
|---|---|
| `AsthmaAlert/App` | 앱 진입점, 전체 상태(`AppState`), 알림 액션·백그라운드 갱신 |
| `AsthmaAlert/Engine` | `engine/asthma_alert.py` Swift 이식판, 심각도 추정, 알림 문구 |
| `AsthmaAlert/Services` | 기상청·에어코리아·꽃가루·약국 API, 위치, 알림 예약, 저장 |
| `AsthmaAlert/Views` | 온보딩, 메인, 날짜 상세, 캘린더, 검색, 약국 지도, 설정 |
| `AsthmaAlert/Resources/Data` | 시드 DB(`../Data/*.json` 복사본), 지역표, 가상 재고 규칙 |
| `AsthmaAlertTests` | Python 엔진 테스트를 옮긴 XCTest + 알림 계획 테스트 |
| `scripts` | 프로젝트 파일·아이콘·지역표 생성 스크립트 |

`Data/*.json`을 고치면 `AsthmaAlert/Resources/Data/`에도 복사해야 앱에 반영됩니다.

## 빌드
1. Xcode 라이선스 동의: `sudo xcodebuild -license accept`
2. Xcode → Settings → Accounts에서 Apple ID 로그인
3. `AsthmaAlert.xcodeproj`를 열고 Signing & Capabilities에서 Team 선택
4. 아이폰을 연결하고 실행

## 공공데이터 인증키
- 키가 없으면 **시연용 날씨**로 동작합니다.
- 앱의 설정 → 공공데이터 인증키에 넣거나, `Secrets.example.plist`를 `Secrets.plist`로 복사해 키를 넣으세요 (git 제외).
- 활용 신청할 API: 기상청 단기예보·중기예보·기상특보·꽃가루농도위험지수, 에어코리아 대기오염정보, 국립중앙의료원 약국정보

## 시연 모드
설정 → 버전을 7번 누르면 열립니다. 가짜 날씨 시나리오, 오늘 위험도 강제 설정, 1분 주기 알림, 5초 뒤 알림 보내기를 쓸 수 있습니다.
