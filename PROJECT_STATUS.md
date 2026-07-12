# FoodLens Project Status

## 완료 단계

- 0단계: Xcode 프로젝트와 디자인 시스템
- 1단계: Today, History, Statistics, Settings 기본 4탭 UI
- 2단계: SwiftData `SchemaV1` 저장 계층
- 3단계: 온보딩과 영양 목표 계산
- 4단계: Today, History, 직접 음식 추가, 편집, 삭제
- 5단계: 카메라 촬영, 사진 보관함 선택, 이미지 확인과 전처리
- 6단계: Mock 음식 분석, 후보 검토·편집, 다중 음식 식사 저장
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
- AVFoundation 세션은 `CameraSessionController`의 전용 serial queue에서 관리한다.
- 사진 선택은 전체 보관함 권한이 필요 없는 `PhotosPicker`를 사용한다.
- 촬영 도움말의 “다시 보지 않기”는 SwiftData가 아닌 `UserDefaults`에 저장한다.
- 원본과 전처리 사진은 영구 저장하거나 SwiftData 모델에 연결하지 않는다.
- `SchemaV1`은 5단계에서 변경하지 않았다.
- 분석 모델은 SwiftData와 분리된 일시적 값 타입이며 `FoodImageAnalyzer` 프로토콜로 Mock과 실제 구현 경계를 둔다.
- 하나의 분석 결과는 `MealEntry` 하나로 저장하고 후보마다 `FoodEntry` 하나를 생성한다.
- 기존 식사 선택 시 MealEntry를 추가하지 않고 여러 FoodEntry를 한 번에 추가한다.
- 분석 사진과 `PreparedImage`는 저장하지 않고 저장 완료·취소 시 메모리에서 정리한다.
- `SchemaV1`은 6단계에서도 변경하지 않았다.

## Mock 분석

- 기본 시나리오는 흰밥, 계란말이, 김치 후보를 반환한다.
- 여러 음식, 음식 1개, 부분 성공, 분석 불가, 오류, 느린 응답, 취소 시나리오를 지원한다.
- 현재 결과는 사진 내용을 실제 인식한 값이 아니다.
- Gemini, 식약처, USDA, Firebase 요청은 없다.
- 후보 수정 시 중량 변화에 따라 영양값을 자동 비례 계산하지 않는다.

## 이미지 전처리

- 입력 방향을 실제 픽셀 방향으로 정규화한다.
- 종횡비를 유지하며 긴 변을 최대 1600px로 제한한다.
- JPEG 품질을 0.86부터 0.55까지 단계적으로 낮춰 2,000,000바이트 이하를 목표로 한다.
- GPS, 원본 EXIF 사용자 정보, TIFF 메타데이터를 전달하지 않는다.
- 결과는 JPEG 데이터, 픽셀 크기, 바이트 수, MIME type, 전처리 버전을 가진 `PreparedImage`다.

## 검증 상태

- 전체 테스트: 72/72 통과
- clean build: 성공
- 컴파일 오류: 0

## 알려진 비문제 로그

```text
Metadata extraction skipped. No AppIntents.framework dependency found.
```

AppIntents를 사용하지 않아서 발생하는 skip 로그다. 기능 구현 대상으로 취급하지 않는다.

## 미구현 기능

- Gemini 연동
- 음식 인식과 영양정보 계산
- Firebase 연동
- 식약처 API 연동
- 음식 사진 영구 저장
- LiDAR와 다중 각도 촬영
- 바코드
- HealthKit 연동
- iCloud 동기화

## 다음 단계

`FoodImageAnalyzer`의 실제 Gemini 구현과 안전한 서버 경계를 설계한다. 현재 2MB 압축은 목표값이므로 전송 단계에서 2MB hard limit 또는 추가 리사이즈를 적용하는 작업이 후속 TODO다.

## 기기 확인 범위

- iPhone 17 시뮬레이터에서 `PhotosPicker`, 전처리, 카메라 미지원 상태를 확인한다.
- 실제 카메라 preview, 촬영, 권한 흐름은 iPhone 17 실기기에서 추가 확인이 필요하다.
