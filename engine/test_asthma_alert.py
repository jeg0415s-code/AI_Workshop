import unittest
from datetime import date

from asthma_alert import assess_risk, build_checklist, load_data, render_message, weekly_summary

DATA = load_data()
TODAY = date(2026, 11, 27)

CLEAR = {"forecast_date": "2026-11-28", "temp_min_c": 12, "temp_max_c": 18,
         "humidity_min_pct": 45, "humidity_max_pct": 60, "pm25_ugm3": 10, "pm10_ugm3": 20}


def user(level, meds=None, flags=None, overrides=None):
    return {
        "severity_level": level,
        "flags": flags or [],
        "medications": meds if meds is not None else [{"category_code": "saba", "name": "벤토린"}],
        "item_overrides": overrides or {},
    }


def ids(result):
    return [e["item_id"] for e in result["checklist"]]


class RiskTest(unittest.TestCase):
    def test_clear_day_is_low(self):
        self.assertEqual(assess_risk(CLEAR, DATA)["risk_level"], "low")

    def test_single_moderate(self):
        r = assess_risk({**CLEAR, "pm25_ugm3": 50}, DATA)
        self.assertEqual(r["risk_level"], "moderate")
        self.assertEqual(r["conditions"], {"pm25": "moderate"})

    def test_two_moderate_conditions_escalate_to_high(self):
        r = assess_risk({**CLEAR, "pm25_ugm3": 50, "humidity_min_pct": 25}, DATA)
        self.assertEqual(r["risk_level"], "high")

    def test_same_condition_twice_does_not_escalate(self):
        # cold_moderate + (feels_like 없음) → cold 하나뿐
        r = assess_risk({**CLEAR, "temp_min_c": 3, "temp_max_c": 9}, DATA)
        self.assertEqual(r["risk_level"], "moderate")

    def test_very_bad_pm25_is_high(self):
        self.assertEqual(assess_risk({**CLEAR, "pm25_ugm3": 80}, DATA)["risk_level"], "high")

    def test_boundaries(self):
        self.assertEqual(assess_risk({**CLEAR, "pm25_ugm3": 35}, DATA)["risk_level"], "low")
        self.assertEqual(assess_risk({**CLEAR, "pm25_ugm3": 36}, DATA)["risk_level"], "moderate")
        self.assertEqual(assess_risk({**CLEAR, "pm25_ugm3": 76}, DATA)["risk_level"], "high")

    def test_cold_wave_warning(self):
        r = assess_risk({**CLEAR, "warnings": ["cold_wave"]}, DATA)
        self.assertIn("cold_warning", [m["id"] for m in r["matched_rules"]])
        self.assertEqual(r["risk_level"], "high")

    def test_thunderstorm_needs_pollen(self):
        self.assertEqual(assess_risk({**CLEAR, "thunderstorm": True, "pollen_index": "low"}, DATA)["risk_level"], "low")
        r = assess_risk({**CLEAR, "thunderstorm": True, "pollen_index": "high"}, DATA)
        self.assertEqual(r["conditions"]["thunderstorm"], "high")

    def test_yellow_dust_bool(self):
        self.assertEqual(assess_risk({**CLEAR, "yellow_dust": True}, DATA)["risk_level"], "high")
        self.assertEqual(assess_risk({**CLEAR, "yellow_dust": False}, DATA)["risk_level"], "low")

    def test_missing_values_are_ignored(self):
        self.assertEqual(assess_risk({"forecast_date": "2026-11-28"}, DATA)["risk_level"], "low")


