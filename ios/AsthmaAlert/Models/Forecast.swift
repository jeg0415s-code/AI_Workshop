import Foundation

enum PollenIndex: String, Codable, CaseIterable {
    case low, normal, high, veryHigh = "very_high"

    var displayName: String {
        switch self {
        case .low: "낮음"
        case .normal: "보통"
        case .high: "높음"
        case .veryHigh: "매우높음"
        }
    }

    /// 기상청 꽃가루농도위험지수 0~3
    init?(kmaValue: Int) {
        switch kmaValue {
        case 0: self = .low
        case 1: self = .normal
        case 2: self = .high
        case 3...: self = .veryHigh
        default: return nil
        }
    }
}

/// 엔진 입력. schema.sql 의 weather_forecasts 와 같은 필드.
struct DailyForecast: Codable, Hashable, Identifiable {
    var date: String                 // YYYY-MM-DD
    var tempMinC: Double?
    var tempMaxC: Double?
    var feelsLikeMinC: Double?
    var humidityMinPct: Double?
    var humidityMaxPct: Double?
    var pm25: Double?
    var pm10: Double?
    var ozonePpm: Double?
    var pollen: PollenIndex?
    var yellowDust: Bool?
    var thunderstorm: Bool?
    var warnings: [String] = []

    // 화면 표시용
    var skyIcon: String = "cloud.sun"
    var skyText: String = ""
    var rainChancePct: Int?
    var hourly: [HourlyPoint] = []
    /// 미세먼지 값이 등급 예보에서 변환된 값인지
    var airFromGrade: Bool = false
    var airGradeText: String?
    /// +4일 이후처럼 일부 정보만 있는 날
    var isPartial: Bool = false

    var id: String { date }

    var dateValue: Date { DateFmt.day.date(from: date) ?? Date() }

    func metric(_ name: String) -> MetricValue? {
        switch name {
        case "temp_min_c": tempMinC.map(MetricValue.number)
        case "temp_max_c": tempMaxC.map(MetricValue.number)
        case "feels_like_min_c": feelsLikeMinC.map(MetricValue.number)
        case "humidity_min_pct": humidityMinPct.map(MetricValue.number)
        case "humidity_max_pct": humidityMaxPct.map(MetricValue.number)
        case "pm25_ugm3": pm25.map(MetricValue.number)
        case "pm10_ugm3": pm10.map(MetricValue.number)
        case "ozone_ppm": ozonePpm.map(MetricValue.number)
        case "pollen_index": pollen.map { MetricValue.text($0.rawValue) }
        case "yellow_dust": yellowDust.map(MetricValue.bool)
        case "thunderstorm": thunderstorm.map(MetricValue.bool)
        case "warnings": .list(warnings)
        case "temp_range_c":
            if let lo = tempMinC, let hi = tempMaxC { .number(hi - lo) } else { nil }
        case "thunderstorm_and_pollen":
            thunderstorm.map { .bool($0 && (pollen == .high || pollen == .veryHigh)) }
        default: nil
        }
    }
}

enum MetricValue {
    case number(Double)
    case text(String)
    case bool(Bool)
    case list([String])
}

struct HourlyPoint: Codable, Hashable, Identifiable {
    var time: String     // HH:mm
    var tempC: Double?
    var humidity: Double?
    var id: String { time }
}

enum DateFmt {
    static let seoul = TimeZone(identifier: "Asia/Seoul")!

    static let day: DateFormatter = make("yyyy-MM-dd")
    static let compact: DateFormatter = make("yyyyMMdd")
    static let compactHour: DateFormatter = make("yyyyMMddHH")
    static let hm: DateFormatter = make("HH:mm")
    static let hmCompact: DateFormatter = make("HHmm")
    static let monthDayWeek: DateFormatter = make("M월 d일 (E)")
    static let weekday: DateFormatter = make("E")
    static let monthDay: DateFormatter = make("M/d")

    static var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = seoul
        c.locale = Locale(identifier: "ko_KR")
        return c
    }()

    private static func make(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: "ko_KR")
        d.timeZone = seoul
        d.dateFormat = f
        return d
    }

    static func todayString(_ now: Date = Date()) -> String { day.string(from: now) }

    static func addDays(_ n: Int, to date: Date = Date()) -> Date {
        calendar.date(byAdding: .day, value: n, to: calendar.startOfDay(for: date)) ?? date
    }
}
