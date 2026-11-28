import Foundation

/// 에어코리아 실시간·예보·주간예보 (프롬프트 §2-1, §2-3)
enum AirService {
    static let realtimeBase = "https://apis.data.go.kr/B552584/ArpltnInforInqireSvc/getCtprvnRltmMesureDnsty"
    static let forecastBase = "https://apis.data.go.kr/B552584/ArpltnInforInqireSvc/getMinuDustFrcstDspth"
    static let weeklyBase = "https://apis.data.go.kr/B552584/ArpltnInforInqireSvc/getMinuDustWeekFrcstDspth"

    enum Grade: String, CaseIterable {
        case good = "좋음", normal = "보통", bad = "나쁨", veryBad = "매우나쁨"

        // §2-3 등급 → 대표값 (엔진 규칙 구간 안에 정확히 들어가는 값)
        var pm25: Double { [10, 25, 50, 90][index] }
        var pm10: Double { [20, 50, 100, 180][index] }
        var ozone: Double { [0.020, 0.060, 0.100, 0.160][index] }
        private var index: Int { Self.allCases.firstIndex(of: self)! }

        static func parse(_ s: String) -> Grade? {
            let t = s.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("매우") { return .veryBad }
            if t.hasPrefix("나쁨") || t == "높음" { return .bad }
            if t.hasPrefix("보통") || t == "낮음" { return .normal }
            if t.hasPrefix("좋음") { return .good }
            return nil
        }

        static func forPM25(_ v: Double) -> Grade { v <= 15 ? .good : v <= 35 ? .normal : v <= 75 ? .bad : .veryBad }
        static func forPM10(_ v: Double) -> Grade { v <= 30 ? .good : v <= 80 ? .normal : v <= 150 ? .bad : .veryBad }
        static func forOzone(_ v: Double) -> Grade { v <= 0.03 ? .good : v <= 0.09 ? .normal : v <= 0.15 ? .bad : .veryBad }
    }

    struct Realtime {
        var pm25: Double?
        var pm10: Double?
        var o3: Double?
        var station: String?
    }

    struct DayGrades {
        var pm25: Grade?
        var pm10: Grade?
        var o3: Grade?
    }

    static func fetchRealtime(sido: String, sigungu: String) async throws -> Realtime {
        let items = try await APIClient.items(realtimeBase, [
            "sidoName": sido, "returnType": "json", "numOfRows": "200", "pageNo": "1", "ver": "1.3",
        ])
        let key = sigungu.replacingOccurrences(of: "시", with: "").replacingOccurrences(of: "군", with: "").replacingOccurrences(of: "구", with: "")
        let matched = items.filter { item in
            guard let name = item.string("stationName"), !key.isEmpty else { return false }
            return name.contains(key) || (item.string("stationName").map { sigungu.contains($0) } ?? false)
        }
        let pool = matched.isEmpty ? items : matched
        func avg(_ k: String) -> Double? {
            let vals = pool.compactMap { $0.double(k) }
            return vals.isEmpty ? nil : vals.reduce(0, +) / Double(vals.count)
        }
        return Realtime(pm25: avg("pm25Value"), pm10: avg("pm10Value"), o3: avg("o3Value"),
                        station: matched.first?.string("stationName") ?? "\(sido) 평균")
    }

    /// "서울 : 보통,제주 : 좋음,..." 에서 권역 등급 찾기
    static func grade(in text: String, area: String) -> Grade? {
        let candidates = [area, "강원\(area)", area.replacingOccurrences(of: "강원", with: "")]
        for part in text.components(separatedBy: ",") {
            let kv = part.components(separatedBy: ":")
            guard kv.count == 2 else { continue }
            let name = kv[0].trimmingCharacters(in: .whitespaces)
            if candidates.contains(name) { return Grade.parse(kv[1]) }
        }
        return nil
    }

