# FoodLens Project Status

## 완료 단계

- 0단계: Xcode 프로젝트와 디자인 시스템
- 1단계: Today, History, Statistics, Settings 4탭 UI
- 2단계: SwiftData `SchemaV1` 저장 계층
- 3단계: 온보딩과 영양 목표 계산
- 4단계: 기록 생성·편집·삭제, 여러 음식이 포함된 식사
- 5단계: 카메라, 사진 선택, 확인, 비동기 전처리
- 6단계: Mock 분석, 후보 검토·편집, 다중 음식 저장
- 7단계: Gemini fast/accurate 음식 식별, 부분 성공과 후보별 검증
- 8A단계: Seed와 식약처 영양 검색, 일반화 후보 매칭·선택, 중량 환산, snapshot 저장

## 8A 설계

- Gemini는 음식 식별과 예상 중량만 담당한다. 영양값을 생성하지 않는다.
- `CompositeNutritionRepository`는 Seed 명확한 일치 후 식약처를 검색한다.
- `MFDSNutritionRepository`는 공식 GET 계약과 실제 JSON array 응답을 지원한다.
- Swagger의 중첩 `items.item` 형태도 호환 decode한다.
- `NutritionNormalizer`가 입력을 이름, canonical 이름, 핵심 음식, 수식어, 조리법, 재료, 분류, 제품, 단위가 있는 `NutritionSearchIntent`로 변환한다.
- 중앙 어휘는 작은 exact 동의어·상하위 head·조리법 규칙을 관리한다. 상하위·조리법·복합 관계는 자동 동의어 통합하지 않는다.
- 원본명, 공백 정규화명, 동의어, Gemini 검색어, 수식어 축약명, 핵심 fallback을 최대 8개 생성하고 정보 손실 등급을 보존한다.
- `MFDSNutritionRepository`가 여러 검색 결과를 식품 코드 또는 정규화 이름·기준량으로 중복 제거한다. 특정 검색 결과가 모두 비었을 때만 generic fallback을 실행한다.
- `NutritionMatcher`가 이름·동의어·핵심 음식·수식어·조리법·분류·재료·제품·단위 점수와 누락·충돌·검색 정보 손실 감점을 기록한다.
- 자동 선택은 낮은 모호성 exact, 중간 모호성의 완전한 요소 일치와 충분한 점수 차이로 분리한다. 포괄·제품·복합 음식과 generic fallback은 사용자 선택을 우선한다. UI 후보는 최대 5개다.
- `흰쌀밥`, `흰밥`, `쌀밥`, `백미밥`, `백미`, `밥`은 중앙 alias 사전의 흰쌀밥 군이다. 현미밥·잡곡밥·흑미밥·볶음밥은 별도다.
- `NutritionCalculator`가 명확한 동일 단위 기준량만 예상·최소·최대 중량으로 비례 환산한다.
- kcal는 정수, 탄수화물·단백질·지방은 소수점 1자리로 반올림한다.
- `PortionEstimate.count`는 이미 총 예상량에 반영된 의미라 다시 곱하지 않는다.
- 후보 선택·직접 입력 시 식사 합계가 즉시 갱신된다.
- 식약처 미검색·네트워크 실패는 Gemini 음식 후보를 보존한다.

## API 계약

- 데이터: 공공데이터포털 ID `15127578`, 식품의약품안전처 식품영양성분DB정보
- Endpoint: `getFoodNtrCpntDbInq02`
- 인증: `serviceKey`
- 페이지: `pageNo`, `numOfRows`
- 음식명 검색: `FOOD_NM_KR`
- JSON 지정: `type=json`
- 영양 기준: `SERVING_SIZE`
- 에너지·단백질·지방·탄수화물: `AMT_NUM1`, `AMT_NUM3`, `AMT_NUM4`, `AMT_NUM6`

DTO는 식품 코드·명칭·분류·DB 구분·대표명·업체·출처·기준량·1회 참고량·식품 중량·기준일을 보존한다. 숫자와 단위를 정규화하고 유효한 기준량과 4개 핵심 영양값이 없는 행은 제외한다. g/ml 불일치는 사용자 확인 상태다.

## 상태와 UI

