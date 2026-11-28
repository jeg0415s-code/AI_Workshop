"""천식 날씨 알림 엔진.

예보(forecast) + 사용자 정보 → 하루 위험도 + 챙길 물품 체크리스트 + 알림 문구.

- 규칙 데이터는 ../Data/*.json 에서 읽는다 (코드에 기준값을 하드코딩하지 않음).
- 약은 추천하지 않는다. 체크리스트의 약은 사용자가 등록한 처방약만 표시한다.
- 표준 라이브러리만 사용.

forecast dict 키 (schema.sql weather_forecasts 와 동일):
    forecast_date, temp_min_c, temp_max_c, feels_like_min_c,
    humidity_min_pct, humidity_max_pct, pm25_ugm3, pm10_ugm3, ozone_ppm,
    pollen_index ('low'|'normal'|'high'|'very_high'), yellow_dust (bool),
    thunderstorm (bool), warnings (list[str], 예: ["cold_wave"])
    값이 없으면 None 또는 생략 가능 → 해당 규칙은 판정하지 않음.

user dict:
    severity_level: int 1~5
    flags: list[str]  (allergic_rhinitis, anaphylaxis_history, ocs_in_action_plan, child, elderly)
    medications: list[{category_code, name, remaining_doses?, expires_on? 'YYYY-MM-DD', active?}]
    item_overrides: {item_id: 'always'|'never'}
"""

from __future__ import annotations

import json
from datetime import date, timedelta
from pathlib import Path
from typing import Any

DEFAULT_DATA_DIR = Path(__file__).resolve().parent.parent / "Data"

RISK_RANK = {"low": 0, "moderate": 1, "high": 2}
MIN_RISK_RANK = {"any": 0, "moderate": 1, "high": 2}
RISK_LABEL_KO = {"low": "낮음", "moderate": "보통", "high": "높음"}

# 연결된 처방약이 없어도 빼면 안 되는 물품 (대신 경고를 붙인다)
ESSENTIAL_ITEMS = {"reliever_inhaler"}

LOW_DOSE_THRESHOLD = 20      # 흡입기 잔량 경고 기준 (회)
EXPIRY_WARNING_DAYS = 30     # 유효기간 경고 기준 (일)


# ---------------------------------------------------------------------------
# 데이터 로딩
# ---------------------------------------------------------------------------

def load_data(data_dir: str | Path = DEFAULT_DATA_DIR) -> dict[str, Any]:
    d = Path(data_dir)

    def read(name: str) -> dict:
        return json.loads((d / name).read_text(encoding="utf-8"))

    sev = read("severity_levels.json")
    med = read("medications.json")
    wr = read("weather_rules.json")
    it = read("items.json")
    am = read("alert_matrix.json")

    return {
        "severity": {s["level"]: s for s in sev["severity_levels"]},
        "med_categories": {c["code"]: c for c in med["medication_categories"]},
        "conditions": {c["code"]: c for c in wr["weather_conditions"]},
        "rules": wr["weather_rules"],
        "aggregation": wr["risk_aggregation"],
        "items": it["items"],  # 순서 유지 (체크리스트 정렬 기준)
        "items_by_id": {i["id"]: i for i in it["items"]},
        "matrix": {(m["alert_group"], m["risk_level"]): m for m in am["alert_matrix"]},
        "schedules": {s["code"]: s for s in am["alert_schedules"]},
    }


# ---------------------------------------------------------------------------
# 1단계: 날씨 → 위험도
# ---------------------------------------------------------------------------

def _derived_metrics(fc: dict[str, Any]) -> dict[str, Any]:
    """규칙에서 쓰는 파생 지표를 계산해 forecast 에 합친다."""
    m = dict(fc)
    if fc.get("temp_min_c") is not None and fc.get("temp_max_c") is not None:
        m["temp_range_c"] = fc["temp_max_c"] - fc["temp_min_c"]
    if fc.get("thunderstorm") is not None:
        m["thunderstorm_and_pollen"] = bool(fc["thunderstorm"]) and fc.get("pollen_index") in ("high", "very_high")
    m["warnings"] = fc.get("warnings") or []
    return m


