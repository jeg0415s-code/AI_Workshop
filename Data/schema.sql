-- =====================================================================
-- 천식 날씨 알림 앱 DB 스키마 (SQLite 기준, PostgreSQL 호환 위주로 작성)
-- 시드 데이터: 같은 폴더의 *.json 파일
-- 원칙: 앱은 약을 "추천"하지 않는다. 사용자가 등록한 처방약(user_medications)
--       기준으로만 "챙기세요" 알림을 보낸다.
-- =====================================================================

PRAGMA foreign_keys = ON;

-- ---------------------------------------------------------------------
-- 1. 참조 데이터 (시드: severity_levels.json, action_zones.json)
-- ---------------------------------------------------------------------

-- 환자 심각도 단계 (GINA 2024 Step 1~5 단순화)
CREATE TABLE severity_levels (
    level               INTEGER PRIMARY KEY CHECK (level BETWEEN 1 AND 5),
    code                TEXT    NOT NULL UNIQUE,      -- mild_intermittent ...
    name_ko             TEXT    NOT NULL,
    gina_step           INTEGER NOT NULL,
    alert_group         TEXT    NOT NULL CHECK (alert_group IN ('low', 'mid', 'high')),
    symptom_description TEXT    NOT NULL,
    controller_summary  TEXT,
    reliever_summary    TEXT
);

-- 급성 악화 행동 구간 (그린/옐로/레드)
CREATE TABLE action_zones (
    code            TEXT    PRIMARY KEY CHECK (code IN ('green', 'yellow', 'red')),
    name_ko         TEXT    NOT NULL,
    pef_min_pct     INTEGER,                          -- 최대호기유속 개인 최고치 대비 %
    pef_max_pct     INTEGER,
    signs           TEXT    NOT NULL,                 -- JSON 배열 문자열
    action          TEXT    NOT NULL,
    call_emergency  INTEGER NOT NULL DEFAULT 0 CHECK (call_emergency IN (0, 1))
);

-- ---------------------------------------------------------------------
-- 2. 약 (시드: medications.json)
-- ---------------------------------------------------------------------

CREATE TABLE medication_categories (
    code            TEXT    PRIMARY KEY,              -- saba, ics_formoterol ...
    name_ko         TEXT    NOT NULL,
    role            TEXT    NOT NULL CHECK (role IN ('reliever', 'controller', 'reliever_controller', 'rescue', 'add_on', 'comorbidity')),
    description     TEXT    NOT NULL,
    form            TEXT    NOT NULL CHECK (form IN ('mdi', 'dpi', 'soft_mist', 'oral', 'injection', 'nasal_spray', 'mixed')),
    carry_policy    TEXT    NOT NULL CHECK (carry_policy IN ('always', 'if_prescribed', 'risk_day', 'home_only', 'clinic')),
    reminder_type   TEXT    NOT NULL CHECK (reminder_type IN ('carry', 'dose_schedule', 'appointment', 'none'))
);

-- 대표 성분/제품 예시 (사용자 처방 등록 시 선택지로 사용)
CREATE TABLE medications (
    id              TEXT    PRIMARY KEY,
    category_code   TEXT    NOT NULL REFERENCES medication_categories(code),
    ingredient_ko   TEXT    NOT NULL,
    ingredient_en   TEXT    NOT NULL,
    brand_examples  TEXT                              -- JSON 배열 문자열
);

-- 심각도 단계별 일반적인 약 구성 (정보 제공용, 추천 로직에 쓰지 말 것)
CREATE TABLE severity_medication_categories (
    severity_level  INTEGER NOT NULL REFERENCES severity_levels(level),
    category_code   TEXT    NOT NULL REFERENCES medication_categories(code),
    usage           TEXT    NOT NULL CHECK (usage IN ('controller', 'reliever', 'add_on', 'rescue')),
    PRIMARY KEY (severity_level, category_code, usage)
);

