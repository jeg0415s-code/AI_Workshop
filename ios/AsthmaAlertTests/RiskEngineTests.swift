import XCTest
@testable import AsthmaAlert

/// engine/test_asthma_alert.py 의 케이스를 그대로 옮긴 테스트.
/// Python 엔진과 Swift 엔진이 같은 입력에서 같은 결과를 내는지 확인한다.
final class RiskEngineTests: XCTestCase {
    let data = RuleData.load(bundle: Bundle(for: RiskEngineTests.self))
    let today = DateFmt.day.date(from: "2026-11-27")!

    var clear: DailyForecast {
        var f = DailyForecast(date: "2026-11-28")
        f.tempMinC = 12; f.tempMaxC = 18
        f.humidityMinPct = 45; f.humidityMaxPct = 60
        f.pm25 = 10; f.pm10 = 20
        return f
    }

    func med(_ cat: String, _ name: String, remaining: Int? = nil, expires: String? = nil, active: Bool = true) -> UserMedication {
        UserMedication(categoryCode: cat, customName: name, remainingDoses: remaining, expiresOn: expires, active: active)
    }

    func user(_ level: Int, meds: [UserMedication]? = nil, flags: [String] = [], overrides: [String: ItemOverride] = [:]) -> EngineUser {
        EngineUser(severityLevel: level, flags: Set(flags), medications: meds ?? [med("saba", "벤토린")], itemOverrides: overrides)
    }

    func ids(_ r: DayResult) -> [String] { r.checklist.map(\.itemId) }

    func with(_ f: (inout DailyForecast) -> Void) -> DailyForecast {
        var c = clear
        f(&c)
        return c
    }

    // MARK: RiskTest

    func testClearDayIsLow() {
        XCTAssertEqual(RiskEngine.assessRisk(clear, data: data).riskLevel, .low)
    }

    func testSingleModerate() {
        let r = RiskEngine.assessRisk(with { $0.pm25 = 50 }, data: data)
        XCTAssertEqual(r.riskLevel, .moderate)
        XCTAssertEqual(r.conditions, ["pm25": .moderate])
    }

    func testTwoModerateConditionsEscalateToHigh() {
        let r = RiskEngine.assessRisk(with { $0.pm25 = 50; $0.humidityMinPct = 25 }, data: data)
        XCTAssertEqual(r.riskLevel, .high)
    }

    func testSameConditionTwiceDoesNotEscalate() {
        let r = RiskEngine.assessRisk(with { $0.tempMinC = 3; $0.tempMaxC = 9 }, data: data)
        XCTAssertEqual(r.riskLevel, .moderate)
    }

    func testVeryBadPM25IsHigh() {
        XCTAssertEqual(RiskEngine.assessRisk(with { $0.pm25 = 80 }, data: data).riskLevel, .high)
    }

    func testBoundaries() {
        XCTAssertEqual(RiskEngine.assessRisk(with { $0.pm25 = 35 }, data: data).riskLevel, .low)
        XCTAssertEqual(RiskEngine.assessRisk(with { $0.pm25 = 36 }, data: data).riskLevel, .moderate)
        XCTAssertEqual(RiskEngine.assessRisk(with { $0.pm25 = 76 }, data: data).riskLevel, .high)
    }

    func testColdWaveWarning() {
        let r = RiskEngine.assessRisk(with { $0.warnings = ["cold_wave"] }, data: data)
        XCTAssertTrue(r.matchedRules.map(\.id).contains("cold_warning"))
        XCTAssertEqual(r.riskLevel, .high)
    }

    func testThunderstormNeedsPollen() {
        XCTAssertEqual(RiskEngine.assessRisk(with { $0.thunderstorm = true; $0.pollen = .low }, data: data).riskLevel, .low)
        let r = RiskEngine.assessRisk(with { $0.thunderstorm = true; $0.pollen = .high }, data: data)
        XCTAssertEqual(r.conditions["thunderstorm"], .high)
    }