    /// 오늘 ~ +2일 예보 등급
    static func fetchForecast(area: String) async throws -> [String: DayGrades] {
        let items = try await APIClient.items(forecastBase, [
            "searchDate": DateFmt.todayString(), "returnType": "json", "numOfRows": "100", "pageNo": "1",
        ])
        // 같은 날짜·항목은 가장 최근 발표를 쓴다
        let sorted = items.sorted { ($0.string("dataTime") ?? "") < ($1.string("dataTime") ?? "") }
        var out: [String: DayGrades] = [:]
        for it in sorted {
            guard let code = it.string("informCode"), let day = it.string("informData"),
                  let text = it.string("informGrade"), let g = grade(in: text, area: area) else { continue }
            var d = out[day] ?? DayGrades()
            switch code {
            case "PM25": d.pm25 = g
            case "PM10": d.pm10 = g
            case "O3": d.o3 = g
            default: break
            }
            out[day] = d
        }
        return out
    }

    /// 초미세먼지 주간예보 (낮음/높음 2단계)
    static func fetchWeekly(area: String) async throws -> [String: Grade] {
        let items = try await APIClient.items(weeklyBase, [
            "searchDate": DateFmt.todayString(), "returnType": "json", "numOfRows": "10", "pageNo": "1",
        ])
        guard let it = items.max(by: { ($0.string("presnatnDt") ?? "") < ($1.string("presnatnDt") ?? "") }) else { return [:] }
        var out: [String: Grade] = [:]
        for n in ["One", "Two", "Three", "Four"] {
            guard let day = it.string("frcst\(n)Dt"), let text = it.string("frcst\(n)Cn") else { continue }
            let area2 = area.hasPrefix("경기") ? "경기" : area
            if let g = grade(in: text, area: area) ?? grade(in: text, area: area2) {
                out[day] = g
            }
        }
        return out
    }
}

/// 기상청 꽃가루농도위험지수 (제공 기간에만 조회)
enum PollenService {
    static let base = "https://apis.data.go.kr/1360000/HealthWthrIdxServiceV3/"

    static func activeKinds(month: Int) -> [String] {
        var kinds: [String] = []
        if (4...6).contains(month) { kinds += ["getOakPollenRiskIdxV3", "getPinePollenRiskIdxV3"] }
        if (8...10).contains(month) { kinds.append("getWeedsPollenRiskIdxV3") }
        return kinds
    }

    static func isSeason(_ date: Date = Date()) -> Bool {
        !activeKinds(month: DateFmt.calendar.component(.month, from: date)).isEmpty
    }

    /// 날짜 → 가장 높은 위험지수
    static func fetch(areaNos: [String]) async -> [String: PollenIndex] {
        let now = Date()
        let kinds = activeKinds(month: DateFmt.calendar.component(.month, from: now))
        guard !kinds.isEmpty else { return [:] }
        let h = DateFmt.calendar.component(.hour, from: now)
        let issue = h >= 18 ? "18" : (h >= 6 ? "06" : "18")
        let issueDay = h >= 6 ? now : DateFmt.addDays(-1, to: now)
        let time = DateFmt.compact.string(from: issueDay) + issue
        let baseDay = DateFmt.calendar.startOfDay(for: issueDay)

        var out: [String: PollenIndex] = [:]
        for kind in kinds {
            for area in areaNos {
                guard let it = try? await APIClient.items(base + kind, [
                    "pageNo": "1", "numOfRows": "10", "dataType": "JSON", "areaNo": area, "time": time,
                ]).first else { continue }
                let fields = ["today", "tomorrow", "dayaftertomorrow", "twodaysaftertomorrow"]
                for (i, f) in fields.enumerated() {
                    guard let v = it.double(f), let p = PollenIndex(kmaValue: Int(v)) else { continue }
                    let key = DateFmt.day.string(from: DateFmt.addDays(i, to: baseDay))
                    if let cur = out[key], PollenIndex.allCases.firstIndex(of: cur)! >= PollenIndex.allCases.firstIndex(of: p)! { continue }
                    out[key] = p
                }
                break  // 첫 번째로 성공한 지역 코드 사용
            }
        }
        return out
    }
}
