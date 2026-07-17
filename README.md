# FoodLens

FoodLens는 iOS 17+ SwiftUI 음식 기록 앱이다. 사진에서 음식을 식별하고, 식품의약품안전처 식품영양성분 DB를 근거로 예상 섭취량의 영양 snapshot을 저장한다.

## 현재 구현 상태

- SwiftData `SchemaV1` 로컬 저장과 여러 `FoodEntry`를 가진 `MealEntry`
- 온보딩, 영양 목표, Today, History, Statistics, Settings
- AVFoundation 카메라, `PhotosPicker`, 방향 정규화, 1024px JPEG 최적화, 메타데이터 제거
- Gemini 음식 식별, 중량 추정, 후보별 semantic validation과 부분 성공
- 기본 `gemini-3.1-flash-lite` fast 분석과 사용자 선택형 `gemini-3.5-flash` 정밀 분석
- Seed, 식약처, 직접 입력 순서의 영양 검색·선택·환산
- 구조화 검색 의도, 다중 식약처 검색, 위험도별 후보 자동 선택
- 후보 변경, 검색어·기본 음식 재검색, 직접 영양 입력

`SchemaV1`은 8A에서도 변경하지 않았다. 원본·전처리 사진은 영구 저장하지 않는다. 저장된 과거 영양 snapshot도 자동 재계산하지 않는다.

## 책임 경계

Gemini는 음식명, 검색어, 분류, 조리 방식, 예상 중량 범위, 위치, 신뢰도만 반환한다. Gemini 응답에는 kcal와 탄수화물·단백질·지방 필드가 없다.

영양 흐름:

1. `SeedNutritionRepository`가 명확한 로컬 일치만 즉시 적용한다.
2. 미일치 시 `MFDSNutritionRepository`가 식약처 DB를 검색한다.
3. `NutritionNormalizer`가 이름, 핵심 음식, 수식어, 조리법, 재료, 분류, 제품 토큰을 `NutritionSearchIntent`로 만든다.
4. 원본명, 공백 정규화명, 동의어, Gemini 검색어, 수식어 축약명, 핵심 음식명을 정보 손실 등급과 함께 검색한다.
5. 식품 코드 또는 정규화 이름·기준량이 같은 결과를 합치고 최대 5개 후보를 점수화한다.
6. 이름·동의어·핵심 음식·수식어·조리법·분류·재료·제품·단위 점수와 충돌 감점을 함께 계산한다.
7. 표준 단일 음식은 명확한 exact 결과를 자동 적용한다. 조리·수식 음식은 모든 핵심 요소와 충분한 점수 차이가 필요하다.
8. 포괄 음식, 제품군, 복합·토핑 음식, generic fallback 후보는 사용자 선택을 우선한다.
9. 후보가 없거나 단위가 다르면 음식 인식 결과를 유지하고 재검색·직접 입력을 제공한다.
10. `NutritionCalculator`가 식약처 기준량을 Gemini 예상 중량에 비례 환산한다.

중앙 어휘 계층은 작은 exact 동의어, 음식 상하위 head, 조리법 규칙만 관리한다. 상하위·조리법·복합 음식은 동의어처럼 합치지 않는다. 식약처 미매칭이나 네트워크 실패는 음식 인식 결과를 지우지 않는다.

## 식약처 API