    func testYellowDustBool() {
        XCTAssertEqual(RiskEngine.assessRisk(with { $0.yellowDust = true }, data: data).riskLevel, .high)
        XCTAssertEqual(RiskEngine.assessRisk(with { $0.yellowDust = false }, data: data).riskLevel, .low)
    }

    func testMissingValuesAreIgnored() {
        XCTAssertEqual(RiskEngine.assessRisk(DailyForecast(date: "2026-11-28"), data: data).riskLevel, .low)
    }

    // MARK: ChecklistTest

    func testLowLowNoAlertButRelieverListed() throws {
        let r = try RiskEngine.buildChecklist(user: user(1), forecast: clear, data: data, today: today)
        XCTAssertFalse(r.sendAlert)
        XCTAssertEqual(ids(r), ["reliever_inhaler"])
        XCTAssertNil(RiskEngine.renderEngineMessage(r, data: data))
    }

    func testPM25MildPatient() throws {
        let got = ids(try RiskEngine.buildChecklist(user: user(1), forecast: with { $0.pm25 = 50 }, data: data, today: today))
        XCTAssertTrue(got.contains("kf94_mask"))
        XCTAssertTrue(got.contains("saline_rinse"))
        XCTAssertFalse(got.contains("peak_flow_meter"))
        XCTAssertFalse(got.contains("neck_warmer"))
    }

    func testColdDayItems() throws {
        let r = try RiskEngine.buildChecklist(user: user(2), forecast: with { $0.tempMinC = 2; $0.tempMaxC = 8 }, data: data, today: today)
        let got = ids(r)
        for i in ["neck_warmer", "warm_outerwear", "warm_water", "hand_sanitizer", "action_plan_card"] {
            XCTAssertTrue(got.contains(i), i)
        }
        XCTAssertTrue(got.contains("kf94_mask"))
        XCTAssertEqual(r.checklist.first { $0.itemId == "kf94_mask" }?.reasons, ["알림 기준표"])
    }

    func testSevereHighDay() throws {
        let u = user(5, meds: [med("ics_formoterol", "심비코트"), med("ocs", "프레드니솔론")], flags: ["ocs_in_action_plan"])
        let r = try RiskEngine.buildChecklist(user: u, forecast: with { $0.pm25 = 90 }, data: data, longOuting: true, today: today)
        let got = ids(r)
        for i in ["reliever_inhaler", "spare_inhaler", "peak_flow_meter", "medical_id_card", "pulse_oximeter", "portable_nebulizer", "oral_steroid_pack"] {
            XCTAssertTrue(got.contains(i), i)
        }
        XCTAssertFalse(got.contains("spacer"))
        XCTAssertTrue(r.notifyGuardian)
        XCTAssertTrue(r.promptPef)
        XCTAssertEqual(r.checklist.first { $0.itemId == "reliever_inhaler" }?.medications, ["심비코트"])
    }

    func testFlagItemsRequireFlag() throws {
        let fc = with { $0.pollen = .high }
        XCTAssertFalse(ids(try RiskEngine.buildChecklist(user: user(2), forecast: fc, data: data, today: today)).contains("antihistamine_pack"))
        let u = user(2, meds: [med("saba", "벤토린"), med("antihistamine", "세티리진")], flags: ["allergic_rhinitis"])
        let got = ids(try RiskEngine.buildChecklist(user: u, forecast: fc, data: data, today: today))
        XCTAssertTrue(got.contains("antihistamine_pack"))
        XCTAssertTrue(got.contains("sunglasses_hat"))
    }

    func testEpinephrineAlwaysWithFlag() throws {
        let r = try RiskEngine.buildChecklist(user: user(1, flags: ["anaphylaxis_history"]), forecast: clear, data: data, today: today)
        XCTAssertTrue(ids(r).contains("epinephrine_autoinjector"))
    }

    func testNoRelieverRegisteredWarns() throws {
        let r = try RiskEngine.buildChecklist(user: user(2, meds: []), forecast: with { $0.pm25 = 50 }, data: data, today: today)
        XCTAssertTrue(ids(r).contains("reliever_inhaler"))
        XCTAssertTrue(r.warnings.contains { $0.contains("완화제") })
    }

