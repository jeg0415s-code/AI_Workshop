import Foundation

/// 사용자가 등록한 처방약 (user_medications)
struct UserMedication: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var medicationId: String?
    var categoryCode: String
    var customName: String?
    var remainingDoses: Int?
    var expiresOn: String?       // YYYY-MM-DD
    var active: Bool = true
    /// ics_formoterol 을 매일 조절제로 쓰는지 (심각도 추정용)
    var dailyUse: Bool = false

    func displayName(_ data: RuleData = .shared) -> String {
        if let n = customName, !n.isEmpty { return n }
        if let mid = medicationId, let m = data.medications.first(where: { $0.id == mid }) { return m.displayName }
        return data.categoryName(categoryCode)
    }
}

enum UserFlag: String, Codable, CaseIterable {
    case allergicRhinitis = "allergic_rhinitis"
    case anaphylaxisHistory = "anaphylaxis_history"
    case ocsInActionPlan = "ocs_in_action_plan"
    case child
    case elderly
}

enum ItemOverride: String, Codable, CaseIterable {
    case always, never
}

struct HealthAnswers: Codable, Hashable {
    var nightWaking = false
    var erVisit = false
    var allergicRhinitis = false
    var anaphylaxis = false
    var ocsInPlan = false
}

struct Consents: Codable, Hashable {
    var terms = false
    var privacy = false
    var sensitive = false
    var location = false
    var guardian = false
    var agreedAt: Date?
}

struct UserProfile: Codable, Hashable {
    var birthYear: Int = 1995
    var guardianName: String = ""
    var consents = Consents()
    var medications: [UserMedication] = []
    var health = HealthAnswers()
    var estimatedSeverity: Int = 1
    var severityLevel: Int = 1
    var itemOverrides: [String: ItemOverride] = [:]

    var age: Int {
        DateFmt.calendar.component(.year, from: Date()) - birthYear
    }

    var isMinor: Bool { age < 14 }

    var flags: Set<UserFlag> {
        var f = Set<UserFlag>()
        if health.allergicRhinitis { f.insert(.allergicRhinitis) }
        if health.anaphylaxis { f.insert(.anaphylaxisHistory) }
        if health.ocsInPlan { f.insert(.ocsInActionPlan) }
        if age < 13 { f.insert(.child) }
        if age >= 65 { f.insert(.elderly) }
        return f
    }

    var activeMedications: [UserMedication] { medications.filter(\.active) }
}

// MARK: - 알림 설정 (§4)

enum AlertMode: String, Codable, CaseIterable, Identifiable {
    case once, `repeat`
    var id: String { rawValue }
    var title: String { self == .once ? "한 번만" : "여러 번" }
}

/// 요일 하나의 알림 시간 (§4-1 + 요일별 설정)
struct DaySchedule: Codable, Hashable {
    var enabled = true
    /// once 모드 시각 (분 단위, 0~1439)
    var onceMinute = 8 * 60
    /// repeat 모드 시간대
    var startMinute = 9 * 60
    var endMinute = 15 * 60

    var isWindowValid: Bool { endMinute > startMinute }
}

struct AlertSettings: Codable, Hashable {
    var enabled = true
    var mode: AlertMode = .once
    var intervalMinutes = 30
    /// 요일별 시간. 0=일, 1=월 … 6=토
    var days: [DaySchedule] = Array(repeating: DaySchedule(), count: 7)
    /// 오늘 알림 해제 기한 (YYYY-MM-DD, 해당 날짜의 알림 전체 해제)
    var mutedDate: String?
    /// 해제 후 위험 상승 경고를 이미 보낸 날짜
    var escalationSentDate: String?

    static let intervalOptions = [15, 30, 60, 120]
    static let weekdayNames = ["일", "월", "화", "수", "목", "금", "토"]

    init() {}

    // MARK: 요일

    static func weekdayIndex(of date: Date) -> Int {
        DateFmt.calendar.component(.weekday, from: date) - 1
    }

    static func weekdayIndex(_ date: String) -> Int {
        weekdayIndex(of: DateFmt.day.date(from: date) ?? Date())
    }

    func schedule(for date: String) -> DaySchedule {
        let i = Self.weekdayIndex(date)
        return days.indices.contains(i) ? days[i] : DaySchedule()
    }

    /// 켜진 요일이 모두 같은 시간인지
    var allSame: Bool {
        let on = days.filter(\.enabled)
        guard let f = on.first else { return true }
        return on.allSatisfy { mode == .once ? $0.onceMinute == f.onceMinute : ($0.startMinute == f.startMinute && $0.endMinute == f.endMinute) }
    }

    var enabledDayCount: Int { days.filter(\.enabled).count }

    /// 켜진 요일의 시간대가 모두 올바른지 (repeat 모드)
    var isWindowValid: Bool { mode == .once || days.allSatisfy { !$0.enabled || $0.isWindowValid } }

    mutating func copyToAll(from index: Int) {
        let src = days[index]
        for i in days.indices where days[i].enabled || i == index {
            days[i].onceMinute = src.onceMinute
            days[i].startMinute = src.startMinute
            days[i].endMinute = src.endMinute
        }
    }

