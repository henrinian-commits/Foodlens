# FoodLens Project Status

## 완료 단계

- 0단계: Xcode 프로젝트와 디자인 시스템
- 1단계: Today, History, Statistics, Settings 기본 4탭 UI
- 2단계: SwiftData `SchemaV1` 저장 계층
- 3단계: 온보딩과 영양 목표 계산
- 4단계: Today, History, 직접 음식 추가, 편집, 삭제
- 5단계: 카메라 촬영, 사진 선택, 확인과 전처리
- 6단계: Mock 음식 분석, 후보 검토·편집, 다중 음식 저장
- 7단계: Gemini 음식 식별과 양 추정, 구조화 응답 검증, 임시 SeedNutrition 매칭

## 7단계 설계

- `FoodImageAnalyzer` 프로토콜과 `MockFoodImageAnalyzer`를 유지한다.
- `GeminiFoodImageAnalyzer`가 이미지 준비, API client, validator, nutrition resolver를 조합한다.
- `GeminiAPIClient`는 `URLSession` 기반이며 HTTP transport, logger, sleeper를 주입할 수 있다.
- 요청은 inline `image/jpeg`, 한국 음식 분석 prompt, response schema, request ID를 포함한다.
- 기본 모델은 `GeminiConfiguration.defaultModelName` 한 곳에서 관리한다.
- `GeminiResponseValidator`가 schema version, food count, index, 문자열과 배열 길이, 양 범위, confidence, bounding box를 검증한다.
- Gemini DTO에는 영양값 필드가 없다.
- `SeedNutritionResolver`는 Gemini 이름과 검색어를 제한된 seed와 매칭하고 예상량에 비례한 샘플 영양값을 만든다.
- 미매칭 음식과 Gemini 확인 질문이 있는 음식은 사용자 확인 전 저장할 수 없다.
- `SchemaV1`은 변경하지 않았다.

## 이미지 전송

- 기존 전처리는 방향 정규화, 긴 변 1600px 제한, JPEG 압축, 메타데이터 제거를 수행한다.
- Gemini 전송 직전 실제 `jpegData.count`를 기준으로 2,000,000바이트 hard limit를 적용한다.
- 초과 JPEG는 긴 변과 품질을 단계적으로 더 낮춘다.
- 여전히 초과하거나 유효한 JPEG가 아니면 API를 호출하지 않는다.
- Base64 인코딩으로 이미지 payload가 약 33% 증가함을 전제로 binary limit를 먼저 적용한다.

## 오류와 재시도

- API 키 없음, Release 직접 호출 금지, 오프라인, timeout, 취소, 400, 401/403, 413, 429, 5xx를 구분한다.
- safety filter, 빈 응답, JSON decode 실패, semantic validation 실패, 분석 불가 사진을 구분한다.
- 429와 5xx만 exponential backoff와 jitter로 최대 2회 재시도한다.
- UI에는 기술 오류나 Gemini 원문 대신 사용자 행동 중심 메시지를 표시한다.
- 실패 화면은 다시 시도, 다른 사진 선택, 직접 음식 추가, 취소를 제공한다.
- 분석 불가 상태는 일반 기술 실패와 별도 표시한다.

## 키와 런타임 선택

- Preview와 XCTest는 Mock 또는 stub을 사용한다.
- Debug는 `Config/Secrets.xcconfig`의 키가 있을 때만 Gemini를 사용한다.
- Debug 키가 없으면 충돌 없이 설정 오류를 표시한다.
- Release는 Secrets 파일을 include하지 않고 `#if DEBUG` 밖에서 직접 analyzer를 생성하지 않는다.
- xcconfig 주입 키도 Debug 앱 바이너리에 포함되므로 개인 테스트 전용이다.
- TestFlight 전 서버 프록시 전환이 필수 TODO다.

## 로그 정책

- 기록: request ID, 상태 코드, 지연 시간, JPEG byte 수, 모델명, attempt, 결과 유형
- 금지: API 키, Base64, 사용자 사진, 전체 Gemini 응답, 민감한 prompt 데이터

## 검증 상태

- 전체 테스트: 105/105 통과
- 기존 테스트 회귀: 72/72 포함
- 실제 Gemini 네트워크 호출: 기본 test suite에 없음
- Debug 시뮬레이터 build: 성공
- 컴파일 오류: 0
- 실제 compiler warning: 0

알려진 비문제 로그:

```text
Metadata extraction skipped. No AppIntents.framework dependency found.
```

AppIntents를 사용하지 않아 발생하는 skip 로그다.

## 다음 단계

- 식약처 또는 별도 영양 데이터 API와 `NutritionRepository` 구현
- TestFlight 전 서버 프록시 구현과 직접 키 제거
- 개인 음식 fixture를 사용한 실제 Gemini 계약 수동 확인

## 아직 구현하지 않음

- Firebase
- 서버리스 프록시
- 식약처 및 USDA API
- 사진 영구 저장
- LiDAR, HealthKit, iCloud
- TestFlight와 App Store 배포