    func testInactiveMedicationIgnored() throws {
        let u = user(2, meds: [med("saba", "벤토린", active: false)])
        let r = try RiskEngine.buildChecklist(user: u, forecast: clear, data: data, today: today)
        XCTAssertEqual(r.checklist[0].medications, [])
    }

    func testOverrides() throws {
        let u = user(2, overrides: ["kf94_mask": .never, "pulse_oximeter": .always])
        let got = ids(try RiskEngine.buildChecklist(user: u, forecast: with { $0.pm25 = 50 }, data: data, today: today))
        XCTAssertFalse(got.contains("kf94_mask"))
        XCTAssertTrue(got.contains("pulse_oximeter"))
    }

    func testRefillAndExpiryWarnings() throws {
        let u = user(2, meds: [med("saba", "벤토린", remaining: 10, expires: "2026-12-10")])
        let w = try RiskEngine.buildChecklist(user: u, forecast: clear, data: data, today: today).warnings
        XCTAssertTrue(w.contains { $0.contains("잔량 10회") })
        XCTAssertTrue(w.contains { $0.contains("유효기간 임박") })
    }

    func testInvalidSeverity() {
        XCTAssertThrowsError(try RiskEngine.buildChecklist(user: user(7), forecast: clear, data: data, today: today))
    }

    // MARK: MessageTest

    func testMessageContainsConditionsAndMeds() throws {
        let r = try RiskEngine.buildChecklist(user: user(3), forecast: with { $0.pm25 = 50 }, data: data, today: today)
        let msg = try XCTUnwrap(RiskEngine.renderEngineMessage(r, data: data))
        XCTAssertTrue(msg.body.contains("초미세먼지 나쁨"))
        XCTAssertTrue(msg.body.contains("완화제 흡입기(벤토린)"))
        XCTAssertTrue(msg.title.contains("보통"))
    }

    func testWeeklySummary() {
        var week = (28...30).map { d -> DailyForecast in
            var f = clear
            f.date = "2026-11-\(d)"
            return f
        }
        week[1].pm25 = 80
        let s = RiskEngine.weeklyRiskDays(user: user(2), forecasts: week, data: data, today: today)
        XCTAssertEqual(s.riskDays, ["2026-11-29"])
        XCTAssertTrue(s.body.contains("2026-11-29(높음)"))
    }
}

/// 앱 전용 로직 테스트 (심각도 추정, 알림 계획, 격자 변환)
final class AppLogicTests: XCTestCase {
    func testSeverityEstimate() {
        let none = HealthAnswers()
        XCTAssertEqual(SeverityEstimator.estimate(medications: [UserMedication(categoryCode: "saba")], health: none).level, 1)
        XCTAssertEqual(SeverityEstimator.estimate(medications: [UserMedication(categoryCode: "ics")], health: none).level, 2)
        XCTAssertEqual(SeverityEstimator.estimate(medications: [UserMedication(categoryCode: "ics_laba")], health: none).level, 3)
        XCTAssertEqual(SeverityEstimator.estimate(medications: [UserMedication(categoryCode: "ics_laba"), UserMedication(categoryCode: "ltra")], health: none).level, 4)
        XCTAssertEqual(SeverityEstimator.estimate(medications: [UserMedication(categoryCode: "biologic")], health: none).level, 5)
        var night = HealthAnswers(); night.nightWaking = true
        XCTAssertEqual(SeverityEstimator.estimate(medications: [UserMedication(categoryCode: "ics")], health: night).level, 3)
    }

    func testKMAGridSeoul() {
        let (x, y) = KMAGrid.toGrid(lat: 37.5665, lon: 126.9780)
        XCTAssertEqual(x, 60)
        XCTAssertEqual(y, 127)
    }

    func testChosungSearch() {
        XCTAssertEqual(Hangul.chosung("강남구"), "ㄱㄴㄱ")
    }