    /// 모든 요일을 같은 시간으로 (테스트·초기값용)
    mutating func setAll(once: Int? = nil, start: Int? = nil, end: Int? = nil) {
        for i in days.indices {
            if let once { days[i].onceMinute = once }
            if let start { days[i].startMinute = start }
            if let end { days[i].endMinute = end }
        }
    }

    func repeatTimes(_ day: DaySchedule, demoInterval: Int? = nil) -> [Int] {
        guard day.isWindowValid else { return [day.startMinute] }
        let step = max(1, demoInterval ?? intervalMinutes)
        return Array(stride(from: day.startMinute, through: day.endMinute, by: step))
    }

    /// 그날 첫 알림 시각 (없으면 nil)
    func firstMinute(on date: String) -> Int? {
        let d = schedule(for: date)
        guard enabled, d.enabled else { return nil }
        return mode == .once ? d.onceMinute : d.startMinute
    }

    func isMuted(on date: String) -> Bool { mutedDate == date }

    static func timeText(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    var intervalText: String { intervalMinutes >= 60 ? "\(intervalMinutes / 60)시간" : "\(intervalMinutes)분" }

    func dayText(_ d: DaySchedule) -> String {
        guard d.enabled else { return "끔" }
        return mode == .once ? Self.timeText(d.onceMinute) : "\(Self.timeText(d.startMinute))~\(Self.timeText(d.endMinute))"
    }

    func summary(demoInterval: Int? = nil) -> String {
        guard enabled else { return "알림이 꺼져 있어요" }
        guard enabledDayCount > 0 else { return "켜진 요일이 없어요" }
        guard isWindowValid else { return "종료 시각은 시작 시각보다 늦어야 해요" }
        let dayLabel: String = {
            if enabledDayCount == 7 { return "매일" }
            return days.indices.filter { days[$0].enabled }.map { Self.weekdayNames[$0] }.joined(separator: "·")
        }()
        let first = days.first(where: \.enabled)!
        switch mode {
        case .once:
            return allSame ? "\(dayLabel) \(Self.timeText(first.onceMinute))에 한 번 알려드려요" : "\(dayLabel), 요일마다 다른 시각에 한 번 알려드려요"
        case .repeat:
            if allSame {
                let n = repeatTimes(first, demoInterval: demoInterval).count
                return "\(dayLabel) \(Self.timeText(first.startMinute))부터 \(Self.timeText(first.endMinute))까지 \(intervalText)마다, 하루 최대 \(n)번 알려드려요"
            }
            return "\(dayLabel), 요일마다 다른 시간대에 \(intervalText)마다 알려드려요"
        }
    }

    // MARK: Codable (이전 버전 설정 이어받기)

    private enum CodingKeys: String, CodingKey {
        case enabled, mode, intervalMinutes, days, mutedDate, escalationSentDate
        case onceMinute, windowStartMinute, windowEndMinute   // 이전 버전
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        mode = try c.decodeIfPresent(AlertMode.self, forKey: .mode) ?? .once
        intervalMinutes = try c.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? 30
        mutedDate = try c.decodeIfPresent(String.self, forKey: .mutedDate)
        escalationSentDate = try c.decodeIfPresent(String.self, forKey: .escalationSentDate)
        if let d = try c.decodeIfPresent([DaySchedule].self, forKey: .days), d.count == 7 {
            days = d
        } else {
            setAll(once: try c.decodeIfPresent(Int.self, forKey: .onceMinute),
                   start: try c.decodeIfPresent(Int.self, forKey: .windowStartMinute),
                   end: try c.decodeIfPresent(Int.self, forKey: .windowEndMinute))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(mode, forKey: .mode)
        try c.encode(intervalMinutes, forKey: .intervalMinutes)
        try c.encode(days, forKey: .days)
        try c.encodeIfPresent(mutedDate, forKey: .mutedDate)
        try c.encodeIfPresent(escalationSentDate, forKey: .escalationSentDate)
    }
}

// MARK: - 시연 모드

enum DemoScenario: String, Codable, CaseIterable, Identifiable {
    case safe, caution, danger, mixed
    var id: String { rawValue }
    var title: String {
        switch self {
        case .safe: "안전한 한 주"
        case .caution: "주의 위주"
        case .danger: "위험 위주"
        case .mixed: "섞인 한 주"
        }
    }
}

struct DemoSettings: Codable, Hashable {
    var unlocked = false
    var useMockWeather = false
    var scenario: DemoScenario = .mixed
    var forcedRisk: RiskLevel?
    var oneMinuteInterval = false
}

// MARK: - 지역

struct SavedRegion: Codable, Hashable, Identifiable {
    var name: String          // "서울특별시 강남구"
    var sido: String
    var sigungu: String
    var lat: Double
    var lon: Double
    var id: String { "\(sido)|\(sigungu)" }
    var shortName: String { sigungu.isEmpty ? sido : sigungu }
}
