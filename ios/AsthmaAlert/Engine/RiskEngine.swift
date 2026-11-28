import Foundation

/// engine/asthma_alert.py 의 Swift 이식판.
/// - 기준값은 RuleData(JSON)에서 읽는다.
/// - 약은 추천하지 않는다. 체크리스트의 약은 사용자가 등록한 처방약만 표시한다.
struct MatchedRule: Hashable, Codable {
    let id: String
    let labelKo: String
    let riskLevel: RiskLevel
    let conditionCode: String
}

struct RiskAssessment: Hashable, Codable {
    let riskLevel: RiskLevel
    let matchedRules: [MatchedRule]
    /// condition code → 조건별 최고 등급
    let conditions: [String: RiskLevel]
}

struct ChecklistEntry: Hashable, Codable, Identifiable {
    let itemId: String
    let nameKo: String
    let purpose: String
    let reasons: [String]
    let medications: [String]
    var id: String { itemId }

    /// Python _item_label 과 같은 형식. 이름에 괄호 설명이 있으면 떼고 약 이름을 붙인다.
    var label: String {
        guard !medications.isEmpty else { return nameKo }
        let base = nameKo.components(separatedBy: " (").first ?? nameKo
        return "\(base)(\(medications.joined(separator: ", ")))"
    }
}

struct DayResult: Hashable, Codable, Identifiable {
    let forecastDate: String
    let riskLevel: RiskLevel
    let matchedRules: [MatchedRule]
    let conditions: [String: RiskLevel]
    let alertGroup: String
    let sendAlert: Bool
    let adviceKo: String?
    let notifyGuardian: Bool
    let promptPef: Bool
    let checklist: [ChecklistEntry]
    let warnings: [String]
    var id: String { forecastDate }

    /// 조건 코드를 등급 높은 순으로
    var sortedConditionCodes: [String] {
        conditions.sorted { a, b in
            a.value == b.value ? a.key < b.key : a.value > b.value
        }.map(\.key)
    }
}

/// 엔진 입력용 사용자 요약
struct EngineUser {
    var severityLevel: Int
    var flags: Set<String>
    var medications: [UserMedication]
    var itemOverrides: [String: ItemOverride]

    init(severityLevel: Int, flags: Set<String> = [], medications: [UserMedication] = [], itemOverrides: [String: ItemOverride] = [:]) {
        self.severityLevel = severityLevel
        self.flags = flags
        self.medications = medications
        self.itemOverrides = itemOverrides
    }

    init(profile: UserProfile) {
        self.init(severityLevel: profile.severityLevel,
                  flags: Set(profile.flags.map(\.rawValue)),
                  medications: profile.medications,
                  itemOverrides: profile.itemOverrides)
    }
}

enum EngineError: Error, Equatable {
    case invalidSeverity(Int)
}

enum RiskEngine {
    static let essentialItems: Set<String> = ["reliever_inhaler"]
    static let lowDoseThreshold = 20
    static let expiryWarningDays = 30

    // MARK: 1단계 날씨 → 위험도

    static func ruleMatches(_ rule: WeatherRule, _ fc: DailyForecast) -> Bool {
        guard let value = fc.metric(rule.metric) else { return false }
        let op = rule.operator

        if op == "==" {
            let expected = rule.valueText ?? ""
            switch value {
            case .list(let l): return l.contains(expected)
            case .bool(let b): return b == (expected == "true")
            case .text(let t): return t == expected
            case .number(let n):
                // Python str(value) 비교와 동일하게 처리
                return String(n) == expected || (n.rounded() == n && String(Int(n)) == expected)
            }
        }

        guard case .number(let v) = value else { return false }

        if op == "between" {
            guard let lo = rule.valueMin, let hi = rule.valueMax else { return false }
            return lo <= v && v <= hi
        }

        guard let threshold = rule.valueMin ?? rule.valueMax else { return false }
        switch op {
        case "<=": return v <= threshold
        case "<": return v < threshold
        case ">=": return v >= threshold
        case ">": return v > threshold
        default: return false
        }
    }

    static func assessRisk(_ fc: DailyForecast, data: RuleData = .shared) -> RiskAssessment {
        let matched = data.rules.filter { ruleMatches($0, fc) }

        var conditions: [String: RiskLevel] = [:]
        for r in matched {
            if let cur = conditions[r.conditionCode], cur >= r.riskLevel { continue }
            conditions[r.conditionCode] = r.riskLevel
        }

        var level: RiskLevel
        if conditions.isEmpty {
            level = data.aggregation.defaultWhenNoneMatched
        } else {
            level = conditions.values.max() ?? .low
            let moderateCount = conditions.values.filter { $0 == .moderate }.count
            if level == .moderate && moderateCount >= data.aggregation.escalateWhenModerateConditionsGte {
                level = .high
            }
        }

        return RiskAssessment(
            riskLevel: level,
            matchedRules: matched.map { MatchedRule(id: $0.id, labelKo: $0.labelKo, riskLevel: $0.riskLevel, conditionCode: $0.conditionCode) },
            conditions: conditions)
    }

    // MARK: 2단계 위험도 + 사용자 → 체크리스트

    private static func triggerReasons(_ item: Item, conditions: [String: RiskLevel], risk: RiskLevel,
                                       longOuting: Bool, data: RuleData) -> [String] {
        var reasons: [String] = []
        for c in item.conditions {
            if c == "always" {
                reasons.append("항상 휴대")
            } else if c == "any" && risk != .low {
                reasons.append("위험일")
            } else if c == "long_outing" && longOuting {
                reasons.append("장시간 외출")
            } else if conditions[c] != nil, let cond = data.conditions[c] {
                reasons.append(cond.nameKo)
            }
        }
        return reasons
    }

