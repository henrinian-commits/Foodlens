# FoodLens

FoodLens는 iOS 17+ SwiftUI 음식 기록 앱이다. 사진에서 음식을 식별하고, 식품의약품안전처 식품영양성분 DB를 근거로 예상 섭취량의 영양 snapshot을 저장한다.

## 현재 구현 상태

- SwiftData `SchemaV1` 로컬 저장과 여러 `FoodEntry`를 가진 `MealEntry`
- 온보딩, 영양 목표, Today, History, Statistics, Settings
- AVFoundation 카메라, `PhotosPicker`, 방향 정규화, 1024px JPEG 최적화, 메타데이터 제거
- Gemini 음식 식별, 중량 추정, 후보별 semantic validation과 부분 성공
- 기본 `gemini-3.1-flash-lite` fast 분석과 사용자 선택형 `gemini-3.5-flash` 정밀 분석
- Production `NutritionPipelineV2` 기반 local catalog, 식약처, 사용자 선택·직접 입력 영양 흐름
- 구조화 검색 의도, 다중 식약처 검색, 위험도별 후보 자동 선택
- 후보 변경, 검색어·기본 음식 재검색, 직접 영양 입력

`SchemaV1`은 8A에서도 변경하지 않았다. 원본·전처리 사진은 영구 저장하지 않는다. 저장된 과거 영양 snapshot도 자동 재계산하지 않는다.

## 책임 경계

Gemini는 음식명, 검색어, 분류, 조리 방식, 예상 중량 범위, 위치, 신뢰도만 반환한다. Gemini 응답에는 kcal와 탄수화물·단백질·지방 필드가 없다.

영양 흐름:

1. `AnalysisCoordinator`의 Production V2 adapter가 분석마다 generation과 initial batch를 만들고, 각 후보의 search revision·portion revision·attempt를 독립적으로 관리한다.
2. `LocalNutritionCatalog.v1.json`의 명확한 canonical/alias 일치는 즉시 적용한다.
3. local miss만 `MFDSRemoteNutritionProviderV2`와 `MFDSNutritionRepository`를 통해 식약처 DB에서 검색한다.
4. `NutritionNormalizer`가 이름, 핵심 음식, 수식어, 조리법, 재료, 분류, 제품 토큰을 `NutritionSearchIntent`로 만든다.
5. 식품 코드 또는 정규화 이름·기준량이 같은 결과를 합치고 최대 5개 후보를 점수화한다.
6. 표준 단일 음식은 명확한 exact 결과를 자동 적용한다. 포괄·제품·복합·수식어 손실 결과는 사용자가 선택한다.
7. 후보 없음, 단위 불일치, timeout, 설정·네트워크·resource 오류에서도 Gemini 음식명과 중량을 유지하고 재검색·직접 입력을 제공한다.
8. `NutritionCalculator`가 local과 remote의 동일 단위 기준량을 예상 중량에 비례 환산한다. 중량만 편집하면 search attempt를 유지한다. 확정 basis는 즉시 재계산하고 검색 중 결과는 최신 중량으로 계산하므로 remote를 호출하지 않는다.
9. 음식명·조리법·단위·재검색은 해당 후보 attempt만 교체한다. 후보 선택·직접 입력·삭제도 다른 후보의 initial batch와 waiter를 취소하지 않는다.
10. initial batch 결과는 generation, candidate UUID, search revision과 candidate attempt가 모두 일치하는 후보에만 적용한다. 정밀 재분석·다른 사진·새 Gemini 결과·화면 취소만 generation 전체를 무효화한다.
11. View와 음식 카드는 영양 검색 Task를 만들지 않고 상태 표시와 사용자 action 전달만 담당한다.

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

자동 local/remote 결과는 override false, 사용자가 고른 공식 후보와 직접 입력은 override true로 저장한다. 미확정 V2 상태는 저장할 수 없으며 0 kcal placeholder를 실제 영양 snapshot으로 저장하지 않는다.

이미 저장된 기록은 API 데이터 변경이나 새 검색으로 자동 변경되지 않는다.

## 캐시·오류·로그

- actor 메모리 캐시: 성공 24시간, 빈 결과 15분
- 인증·4xx·decode 오류는 자동 재시도하지 않음
- 오프라인·timeout·5xx만 1회 재시도
- API 키 없음, 인증, 요청 제한, 4xx, 5xx, decode, 빈 결과, 기준량·단위 문제 구분
- 로그: 축약 generation/run/candidate ID, revision, local hit/miss, remote 시작·종료와 coalescing, final state, registry/pending/tombstone 수, 처리 시간
- 금지: API 키, 전체 URL, 원본 응답, 사용자 사진, Base64, 전체 식단

## 테스트

일반 suite는 실제 Gemini·식약처 API를 호출하지 않는다. `URLProtocol`/transport stub과 공식 응답 fixture로 DTO, 구조화 검색 의도, 다중 검색·중복 제거, 음식 유형별 매칭, 환산, 상태 종료, 저장 snapshot을 검증한다. Production adapter 회귀는 여러 후보가 동시에 resolving인 상태에서 한 후보의 편집·선택·manual·삭제가 다른 후보의 Task나 결과를 취소하지 않는지 검증한다.

`MFDSManualContractTests`는 Xcode scheme에 `FOODLENS_RUN_MFDS_CONTRACT=1` 환경 변수를 직접 설정했을 때만 비개인 검색어로 실행한다. 출력은 후보 수, 상위 후보, 기준량·영양 존재 여부만 포함한다.

## 미구현

- USDA API
- Firebase와 서버리스 프록시
- 식품 바코드와 OCR 제품명 인식
- 사진 영구 저장
- HealthKit, iCloud, LiDAR
- 기존 기록 일괄 재계산과 `SchemaV2`
- TestFlight와 App Store 배포