-- ---------------------------------------------------------------------
-- 3. 날씨 조건 · 규칙 (시드: weather_rules.json)
-- ---------------------------------------------------------------------

CREATE TABLE weather_conditions (
    code            TEXT    PRIMARY KEY,              -- cold, pm25, pollen ...
    name_ko         TEXT    NOT NULL,
    effect          TEXT    NOT NULL,                 -- 천식에 미치는 영향
    season_note     TEXT,
    data_source     TEXT    NOT NULL                  -- KMA, AIRKOREA, KMA_LIVING_INDEX
);

-- 측정값 → 위험도 판정 규칙
CREATE TABLE weather_rules (
    id              TEXT    PRIMARY KEY,
    condition_code  TEXT    NOT NULL REFERENCES weather_conditions(code),
    metric          TEXT    NOT NULL,                 -- temp_min_c, pm25_ugm3, pollen_index ...
    operator        TEXT    NOT NULL CHECK (operator IN ('<=', '<', '>=', '>', '==', 'between')),
    value_min       REAL,
    value_max       REAL,
    value_text      TEXT,                             -- 범주형 값 (예: 'high', 'warning')
    risk_level      TEXT    NOT NULL CHECK (risk_level IN ('moderate', 'high')),
    label_ko        TEXT    NOT NULL
);

-- ---------------------------------------------------------------------
-- 4. 챙길 물품 (시드: items.json)
-- ---------------------------------------------------------------------

CREATE TABLE items (
    id              TEXT    PRIMARY KEY,
    name_ko         TEXT    NOT NULL,
    purpose         TEXT    NOT NULL,
    always_carry    INTEGER NOT NULL DEFAULT 0 CHECK (always_carry IN (0, 1)),
    min_severity    INTEGER NOT NULL DEFAULT 1 REFERENCES severity_levels(level),
    -- 특정 사용자 속성이 있을 때만 노출 (NULL이면 조건 없음)
    requires_flag   TEXT    CHECK (requires_flag IN ('allergic_rhinitis', 'anaphylaxis_history', 'ocs_in_action_plan', 'child', 'elderly')),
    -- 특정 처방약 카테고리와 연결 (예: 완화제 흡입기 → saba / ics_formoterol)
    linked_med_categories TEXT,                       -- JSON 배열 문자열
    min_risk_level  TEXT    NOT NULL DEFAULT 'moderate' CHECK (min_risk_level IN ('any', 'moderate', 'high'))
);

-- 물품 ↔ 날씨 조건 (N:M). condition_code = 'any' 는 모든 위험일
CREATE TABLE item_conditions (
    item_id         TEXT    NOT NULL REFERENCES items(id),
    condition_code  TEXT    NOT NULL,                 -- weather_conditions.code 또는 'any' / 'long_outing'
    PRIMARY KEY (item_id, condition_code)
);

-- ---------------------------------------------------------------------
-- 5. 알림 매트릭스 (시드: alert_matrix.json)
-- ---------------------------------------------------------------------

CREATE TABLE alert_matrix (
    id              TEXT    PRIMARY KEY,
    alert_group     TEXT    NOT NULL CHECK (alert_group IN ('low', 'mid', 'high')),   -- severity_levels.alert_group
    risk_level      TEXT    NOT NULL CHECK (risk_level IN ('low', 'moderate', 'high')),
    send_alert      INTEGER NOT NULL CHECK (send_alert IN (0, 1)),
    advice_ko       TEXT,
    notify_guardian INTEGER NOT NULL DEFAULT 0 CHECK (notify_guardian IN (0, 1)),
    prompt_pef      INTEGER NOT NULL DEFAULT 0 CHECK (prompt_pef IN (0, 1)),
    UNIQUE (alert_group, risk_level)
);

