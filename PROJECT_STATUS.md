# FoodLens Project Status

## 완료 단계

- 0단계: Xcode 프로젝트와 디자인 시스템
- 1단계: Today, History, Statistics, Settings 기본 4탭 UI
- 2단계: SwiftData `SchemaV1` 저장 계층
- 3단계: 온보딩과 영양 목표 계산
- 4단계: Today, History, 직접 음식 추가, 편집, 삭제
- `MealEntry`와 `FoodEntry` 계층에 맞춘 식사 편집 UX

## 주요 설계 결정

- 앱은 iOS 17+와 SwiftUI를 기준으로 한다.
- 로컬 영속성은 SwiftData `SchemaV1`을 사용한다.
- `SchemaV1`에는 `UserProfile`, `NutritionGoal`, `MealEntry`, `FoodEntry`, `AppSettings`가 포함된다.
- `MealEntry`는 식사 단위 정보와 여러 `FoodEntry`의 관계를 관리한다.
- 하나의 `MealEntry`에 여러 `FoodEntry`를 저장할 수 있다.
- 식사 영양 합계는 각 `FoodEntry`의 저장된 영양 스냅샷 합계다.
- `MealEntry` 삭제 시 연결된 `FoodEntry`는 cascade 삭제된다.
- 마지막 `FoodEntry` 삭제 시 빈 `MealEntry`도 삭제한다.
- 비즈니스 로직과 저장 처리는 View 밖의 도메인, ViewModel, Repository 계층에 둔다.

## 검증 상태

- 전체 테스트: 40/40 통과
- clean build: 성공
- 컴파일 오류: 0

## 알려진 비문제 로그

```text
Metadata extraction skipped. No AppIntents.framework dependency found.
```

AppIntents를 사용하지 않아서 발생하는 skip 로그다. 기능 구현 대상으로 취급하지 않는다.

## 미구현 기능

- 카메라 촬영
- `PhotosPicker` 사진 선택
- 이미지 전처리
- Gemini 연동
- Firebase 연동
- 식약처 API 연동
- HealthKit 연동
- iCloud 동기화

## 다음 단계

카메라와 `PhotosPicker` 입력을 추가하고, 선택한 이미지를 후속 분석에 전달하기 전 전처리하는 흐름을 구현한다. Gemini, Firebase, 식약처 API는 이 단계에 포함하지 않는다.
