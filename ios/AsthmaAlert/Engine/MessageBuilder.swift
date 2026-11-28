import Foundation

/// 알림 문구 (프롬프트 §3-3). 진단처럼 들리지 않도록 "~하기 쉬운 날" 표현을 쓴다.
enum MessageBuilder {
    struct Message: Equatable {
        let title: String
        let body: String
    }

    static func conditionNames(_ r: DayResult, data: RuleData = .shared) -> [String] {
        // 조건별로 가장 높은 등급의 규칙 라벨
        r.sortedConditionCodes.compactMap { code in
            let rules = r.matchedRules.filter { $0.conditionCode == code }
            return rules.max(by: { $0.riskLevel < $1.riskLevel })?.labelKo ?? data.conditions[code]?.nameKo
        }
    }

    static func alwaysItems(_ r: DayResult) -> [ChecklistEntry] {
        r.checklist.filter { $0.reasons.contains("항상 휴대") }
    }

    static func main(_ r: DayResult, dayLabel: String = "오늘", data: RuleData = .shared) -> Message {
        let names = conditionNames(r, data: data)
        let items = r.checklist.map(\.label)
        var body: String
        let title: String

        switch r.riskLevel {
        case .low:
            title = "\(dayLabel)은 천식이 심하지 않을 것 같아요 ☀️"
            let always = alwaysItems(r).map(\.label)
            body = always.isEmpty
                ? "평소처럼 지내셔도 좋아요. 처방받은 약은 늘 곁에 두세요."
                : "평소처럼 \(always.joined(separator: ", "))만 챙기세요."
        case .moderate:
            let first = names.first ?? "날씨 변화"
            title = "\(dayLabel)은 \(first)에 주의하세요"
            let effect = r.sortedConditionCodes.first.flatMap { data.conditions[$0]?.effect } ?? "기도 자극"
            body = "\(effect)에 주의가 필요한 날이에요.\n챙길 것: \(items.prefix(4).joined(separator: ", "))"
        case .high:
            title = "⚠️ \(dayLabel)은 천식이 악화되기 쉬운 날이에요"
            let condText = names.isEmpty ? "위험 요인" : names.prefix(3).joined(separator: " · ")
            let advice = r.adviceKo.map { " \($0)" } ?? ""
            body = "\(condText).\(advice)\n챙길 것: \(items.prefix(5).joined(separator: ", "))"
        }

        if r.promptPef && r.riskLevel != .low && !(r.adviceKo ?? "").contains("최대호기유속") {
            body += "\n외출 전 최대호기유속 측정을 권장해요."
        }
        if let w = r.warnings.first {
            body += "\n\(w)"
        }
        return Message(title: title, body: body.replacingOccurrences(of: "  ", with: " "))
    }

    /// 반복 알림 두 번째부터 쓰는 짧은 문구
    static func reminder(_ r: DayResult) -> Message {
        let generic: Set<String> = ["항상 휴대", "알림 기준표", "위험일", "장시간 외출", "사용자 설정"]
        let first = r.checklist.first(where: { !$0.reasons.allSatisfy(generic.contains) })
            ?? r.checklist.first(where: { !$0.reasons.contains("항상 휴대") })
            ?? r.checklist.first
        let name = first?.label ?? "처방받은 약"
        return Message(title: "\(r.riskLevel.displayName) · 아직 챙기지 않으셨나요?",
                       body: "아직 \(name) 안 챙기셨나요? 챙기셨다면 '오늘 알림 해제'를 눌러주세요.")
    }

    static func escalation(_ r: DayResult) -> Message {
        let names = conditionNames(r).prefix(2).joined(separator: ", ")
        return Message(title: "⚠️ 위험 단계로 바뀌었어요",
                       body: "\(names.isEmpty ? "예보" : names)로 오늘 위험도가 높아졌어요. 챙길 것을 다시 확인해 주세요.")
    }

    /// 체크리스트 한 줄 요약 (메인 카드)
    static func summaryLine(_ r: DayResult) -> String {
        let names = conditionNames(r)
        return names.isEmpty ? "특별한 위험 요인이 없어요" : names.prefix(3).joined(separator: " · ")
    }
}
