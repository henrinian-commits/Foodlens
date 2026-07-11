# FoodLens

FoodLens는 iOS 17+를 지원하는 SwiftUI 기반 음식 기록 앱이다.

## 현재 구현 상태

- SwiftData `SchemaV1` 기반 로컬 저장 계층
- 사용자 온보딩과 영양 목표 계산
- Today 화면의 일일 영양 요약과 식사 기록
- History 화면의 날짜별 식사 기록 조회
- 하나의 `MealEntry`에 여러 `FoodEntry`를 저장하는 구조
- 음식 직접 추가, 수정, 삭제와 식사 단위 편집, 삭제
- 전체 테스트 40개

## 데이터 구조

`MealEntry`는 식사 시간, 식사 유형, 메모와 같은 식사 단위 정보를 가진다. 각 `MealEntry`는 여러 `FoodEntry`를 포함하며, 식사의 영양 합계는 포함된 음식의 영양 스냅샷을 합산해 계산한다.

`FoodEntry`는 음식명, 섭취량, 영양 스냅샷과 사용자 편집 여부를 저장한다. `MealEntry` 삭제 시 연결된 `FoodEntry`도 함께 삭제된다.

## 다음 단계

- 카메라 입력
- `PhotosPicker` 사진 선택
- 분석 전 이미지 전처리

## 아직 미구현

- Gemini
- Firebase
- 식약처 API
- HealthKit
- iCloud

## Local setup

1. Copy `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig`.
2. Keep API keys empty. No external API client exists yet.
3. Open `FoodLens.xcodeproj` and run the `FoodLens` scheme.

`Secrets.xcconfig` is ignored by Git. Never add a production API key to the app binary.