def _rule_matches(rule: dict[str, Any], metrics: dict[str, Any]) -> bool:
    value = metrics.get(rule["metric"])
    if value is None:
        return False

    op = rule["operator"]

    if op == "==":
        expected = rule["value_text"]
        if isinstance(value, list):          # warnings: 포함 여부
            return expected in value
        if isinstance(value, bool):
            return value == (expected == "true")
        return str(value) == expected

    if not isinstance(value, (int, float)) or isinstance(value, bool):
        return False

    if op == "between":
        return rule["value_min"] <= value <= rule["value_max"]

    threshold = rule["value_min"] if rule["value_min"] is not None else rule["value_max"]
    return {
        "<=": value <= threshold,
        "<": value < threshold,
        ">=": value >= threshold,
        ">": value > threshold,
    }[op]


def assess_risk(forecast: dict[str, Any], data: dict[str, Any]) -> dict[str, Any]:
    """forecast → {'risk_level', 'matched_rules', 'conditions': {code: level}}"""
    metrics = _derived_metrics(forecast)
    matched = [r for r in data["rules"] if _rule_matches(r, metrics)]

    # 조건별 최고 등급
    conditions: dict[str, str] = {}
    for r in matched:
        cur = conditions.get(r["condition_code"])
        if cur is None or RISK_RANK[r["risk_level"]] > RISK_RANK[cur]:
            conditions[r["condition_code"]] = r["risk_level"]

    if not conditions:
        level = data["aggregation"]["default_when_none_matched"]
    else:
        level = max(conditions.values(), key=RISK_RANK.__getitem__)
        moderate_count = sum(1 for v in conditions.values() if v == "moderate")
        if level == "moderate" and moderate_count >= data["aggregation"]["escalate_when_moderate_conditions_gte"]:
            level = "high"

    return {
        "risk_level": level,
        "matched_rules": [{"id": r["id"], "label_ko": r["label_ko"], "risk_level": r["risk_level"]} for r in matched],
        "conditions": conditions,
    }


# ---------------------------------------------------------------------------
# 2단계: 위험도 + 사용자 → 체크리스트
# ---------------------------------------------------------------------------

def _active_meds(user: dict[str, Any]) -> list[dict[str, Any]]:
    return [m for m in user.get("medications", []) if m.get("active", True)]


def _item_trigger_reasons(item: dict, conditions: dict[str, str], risk: str,
                          long_outing: bool, data: dict) -> list[str]:
    reasons = []
    for c in item["conditions"]:
        if c == "always":
            reasons.append("항상 휴대")
        elif c == "any" and risk != "low":
            reasons.append("위험일")
        elif c == "long_outing" and long_outing:
            reasons.append("장시간 외출")
        elif c in conditions:
            reasons.append(data["conditions"][c]["name_ko"])
    return reasons


def _passes_filters(item: dict, user: dict, risk: str) -> bool:
    if user["severity_level"] < item["min_severity"]:
        return False
    if item["requires_flag"] and item["requires_flag"] not in set(user.get("flags", [])):
        return False
    if RISK_RANK[risk] < MIN_RISK_RANK[item["min_risk_level"]]:
        return False
    return True


def _medication_warnings(user: dict, today: date, data: dict) -> list[str]:
    warnings = []
    for m in _active_meds(user):
        name = m.get("name") or data["med_categories"][m["category_code"]]["name_ko"]
        remaining = m.get("remaining_doses")
        if remaining is not None and remaining <= LOW_DOSE_THRESHOLD:
            warnings.append(f"{name} 잔량 {remaining}회 — 재처방을 확인하세요")
        if m.get("expires_on"):
            exp = date.fromisoformat(m["expires_on"])
            if exp < today:
                warnings.append(f"{name} 유효기간이 지났습니다 ({m['expires_on']})")
            elif exp - today <= timedelta(days=EXPIRY_WARNING_DAYS):
                warnings.append(f"{name} 유효기간 임박 ({m['expires_on']})")
    return warnings


