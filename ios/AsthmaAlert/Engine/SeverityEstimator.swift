import Foundation

/// 처방약 → 심각도 추정 (프롬프트 §3-1, 결정 D)
/// 결과는 추정값일 뿐이며, 사용자가 온보딩에서 최종 확인·수정한다.
enum SeverityEstimator {
    struct Result: Equatable {
        let level: Int
        let reasons: [String]
    }

    static func estimate(medications: [UserMedication], health: HealthAnswers) -> Result {
        let meds = medications.filter(\.active)
        let codes = Set(meds.map(\.categoryCode))
        var reasons: [String] = []
        var level = 1

        func raise(_ to: Int, _ why: String) {
            if to > level {
                level = to
            }
            reasons.append(why)
        }

        if codes.contains("biologic") {
            raise(5, "생물학적 제제(주사) 사용")
        }
        if codes.contains("ocs") && health.ocsInPlan {
            raise(5, "행동계획에 경구 스테로이드 포함")
        }
        if codes.contains("ics_laba") && !codes.isDisjoint(with: ["lama", "ltra", "theophylline"]) {
            raise(4, "복합 흡입제 + 추가 조절제 사용")
        }
        if codes.contains("ics_laba") {
            raise(3, "복합 흡입제(ICS+LABA) 매일 사용")
        }
        if meds.contains(where: { $0.categoryCode == "ics_formoterol" && $0.dailyUse }) {
            raise(3, "ICS-포르모테롤을 매일 조절제로 사용")
        }
        if codes.contains("ics") {
            raise(2, "흡입 스테로이드 매일 사용")
        }
        if level == 1 {
            if codes.contains("saba") || codes.contains("ics_formoterol") {
                reasons.append("필요할 때만 쓰는 완화제 위주")
            } else if meds.isEmpty {
                reasons.append("등록된 처방약 없음")
            }
        }

        // 증상 질문으로 한 단계 올리기 (최대 5)
        var bump = 0
        if health.nightWaking { bump = 1; reasons.append("밤에 천식으로 깨는 날이 주 1회 이상") }
        if health.erVisit { bump = 1; reasons.append("최근 1년 응급실 방문 또는 입원") }
        level = min(5, level + bump)

        return Result(level: level, reasons: reasons)
    }
}