class ChecklistTest(unittest.TestCase):
    def test_low_low_no_alert_but_reliever_listed(self):
        r = build_checklist(user(1), CLEAR, DATA, today=TODAY)
        self.assertFalse(r["send_alert"])
        self.assertEqual(ids(r), ["reliever_inhaler"])
        self.assertIsNone(render_message(r, data=DATA))

    def test_pm25_mild_patient(self):
        r = build_checklist(user(1), {**CLEAR, "pm25_ugm3": 50}, DATA, today=TODAY)
        got = ids(r)
        self.assertIn("kf94_mask", got)
        self.assertIn("saline_rinse", got)
        self.assertNotIn("peak_flow_meter", got)   # 3단계 이상만
        self.assertNotIn("neck_warmer", got)       # 추위 조건 아님

    def test_cold_day_items(self):
        r = build_checklist(user(2), {**CLEAR, "temp_min_c": 2, "temp_max_c": 8}, DATA, today=TODAY)
        got = ids(r)
        for i in ["neck_warmer", "warm_outerwear", "warm_water", "hand_sanitizer", "action_plan_card"]:
            self.assertIn(i, got)
        self.assertIn("kf94_mask", got)  # 날씨 조건은 아니지만 알림 기준표(low/moderate)에 포함
        kf = next(e for e in r["checklist"] if e["item_id"] == "kf94_mask")
        self.assertEqual(kf["reasons"], ["알림 기준표"])

    def test_severe_high_day(self):
        u = user(5, meds=[{"category_code": "ics_formoterol", "name": "심비코트"},
                          {"category_code": "ocs", "name": "프레드니솔론"}],
                 flags=["ocs_in_action_plan"])
        r = build_checklist(u, {**CLEAR, "pm25_ugm3": 90}, DATA, long_outing=True, today=TODAY)
        got = ids(r)
        for i in ["reliever_inhaler", "spare_inhaler", "peak_flow_meter", "medical_id_card",
                  "pulse_oximeter", "portable_nebulizer", "oral_steroid_pack"]:
            self.assertIn(i, got)
        self.assertNotIn("spacer", got)            # SABA(MDI) 없음 → 스페이서 불필요
        self.assertTrue(r["notify_guardian"])
        self.assertTrue(r["prompt_pef"])
        reliever = next(e for e in r["checklist"] if e["item_id"] == "reliever_inhaler")
        self.assertEqual(reliever["medications"], ["심비코트"])

    def test_flag_items_require_flag(self):
        fc = {**CLEAR, "pollen_index": "high"}
        self.assertNotIn("antihistamine_pack", ids(build_checklist(user(2), fc, DATA, today=TODAY)))
        u = user(2, meds=[{"category_code": "saba", "name": "벤토린"},
                          {"category_code": "antihistamine", "name": "세티리진"}],
                 flags=["allergic_rhinitis"])
        got = ids(build_checklist(u, fc, DATA, today=TODAY))
        self.assertIn("antihistamine_pack", got)
        self.assertIn("sunglasses_hat", got)

    def test_epinephrine_always_with_flag(self):
        r = build_checklist(user(1, flags=["anaphylaxis_history"]), CLEAR, DATA, today=TODAY)
        self.assertIn("epinephrine_autoinjector", ids(r))

    def test_no_reliever_registered_warns(self):
        r = build_checklist(user(2, meds=[]), {**CLEAR, "pm25_ugm3": 50}, DATA, today=TODAY)
        self.assertIn("reliever_inhaler", ids(r))
        self.assertTrue(any("완화제" in w for w in r["warnings"]))

    def test_inactive_medication_ignored(self):
        u = user(2, meds=[{"category_code": "saba", "name": "벤토린", "active": False}])
        r = build_checklist(u, CLEAR, DATA, today=TODAY)
        self.assertEqual(r["checklist"][0]["medications"], [])

    def test_overrides(self):
        u = user(2, overrides={"kf94_mask": "never", "pulse_oximeter": "always"})
        got = ids(build_checklist(u, {**CLEAR, "pm25_ugm3": 50}, DATA, today=TODAY))
        self.assertNotIn("kf94_mask", got)
        self.assertIn("pulse_oximeter", got)

    def test_refill_and_expiry_warnings(self):
        u = user(2, meds=[{"category_code": "saba", "name": "벤토린", "remaining_doses": 10,
                           "expires_on": "2026-12-10"}])
        w = build_checklist(u, CLEAR, DATA, today=TODAY)["warnings"]
        self.assertTrue(any("잔량 10회" in x for x in w))
        self.assertTrue(any("유효기간 임박" in x for x in w))

    def test_invalid_severity(self):
        with self.assertRaises(ValueError):
            build_checklist(user(7), CLEAR, DATA, today=TODAY)


class MessageTest(unittest.TestCase):
    def test_message_contains_conditions_and_meds(self):
        r = build_checklist(user(3), {**CLEAR, "pm25_ugm3": 50}, DATA, today=TODAY)
        msg = render_message(r, data=DATA)
        self.assertIn("초미세먼지 나쁨", msg["body"])
        self.assertIn("완화제 흡입기(벤토린)", msg["body"])
        self.assertIn("보통", msg["title"])

    def test_weekly_summary(self):
        week = [{**CLEAR, "forecast_date": f"2026-11-{d}"} for d in range(28, 31)]
        week[1]["pm25_ugm3"] = 80
        s = weekly_summary(user(2), week, DATA, today=TODAY)
        self.assertEqual(s["risk_days"], ["2026-11-29"])
        self.assertIn("2026-11-29(높음)", s["body"])


if __name__ == "__main__":
    unittest.main()