- 자동 매칭: 계산된 영양, 사용한 식약처 음식명, 출처, 변경 행동
- 복수 후보: 식품명, 분류, 업체·출처, 기준량당 영양 표시와 사용자 선택
- 후보 없음: 이름·예상량 보존, 검색어 수정, 재검색, 직접 입력, 삭제
- 단위 불일치: g/ml 자동 변환 금지와 단위 확인 안내
- 원격 오류: Gemini 후보와 기존 입력 유지, 사용자 재검색 가능
- 취소: 선택 전 후보 상태 복원
- 음식 검토: `accepted`, `needsReview`, `invalid`
- 중량 검토: `accepted`, `needsReview`, `invalid`
- 영양 상태: `idle`, `searching`, `automaticMatch`, `selectedMatch`, `needsSelection`, `notFound`, `unitMismatch`, `configurationError`, `networkError`, `manual`
- 모든 검색 성공·빈 결과·오류·취소 경로에서 `searching` 종료
- 상단 요약은 음식명·중량·영양정보 검토 개수를 따로 표시

## 저장·캐시

- `SchemaV1` 변경 없음
- 확정 영양 snapshot과 기존 source ID/display 필드 사용
- 이미 저장된 기록 자동 변경 없음
- actor 메모리 캐시: 성공 24시간, 빈 결과 15분
- 인증·서버 오류는 캐시하지 않음
- 캐시 삭제 API 준비 완료

## 키와 배포 경계

- Debug: `MFDS_API_KEY_VALUE`를 `Secrets.xcconfig`에서 `MFDS_API_KEY` bundle key로 전달
- 키 없음: Seed와 직접 입력 유지, 원격 검색만 친화적 설정 오류
- Release: Gemini·식약처 직접 호출 없음, 키 빈 값
- 키, 전체 URL, 원본 응답은 로그 금지
- TestFlight 전 서버 프록시 또는 안전한 키 관리 필수 TODO

## 검증 상태

- 전체 자동 테스트: 213개 통과, live 계약 1개 기본 skip, 실패 0
- 공식 JSON fixture DTO 계약 통과
- 실제 비개인 식약처 검색 6개 계약 test 통과, decode·정규화·매칭 통과
- Debug test build 성공
- Debug/Release clean build 성공
- `SchemaV1` 변경 없음
- compiler warning 0

비문제 로그:

```text
Metadata extraction skipped. No AppIntents.framework dependency found.
```

## NutritionPipelineV2 병렬 개발

- production UI와 기존 nutrition pipeline에는 연결하지 않은 독립 코어다.
- 감사 결과 기존 경로는 분석 완료·후보 편집·선택 화면 재검색에서 후보별 Task를 만들며, 상태가 `FoodCandidate`와 Coordinator Task 사전에 분산돼 있었다. 검색 ID는 있지만 분석 generation과 편집 revision 검증이 없고 선택 취소가 이전 후보 사본을 복원해 stale 결과 경쟁 가능성이 있었다.
- V2는 `CandidateNutritionResolution`만 영양 상태를 소유하고 candidate ID, generation ID, revision이 모두 일치할 때만 결과를 적용한다.
- 단일 batch가 local miss만 remote로 보내며 remote 동시 실행은 최대 2개, 후보 deadline은 10초, batch deadline은 15초다. 성공·빈 결과·오류·timeout·취소는 모두 최종 상태를 반환한다.
- `LocalNutritionCatalog.v1.json`은 schema/data version과 공식 출처 ID를 가진 12개 golden record를 포함한다. 흰쌀밥·바나나·생달걀·삶은 달걀은 remote 호출 없이 해결된다.
- V2 Coordinator golden 통합 테스트 15개가 local/remote 혼합, 중복 요청 제거, 선택 강제, 단위 불일치, 빈 결과, 오류, timeout, 취소, stale generation/revision, 동시성 상한, 20회 반복에서 `resolving` 0개를 검증한다.
- 현재 단계에서는 `AnalysisResultView`, Gemini, 저장 모델과 production 동작을 변경하지 않는다.

## 다음 단계

- 실기기에서 실제 Gemini 음식 후보와 식약처 선택·저장 흐름 확인
- 앱 데이터 삭제에서 영양 검색 cache clear 연결
- TestFlight 전 서버 프록시와 안전한 키 관리

## 아직 구현하지 않음

- USDA, Firebase, 서버리스 프록시
- 바코드, OCR 제품명 인식
- 사진 영구 저장
- HealthKit, iCloud, LiDAR
- 기존 기록 일괄 재계산, `SchemaV2`
- TestFlight, App Store 배포