CREATE TABLE alert_matrix_items (
    matrix_id       TEXT    NOT NULL REFERENCES alert_matrix(id),
    item_id         TEXT    NOT NULL REFERENCES items(id),
    PRIMARY KEY (matrix_id, item_id)
);

-- 알림 발송 시점 템플릿
CREATE TABLE alert_schedules (
    code            TEXT    PRIMARY KEY,              -- eve_before, morning, realtime, dose, weekly
    name_ko         TEXT    NOT NULL,
    trigger_type    TEXT    NOT NULL CHECK (trigger_type IN ('cron', 'event')),
    cron            TEXT,                             -- 예: '0 21 * * *'
    event           TEXT,                             -- 예: 'weather_warning_issued'
    template_ko     TEXT    NOT NULL
);

-- ---------------------------------------------------------------------
-- 6. 사용자 데이터
-- ---------------------------------------------------------------------

CREATE TABLE users (
    id                  TEXT    PRIMARY KEY,
    nickname            TEXT,
    birth_year          INTEGER,
    severity_level      INTEGER NOT NULL REFERENCES severity_levels(level),
    personal_best_pef   INTEGER,                      -- L/min
    region_code         TEXT    NOT NULL,             -- 행정구역 코드 (날씨/대기 조회용)
    grid_nx             INTEGER,                      -- 기상청 격자 X
    grid_ny             INTEGER,                      -- 기상청 격자 Y
    air_station_name    TEXT,                         -- 에어코리아 측정소명
    guardian_contact    TEXT,
    timezone            TEXT    NOT NULL DEFAULT 'Asia/Seoul',
    created_at          TEXT    NOT NULL DEFAULT (datetime('now')),
    updated_at          TEXT    NOT NULL DEFAULT (datetime('now'))
);

-- 사용자 속성 플래그 (알레르기 비염 동반, 아나필락시스 병력 등)
CREATE TABLE user_flags (
    user_id         TEXT    NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    flag            TEXT    NOT NULL CHECK (flag IN ('allergic_rhinitis', 'anaphylaxis_history', 'ocs_in_action_plan', 'child', 'elderly')),
    PRIMARY KEY (user_id, flag)
);

-- 사용자가 직접 등록한 처방약
CREATE TABLE user_medications (
    id              TEXT    PRIMARY KEY,
    user_id         TEXT    NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    medication_id   TEXT    REFERENCES medications(id),           -- 목록에서 선택 시
    category_code   TEXT    NOT NULL REFERENCES medication_categories(code),
    custom_name     TEXT,                                          -- 목록에 없을 때 직접 입력
    dose_text       TEXT,                                          -- 처방 용법 그대로 기록 (앱이 해석/변경하지 않음)
    dose_times      TEXT,                                          -- JSON 배열 '["08:00","20:00"]'
    remaining_doses INTEGER,                                       -- 흡입기 잔량
    expires_on      TEXT,                                          -- 유효기간 (YYYY-MM-DD)
    active          INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0, 1)),
    created_at      TEXT    NOT NULL DEFAULT (datetime('now'))
);

-- 사용자가 끄거나 추가한 물품
CREATE TABLE user_item_overrides (
    user_id         TEXT    NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    item_id         TEXT    NOT NULL REFERENCES items(id),
    mode            TEXT    NOT NULL CHECK (mode IN ('always', 'never')),
    PRIMARY KEY (user_id, item_id)
);

-- 사용자별 알림 시간 설정
CREATE TABLE user_alert_settings (
    user_id         TEXT    NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    schedule_code   TEXT    NOT NULL REFERENCES alert_schedules(code),
    enabled         INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0, 1)),
    custom_time     TEXT,                                          -- 'HH:MM' (cron 기본값 덮어쓰기)
    PRIMARY KEY (user_id, schedule_code)
);

-- ---------------------------------------------------------------------
-- 7. 수집 · 이력 데이터
-- ---------------------------------------------------------------------