def build_checklist(user: dict[str, Any], forecast: dict[str, Any],
                    data: dict[str, Any] | None = None, *,
                    long_outing: bool = False, today: date | None = None) -> dict[str, Any]:
    """하루치 판정 결과 + 체크리스트 + 알림 메타데이터를 돌려준다."""
    data = data or load_data()
    today = today or date.today()

    level = user["severity_level"]
    if level not in data["severity"]:
        raise ValueError(f"severity_level 은 1~5 여야 합니다: {level}")

    risk_info = assess_risk(forecast, data)
    risk = risk_info["risk_level"]
    conditions = risk_info["conditions"]

    group = data["severity"][level]["alert_group"]
    cell = data["matrix"][(group, risk)]
    matrix_items = set(cell["items"])

    meds = _active_meds(user)
    overrides = user.get("item_overrides", {})
    warnings: list[str] = []
    checklist: list[dict[str, Any]] = []

    for item in data["items"]:
        iid = item["id"]
        reasons = _item_trigger_reasons(item, conditions, risk, long_outing, data)
        if iid in matrix_items and "알림 기준표" not in reasons:
            reasons.append("알림 기준표")

        forced = overrides.get(iid)
        if forced == "never":
            continue
        if forced == "always":
            reasons = reasons or ["사용자 설정"]
        elif not reasons or not _passes_filters(item, user, risk):
            continue

        linked = item["linked_med_categories"] or []
        user_meds = [m for m in meds if m["category_code"] in linked]
        if linked and not user_meds and forced != "always":
            if iid in ESSENTIAL_ITEMS:
                warnings.append(f"등록된 {item['name_ko']}가 없습니다 — 처방받은 완화제를 등록하세요")
            else:
                continue

        checklist.append({
            "item_id": iid,
            "name_ko": item["name_ko"],
            "purpose": item["purpose"],
            "reasons": reasons,
            "medications": [m.get("name") or data["med_categories"][m["category_code"]]["name_ko"] for m in user_meds],
        })

    warnings.extend(_medication_warnings(user, today, data))

    return {
        "forecast_date": forecast.get("forecast_date"),
        "risk_level": risk,
        "risk_label_ko": RISK_LABEL_KO[risk],
        "matched_rules": risk_info["matched_rules"],
        "conditions": conditions,
        "alert_group": group,
        "send_alert": bool(cell["send_alert"]),
        "advice_ko": cell["advice_ko"],
        "notify_guardian": bool(cell["notify_guardian"]),
        "prompt_pef": bool(cell["prompt_pef"]),
        "checklist": checklist,
        "warnings": warnings,
    }


# ---------------------------------------------------------------------------
# 3단계: 알림 문구
# ---------------------------------------------------------------------------

def _item_label(entry: dict) -> str:
    if entry["medications"]:
        return f"{entry['name_ko']}({', '.join(entry['medications'])})"
    return entry["name_ko"]


def render_message(result: dict[str, Any], schedule_code: str = "eve_before",
                   data: dict[str, Any] | None = None) -> dict[str, str] | None:
    """판정 결과 → 푸시 알림 {title, body}. 알림을 보내지 않는 칸이면 None."""
    data = data or load_data()
    if not result["send_alert"]:
        return None

    cond_text = ", ".join(r["label_ko"] for r in result["matched_rules"]) or "특별한 위험 없음"
    items_text = ", ".join(_item_label(e) for e in result["checklist"]) or "평소 약"
    template = data["schedules"][schedule_code]["template_ko"]
    body = template.format(conditions=cond_text, items=items_text)

    extra = [x for x in [result["advice_ko"], *result["warnings"]] if x]
    if extra:
        body += "\n" + "\n".join(extra)

    title = f"천식 위험도 {result['risk_label_ko']}"
    if result["forecast_date"]:
        title += f" · {result['forecast_date']}"
    return {"title": title, "body": body}


def weekly_summary(user: dict[str, Any], forecasts: list[dict[str, Any]],
                   data: dict[str, Any] | None = None, *, today: date | None = None) -> dict[str, Any]:
    """주간 예보 목록 → 위험일 요약 (weekly 알림용)."""
    data = data or load_data()
    days = [build_checklist(user, fc, data, today=today) for fc in forecasts]
    risk_days = [d for d in days if d["risk_level"] != "low"]
    text = ", ".join(f"{d['forecast_date']}({d['risk_label_ko']})" for d in risk_days) or "없음"
    return {
        "days": days,
        "risk_days": [d["forecast_date"] for d in risk_days],
        "body": data["schedules"]["weekly"]["template_ko"].format(risk_days=text),
    }


if __name__ == "__main__":
    demo_user = {
        "severity_level": 3,
        "flags": ["allergic_rhinitis"],
        "medications": [
            {"category_code": "ics_formoterol", "name": "심비코트", "remaining_doses": 15},
            {"category_code": "ltra", "name": "싱귤레어"},
        ],
    }
    demo_fc = {
        "forecast_date": "2026-11-28",
        "temp_min_c": -4, "temp_max_c": 7, "feels_like_min_c": -8,
        "humidity_min_pct": 28, "pm25_ugm3": 42, "pm10_ugm3": 70,
    }
    res = build_checklist(demo_user, demo_fc)
    print(json.dumps(res, ensure_ascii=False, indent=2))
    print(json.dumps(render_message(res), ensure_ascii=False, indent=2))