공식 데이터는 [공공데이터포털 식품영양성분DB정보, 데이터 ID 15127578](https://www.data.go.kr/data/15127578/openapi.do)를 사용한다.

- Endpoint: `GET https://apis.data.go.kr/1471000/FoodNtrCpntDbInfo02/getFoodNtrCpntDbInq02`
- 인증: `serviceKey` query parameter
- 검색: `FOOD_NM_KR`, `pageNo`, `numOfRows`, `type=json`
- 주요 DTO: `FOOD_CD`, `FOOD_NM_KR`, `DB_GRP_NM`, `DB_CLASS_NM`, `FOOD_CAT*_NM`, `FOOD_REF_NM`, `SERVING_SIZE`, `AMT_NUM1`, `AMT_NUM3`, `AMT_NUM4`, `AMT_NUM6`, `MAKER_NM`, `SUB_REF_NAME`, `RESEARCH_YMD`, `UPDATE_DATE`

숫자 문자열과 단위를 정규화하고 `-`, `N/A`, `미량`, null, 음수, NaN, infinity를 거부한다. 기준량이 명확하지 않거나 0이면 자동 적용하지 않는다. g와 ml는 밀도 없이 변환하지 않는다.

## Gemini 요청 정책

- fast: `gemini-3.1-flash-lite`, `thinkingLevel=minimal`, request 45초, resource 60초, 최대 1536 tokens
- accurate: `gemini-3.5-flash`, `thinkingLevel=low`, request 75초, resource 90초, 최대 2048 tokens
- fast가 실패해도 accurate를 자동 호출하지 않음
- 1024px, 목표 600~800KB, hard limit 1,000,000 bytes
- JSON MIME type, response schema, Gemini 3 media resolution 사용

Preview와 XCTest는 Mock 또는 주입한 stub을 사용한다. Release는 직접 Gemini와 식약처 API 호출을 막고 Seed·직접 입력만 유지한다.

## Debug API 키

1. `Config/Secrets.example.xcconfig`를 `Config/Secrets.xcconfig`로 복사한다.
2. 로컬 파일에 개인 테스트 키를 넣는다.

```xcconfig
GEMINI_API_KEY_VALUE = placeholder
MFDS_API_KEY_VALUE = placeholder
```

3. Debug 구성으로 `FoodLens` scheme을 실행한다.

`Secrets.xcconfig`는 Git에서 제외된다. Debug `Info.plist`의 `GEMINI_API_KEY`, `MFDS_API_KEY`로 전달된다. 키가 없으면 앱은 충돌하지 않는다. Seed 검색과 직접 입력은 계속 가능하다.

xcconfig와 앱 bundle은 키 보호 수단이 아니다. 개인 Debug 테스트 전용이다. Release에는 빈 값만 들어간다.

TODO: TestFlight 전 Gemini와 식약처 키를 앱에서 제거하고 서버 프록시 또는 안전한 키 관리로 전환한다.

## 영양 snapshot과 출처

사용자가 확정한 kcal와 탄수화물·단백질·지방만 `FoodEntry`에 snapshot으로 저장한다. 식약처 식품 코드, 출처명, 기준량도 기존 `sourceReferenceID`, `sourceDisplayName`에 보존한다. 분석 결과 카드에는 사용한 음식명과 출처를 표시하고 `영양정보 변경`을 제공한다.

이미 저장된 기록은 API 데이터 변경이나 새 검색으로 자동 변경되지 않는다.

## 캐시·오류·로그

- actor 메모리 캐시: 성공 24시간, 빈 결과 15분
- 인증·4xx·decode 오류는 자동 재시도하지 않음
- 오프라인·timeout·5xx만 1회 재시도
- API 키 없음, 인증, 요청 제한, 4xx, 5xx, decode, 빈 결과, 기준량·단위 문제 구분
- 로그: request ID, 검색어 길이, HTTP 상태, 결과 수, cache hit, 처리 시간, 후보 점수 구성, 자동 선택 이유, UI 상태
- 금지: API 키, 전체 URL, 원본 응답, 사용자 사진, Base64, 전체 식단

## 테스트

일반 suite는 실제 Gemini·식약처 API를 호출하지 않는다. `URLProtocol`/transport stub과 공식 응답 fixture로 DTO, 구조화 검색 의도, 다중 검색·중복 제거, 음식 유형별 매칭, 환산, 상태 종료, 저장 snapshot을 검증한다.

`MFDSManualContractTests`는 Xcode scheme에 `FOODLENS_RUN_MFDS_CONTRACT=1` 환경 변수를 직접 설정했을 때만 비개인 검색어로 실행한다. 출력은 후보 수, 상위 후보, 기준량·영양 존재 여부만 포함한다.

## 미구현

- USDA API
- Firebase와 서버리스 프록시
- 식품 바코드와 OCR 제품명 인식
- 사진 영구 저장
- HealthKit, iCloud, LiDAR
- 기존 기록 일괄 재계산과 `SchemaV2`
- TestFlight와 App Store 배포