    private static func passesFilters(_ item: Item, user: EngineUser, risk: RiskLevel) -> Bool {
        if user.severityLevel < item.minSeverity { return false }
        if let flag = item.requiresFlag, !user.flags.contains(flag) { return false }
        if risk.rank < item.minRiskRank { return false }
        return true
    }

    static func medicationWarnings(_ user: EngineUser, today: Date, data: RuleData) -> [String] {
        var warnings: [String] = []
        for m in user.medications where m.active {
            let name = m.displayName(data)
            if let remaining = m.remainingDoses, remaining <= lowDoseThreshold {
                warnings.append("\(name) 잔량 \(remaining)회 — 재처방을 확인하세요")
            }
            if let exp = m.expiresOn, let expDate = DateFmt.day.date(from: exp) {
                let todayStart = DateFmt.calendar.startOfDay(for: today)
                let days = DateFmt.calendar.dateComponents([.day], from: todayStart, to: expDate).day ?? 0
                if days < 0 {
                    warnings.append("\(name) 유효기간이 지났습니다 (\(exp))")
                } else if days <= expiryWarningDays {
                    warnings.append("\(name) 유효기간 임박 (\(exp))")
                }
            }
        }
        return warnings
    }

    static func buildChecklist(user: EngineUser, forecast: DailyForecast, data: RuleData = .shared,
                               longOuting: Bool = false, today: Date = Date(),
                               forcedRisk: RiskLevel? = nil) throws -> DayResult {
        guard let sev = data.severity[user.severityLevel] else {
            throw EngineError.invalidSeverity(user.severityLevel)
        }

        let info = assessRisk(forecast, data: data)
        let risk = forcedRisk ?? info.riskLevel
        let conditions = info.conditions
        let group = sev.alertGroup
        let cell = data.cell(group: group, risk: risk)
        let matrixItems = Set(cell?.items ?? [])

        let meds = user.medications.filter(\.active)
        var warnings: [String] = []
        var checklist: [ChecklistEntry] = []

        for item in data.items {
            var reasons = triggerReasons(item, conditions: conditions, risk: risk, longOuting: longOuting, data: data)
            if matrixItems.contains(item.id) && !reasons.contains("알림 기준표") {
                reasons.append("알림 기준표")
            }

            let forced = user.itemOverrides[item.id]
            if forced == .never { continue }
            if forced == .always {
                if reasons.isEmpty { reasons = ["사용자 설정"] }
            } else if reasons.isEmpty || !passesFilters(item, user: user, risk: risk) {
                continue
            }

            let linked = item.linkedMedCategories ?? []
            let userMeds = meds.filter { linked.contains($0.categoryCode) }
            if !linked.isEmpty && userMeds.isEmpty && forced != .always {
                if essentialItems.contains(item.id) {
                    warnings.append("등록된 \(item.nameKo)가 없습니다 — 처방받은 완화제를 등록하세요")
                } else {
                    continue
                }
            }

            checklist.append(ChecklistEntry(itemId: item.id, nameKo: item.nameKo, purpose: item.purpose,
                                            reasons: reasons, medications: userMeds.map { $0.displayName(data) }))
        }

        warnings.append(contentsOf: medicationWarnings(user, today: today, data: data))

        return DayResult(forecastDate: forecast.date, riskLevel: risk, matchedRules: info.matchedRules,
                         conditions: conditions, alertGroup: group, sendAlert: cell?.sendAlert ?? false,
                         adviceKo: cell?.adviceKo, notifyGuardian: cell?.notifyGuardian ?? false,
                         promptPef: cell?.promptPef ?? false, checklist: checklist, warnings: warnings)
    }

    // MARK: 3단계 — Python render_message 호환 (테스트용)

    static func renderEngineMessage(_ r: DayResult, scheduleCode: String = "eve_before", data: RuleData = .shared) -> (title: String, body: String)? {
        guard r.sendAlert else { return nil }
        let condText = r.matchedRules.map(\.labelKo).joined(separator: ", ")
        let itemsText = r.checklist.map(\.label).joined(separator: ", ")
        let template = data.schedules[scheduleCode]?.templateKo ?? "{conditions} → {items}"
        var body = template
            .replacingOccurrences(of: "{conditions}", with: condText.isEmpty ? "특별한 위험 없음" : condText)
            .replacingOccurrences(of: "{items}", with: itemsText.isEmpty ? "평소 약" : itemsText)
        let extra = ([r.adviceKo].compactMap { $0 } + r.warnings).filter { !$0.isEmpty }
        if !extra.isEmpty { body += "\n" + extra.joined(separator: "\n") }
        return ("천식 위험도 \(r.riskLevel.engineLabel) · \(r.forecastDate)", body)
    }

    static func weeklyRiskDays(user: EngineUser, forecasts: [DailyForecast], data: RuleData = .shared, today: Date = Date()) -> (riskDays: [String], body: String) {
        let days = forecasts.compactMap { try? buildChecklist(user: user, forecast: $0, data: data, today: today) }
        let risky = days.filter { $0.riskLevel != .low }
        let text = risky.isEmpty ? "없음" : risky.map { "\($0.forecastDate)(\($0.riskLevel.engineLabel))" }.joined(separator: ", ")
        let template = data.schedules["weekly"]?.templateKo ?? "이번 주 위험일: {risk_days}"
        return (risky.map(\.forecastDate), template.replacingOccurrences(of: "{risk_days}", with: text))
    }
}