-- 날씨/대기 예보 캐시 (지역·날짜별)
CREATE TABLE weather_forecasts (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    region_code     TEXT    NOT NULL,
    forecast_date   TEXT    NOT NULL,                 -- YYYY-MM-DD
    temp_min_c      REAL,
    temp_max_c      REAL,
    feels_like_min_c REAL,
    humidity_min_pct REAL,
    humidity_max_pct REAL,
    pm25_ugm3       REAL,
    pm10_ugm3       REAL,
    ozone_ppm       REAL,
    pollen_index    TEXT    CHECK (pollen_index IN ('low', 'normal', 'high', 'very_high')),
    yellow_dust     INTEGER NOT NULL DEFAULT 0 CHECK (yellow_dust IN (0, 1)),
    thunderstorm    INTEGER NOT NULL DEFAULT 0 CHECK (thunderstorm IN (0, 1)),
    warnings        TEXT,                             -- JSON 배열 (한파특보 등)
    fetched_at      TEXT    NOT NULL DEFAULT (datetime('now')),
    UNIQUE (region_code, forecast_date)
);

-- 사용자별 일일 위험도 판정 결과
CREATE TABLE daily_risk_assessments (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id         TEXT    NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    forecast_id     INTEGER NOT NULL REFERENCES weather_forecasts(id),
    risk_level      TEXT    NOT NULL CHECK (risk_level IN ('low', 'moderate', 'high')),
    matched_rules   TEXT    NOT NULL,                 -- JSON 배열 (weather_rules.id)
    checklist       TEXT    NOT NULL,                 -- JSON 배열 (items.id + 처방약 id)
    created_at      TEXT    NOT NULL DEFAULT (datetime('now')),
    UNIQUE (user_id, forecast_id)
);

-- 발송된 알림 로그
CREATE TABLE alerts (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id         TEXT    NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    assessment_id   INTEGER REFERENCES daily_risk_assessments(id),
    schedule_code   TEXT    NOT NULL REFERENCES alert_schedules(code),
    title           TEXT    NOT NULL,
    body            TEXT    NOT NULL,
    sent_at         TEXT    NOT NULL DEFAULT (datetime('now')),
    opened_at       TEXT,
    checklist_done  INTEGER NOT NULL DEFAULT 0 CHECK (checklist_done IN (0, 1))
);

-- 최대호기유속 · 증상 기록
CREATE TABLE symptom_logs (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id         TEXT    NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    logged_at       TEXT    NOT NULL DEFAULT (datetime('now')),
    pef_lpm         INTEGER,
    spo2_pct        INTEGER,
    zone_code       TEXT    REFERENCES action_zones(code),
    symptoms        TEXT,                             -- JSON 배열 (cough, wheeze, night_waking ...)
    reliever_uses   INTEGER NOT NULL DEFAULT 0,
    note            TEXT
);

-- 조절제 복용 체크
CREATE TABLE dose_logs (
    id                  INTEGER PRIMARY KEY AUTOINCREMENT,
    user_medication_id  TEXT    NOT NULL REFERENCES user_medications(id) ON DELETE CASCADE,
    scheduled_at        TEXT    NOT NULL,
    taken_at            TEXT,
    status              TEXT    NOT NULL CHECK (status IN ('taken', 'skipped', 'missed'))
);

-- ---------------------------------------------------------------------
-- 인덱스
-- ---------------------------------------------------------------------
CREATE INDEX idx_user_meds_user        ON user_medications(user_id, active);
CREATE INDEX idx_forecast_region_date  ON weather_forecasts(region_code, forecast_date);
CREATE INDEX idx_assess_user           ON daily_risk_assessments(user_id, created_at);
CREATE INDEX idx_alerts_user           ON alerts(user_id, sent_at);
CREATE INDEX idx_symptom_user          ON symptom_logs(user_id, logged_at);
CREATE INDEX idx_weather_rules_cond    ON weather_rules(condition_code);
