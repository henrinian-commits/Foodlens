# FoodLens

FoodLens는 iOS 17+를 지원하는 SwiftUI 기반 음식 기록 앱이다.

## 현재 구현 상태

- SwiftData `SchemaV1` 기반 로컬 저장 계층
- 사용자 온보딩과 영양 목표 계산
- Today, History, Statistics, Settings 4탭 UI
- 여러 `FoodEntry`를 가진 `MealEntry` 생성, 편집, 삭제
- AVFoundation 카메라와 `PhotosPicker` 사진 선택
- 방향 정규화, 1600px 축소, JPEG 압축, 메타데이터 제거
- Mock 음식 분석과 후보 검토, 편집, 다중 음식 저장
- Gemini 음식 식별과 예상량 분석
- 제한된 `SeedNutritionResolver` 기반 임시 영양 매칭
- 전체 테스트 105개

`SchemaV1`은 7단계에서도 변경하지 않았다. 원본 사진과 전처리 사진도 영구 저장하지 않는다.

## Gemini 책임 경계

Gemini는 사진에서 보이는 음식 분리, 한국어 음식명과 검색어, 조리 방식, 주요 재료, 예상량 범위, 위치, 신뢰도만 반환한다. 칼로리와 탄수화물, 단백질, 지방은 Gemini 응답 schema에 없다.

`GeminiFoodImageAnalyzer`는 다음 흐름으로 기존 `FoodCandidate`를 만든다.

1. `PreparedImage`를 전송용 2,000,000바이트 이하 JPEG로 확인하거나 추가 압축한다.
2. `GeminiAPIClient`가 inline JPEG와 구조화 JSON schema를 `generateContent`에 보낸다.
3. `GeminiResponseValidator`가 응답 크기, 문자열, index, 양 범위, confidence, bounding box를 검증한다.
4. `SeedNutritionResolver`가 `nameKo`와 `searchTermsKo`를 제한된 seed 데이터와 매칭한다.
5. 미매칭 음식은 영양값 0과 확인 필요 상태로 표시하며 사용자가 직접 입력해야 저장할 수 있다.

SeedNutrition은 임시 구현이다. 실제 영양 DB는 다음 단계의 식약처 또는 별도 `NutritionRepository`로 교체한다.

## 요청 정책

- 기본 모델: `gemini-3.5-flash`
- 모델 설정 위치: `GeminiConfiguration.defaultModelName`
- 응답 MIME type: `application/json`
- 낮은 temperature와 명시적 response schema 사용
- `image/jpeg` inline data와 request ID 전송
- timeout 30초
- 429와 5xx만 exponential backoff와 jitter로 최대 2회 재시도
- 취소, 인증, 400, 413, decode, schema 오류는 자동 재시도하지 않음

JPEG binary 제한은 2,000,000바이트다. Base64 변환 시 약 4/3로 커지므로 실제 HTTP body는 이미지보다 크다. 추가 압축 후에도 제한을 넘으면 네트워크 요청 없이 다른 사진 선택을 안내한다.

## 분석기 선택

- SwiftUI Preview: `MockFoodImageAnalyzer`
- XCTest: Mock 또는 주입한 stub transport
- Debug + API 키 존재: `GeminiFoodImageAnalyzer`
- Debug + API 키 없음: 사용자에게 설정 오류 표시
- Release: 직접 Gemini API 키 사용 금지, 분석기 생성 차단

최종 사용자용 Mock/Gemini 토글은 제공하지 않는다.

## Debug API 키 설정

1. `Config/Secrets.example.xcconfig`를 `Config/Secrets.xcconfig`로 복사한다.
2. 로컬 파일의 `GEMINI_API_KEY`에 개인 테스트 키를 설정한다.
3. Debug 구성으로 `FoodLens` scheme을 실행한다.

`Config/Secrets.xcconfig`는 Git에서 제외된다. 키가 비어 있으면 앱은 충돌하지 않고 설정 오류를 표시한다.

이 방식은 Debug 앱의 Info.plist를 거쳐 키를 앱 바이너리에 포함한다. 난독화나 xcconfig는 키를 안전하게 보호하지 않는다. 개인 Debug 테스트에서만 사용한다. Release는 `Secrets.xcconfig`를 include하지 않으며 코드도 직접 Gemini analyzer 생성을 막는다.

TODO: TestFlight 배포 전에 API 키를 보관하고 Gemini를 호출하는 서버 프록시로 전환한다.

## 로그 정책

기록 항목은 request ID, HTTP 상태 코드, 지연 시간, JPEG byte 수, 모델명, 재시도 횟수다.

다음은 기록하지 않는다.

- API 키
- Base64 이미지와 사용자 사진
- 전체 Gemini 응답
- 사용자 사진에서 파생된 상세 prompt 데이터

## 실제 Gemini 수동 확인

기본 test suite는 실제 API를 호출하지 않는다. 개인 키와 개인 음식 사진으로만 다음을 확인한다.

1. Debug 키를 설정하고 앱에서 음식 사진을 선택한다.
2. 한 음식, 여러 반찬, 혼합 음식, 음료, 흐린 사진, 음식이 아닌 사진을 각각 분석한다.
3. 결과 이름, 분리, g/ml, 예상량 범위, 분석 불가 상태를 확인한다.
4. 미매칭 음식이 확인 필요로 표시되고 직접 영양 입력 후 저장되는지 확인한다.
5. Console에 키, Base64, 사진, 전체 응답이 없는지 확인한다.
6. 저장 후 사진 데이터가 SwiftData나 파일 시스템에 남지 않는지 확인한다.

## 미구현

- Firebase와 서버리스 프록시
- 식약처 및 USDA 영양 API
- 음식 사진 영구 저장
- LiDAR, HealthKit, iCloud
- TestFlight와 App Store 배포
