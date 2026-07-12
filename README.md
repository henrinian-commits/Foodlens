# FoodLens

FoodLens는 iOS 17+를 지원하는 SwiftUI 기반 음식 기록 앱이다.

## 현재 구현 상태

- SwiftData `SchemaV1` 기반 로컬 저장 계층
- 사용자 온보딩과 영양 목표 계산
- Today 화면의 일일 영양 요약과 식사 기록
- History 화면의 날짜별 식사 기록 조회
- 하나의 `MealEntry`에 여러 `FoodEntry`를 저장하는 구조
- 음식 직접 추가, 수정, 삭제와 식사 단위 편집, 삭제
- AVFoundation 기반 후면 카메라 촬영과 권한 처리
- `PhotosPicker` 기반 사진 한 장 선택
- 방향 정규화, 1600px 축소, JPEG 압축, 메타데이터 제거 전처리
- `PreparedImage` 기반 Mock 음식 분석과 여러 음식 후보 검토
- 후보별 중량·영양정보 편집, 추가, 삭제
- 분석 결과를 새 식사 또는 기존 식사에 여러 `FoodEntry`로 저장
- 전체 테스트 72개

## 데이터 구조

`MealEntry`는 식사 시간, 식사 유형, 메모와 같은 식사 단위 정보를 가진다. 각 `MealEntry`는 여러 `FoodEntry`를 포함하며, 식사의 영양 합계는 포함된 음식의 영양 스냅샷을 합산해 계산한다.

`FoodEntry`는 음식명, 섭취량, 영양 스냅샷과 사용자 편집 여부를 저장한다. `MealEntry` 삭제 시 연결된 `FoodEntry`도 함께 삭제된다.

## 사진 준비 정책

- 원본 음식 사진과 처리된 사진을 영구 저장하지 않는다.
- 사진은 현재 capture flow의 미리보기와 전처리 중에만 메모리에 유지한다.
- `MealEntry`와 `FoodEntry`에는 사진을 연결하지 않는다.
- 전처리 결과는 후속 분석 단계가 사용할 `PreparedImage`로 만든다.

## 다음 단계

- `FoodImageAnalyzer`의 Mock 구현을 실제 Gemini 연동 구현으로 교체
- 전송 직전 2MB hard limit 또는 추가 리사이즈 정책 구현

## Mock 분석 경계

현재 음식 후보와 영양값은 `MockFoodImageAnalyzer`의 고정 시나리오 결과다. 실제 사진 내용을 인식하지 않으며 네트워크 요청도 수행하지 않는다. 분석 UI와 편집·저장 흐름만 검증한다.

## 아직 미구현

- Gemini
- 실제 음식 인식
- Firebase
- 식약처 API
- 음식 사진 영구 저장
- HealthKit
- iCloud

## Local setup

1. Copy `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig`.
2. Keep API keys empty. No external API client exists yet.
3. Open `FoodLens.xcodeproj` and run the `FoodLens` scheme.

`Secrets.xcconfig` is ignored by Git. Never add a production API key to the app binary.