    private func result(_ date: String, _ risk: RiskLevel) -> DayResult {
        DayResult(forecastDate: date, riskLevel: risk, matchedRules: [], conditions: [:], alertGroup: "low",
                  sendAlert: true, adviceKo: nil, notifyGuardian: false, promptPef: false,
                  checklist: [ChecklistEntry(itemId: "reliever_inhaler", nameKo: "완화제 흡입기", purpose: "", reasons: ["항상 휴대"], medications: ["벤토린"])],
                  warnings: [])
    }

    func testRepeatPlanThirteenPerDangerDayAndOneForSafe() {
        let now = DateFmt.calendar.date(from: DateComponents(timeZone: DateFmt.seoul, year: 2026, month: 11, day: 27, hour: 7))!
        var s = AlertSettings()
        s.mode = .repeat
        s.setAll(start: 9 * 60, end: 15 * 60)
        s.intervalMinutes = 30
        let plan = NotificationManager.plan(results: [result("2026-11-27", .high), result("2026-11-28", .low)], settings: s, demo: DemoSettings(), now: now)
        XCTAssertEqual(plan.filter { $0.date == "2026-11-27" }.count, 13)
        XCTAssertEqual(plan.filter { $0.date == "2026-11-28" }.count, 1)
        XCTAssertTrue(plan.allSatisfy { $0.category == NotificationManager.categoryRepeat })
    }

    func testWeekdayScheduleAndDisabledDay() {
        // 2026-11-27 금요일(5), 11-28 토요일(6)
        let now = DateFmt.calendar.date(from: DateComponents(timeZone: DateFmt.seoul, year: 2026, month: 11, day: 27, hour: 7))!
        var s = AlertSettings()
        s.mode = .once
        s.days[5].onceMinute = 7 * 60 + 30
        s.days[6].enabled = false
        let plan = NotificationManager.plan(results: [result("2026-11-27", .moderate), result("2026-11-28", .high), result("2026-11-29", .low)], settings: s, demo: DemoSettings(), now: now)
        XCTAssertEqual(plan.map(\.date), ["2026-11-27", "2026-11-29"])
        XCTAssertEqual(plan.first?.minute, 7 * 60 + 30)
        XCTAssertEqual(plan.last?.minute, 8 * 60)
    }

    func testLegacySettingsDecode() throws {
        let json = #"{"enabled":true,"mode":"repeat","onceMinute":420,"windowStartMinute":600,"windowEndMinute":720,"intervalMinutes":60}"#
        let s = try JSONDecoder().decode(AlertSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.days.count, 7)
        XCTAssertTrue(s.days.allSatisfy { $0.startMinute == 600 && $0.endMinute == 720 && $0.onceMinute == 420 })
        XCTAssertEqual(s.mode, .repeat)
    }

    func testMutedDayIsSkipped() {
        let now = DateFmt.calendar.date(from: DateComponents(timeZone: DateFmt.seoul, year: 2026, month: 11, day: 27, hour: 7))!
        var s = AlertSettings()
        s.mode = .repeat
        s.mutedDate = "2026-11-27"
        let plan = NotificationManager.plan(results: [result("2026-11-27", .high), result("2026-11-28", .high)], settings: s, demo: DemoSettings(), now: now)
        XCTAssertTrue(plan.allSatisfy { $0.date == "2026-11-28" })
        XCTAssertFalse(plan.isEmpty)
    }

    func testOncePlanOnePerDaySkipsPastTime() {
        let now = DateFmt.calendar.date(from: DateComponents(timeZone: DateFmt.seoul, year: 2026, month: 11, day: 27, hour: 10))!
        var s = AlertSettings()
        s.mode = .once
        s.setAll(once: 8 * 60)
        let plan = NotificationManager.plan(results: [result("2026-11-27", .low), result("2026-11-28", .moderate)], settings: s, demo: DemoSettings(), now: now)
        XCTAssertEqual(plan.map(\.date), ["2026-11-28"])
        XCTAssertEqual(plan.first?.category, NotificationManager.categoryOnce)
    }
}
