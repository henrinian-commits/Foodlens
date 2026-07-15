enum GeminiAnalysisPrompt {
    static let text = """
    한국 음식 사진에서 실제로 보이는 음식만 JSON schema로 식별하라.

    규칙:
    - 구분 가능한 음식은 별도 foods 항목으로 만든다.
    - foods는 최대 8개다.
    - searchTermsKo는 최대 2개, cookingMethods는 최대 1개, majorIngredients는 최대 3개다.
    - questions는 음식마다 최대 1개, warnings는 전체 최대 3개다. 모든 문구는 짧게 쓴다.
    - 비빔밥처럼 물리적으로 분리하기 어려운 혼합 음식은 하나로 본다.
    - 음식명과 검색어는 한국어를 우선한다.
    - 보이는 근거가 있는 조리 방식과 주요 재료만 기록한다. 숨은 재료를 단정하지 않는다.
    - 고형식은 g, 음료와 국물 중심 음식은 ml를 사용한다.
    - portion에 estimated, min, max, unit, count를 제공한다.
    - 불확실하면 범위를 넓히고 requiresConfirmation=true로 설정하며 짧은 확인 질문을 넣는다.
    - position은 전체 이미지 기준 0부터 1 사이 bounding box다.
    - 칼로리, 탄수화물, 단백질, 지방 등 영양정보를 생성하지 않는다.
    - 사진 품질이 낮거나 음식 사진이 아니면 isAnalyzable=false, foodCount=0, foods=[]로 반환한다.
    - 이때 failureReason은 not_food, too_blurry, too_dark, occluded, unknown 중 하나다.
    - 분석 가능하면 failureReason은 빈 문자열이다.
    - schemaVersion은 "1"이다.
    - JSON 외 설명문, Markdown, 코드 블록을 반환하지 않는다.
    """
}
