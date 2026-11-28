import Foundation

/// 기상청 단기·중기예보, 특보 (프롬프트 §2-1)
enum WeatherService {
    static let shortBase = "https://apis.data.go.kr/1360000/VilageFcstInfoService_2.0/getVilageFcst"
    static let midTaBase = "https://apis.data.go.kr/1360000/MidFcstInfoService/getMidTa"
    static let midLandBase = "https://apis.data.go.kr/1360000/MidFcstInfoService/getMidLandFcst"
    static let warnBase = "https://apis.data.go.kr/1360000/WthrWrnInfoService/getPwnStatus"

    // MARK: 단기예보

    struct ShortDay {
        var tmp: [(String, Double)] = []   // (HHmm, 기온)
        var reh: [(String, Double)] = []
        var wsd: [(String, Double)] = []
        var sky: [String: Int] = [:]
        var pty: [String: Int] = [:]
        var pop: [Int] = []
        var tmn: Double?
        var tmx: Double?
    }

    /// 발표 시각 계산 (발표 후 10분 이후 제공)
    static func latestBase(now: Date = Date()) -> (date: String, time: String) {
        let cal = DateFmt.calendar
        let bases = [2, 5, 8, 11, 14, 17, 20, 23]
        let shifted = now.addingTimeInterval(-15 * 60)
        let h = cal.component(.hour, from: shifted)
        if let b = bases.last(where: { $0 <= h }) {
            return (DateFmt.compact.string(from: shifted), String(format: "%02d00", b))
        }
        let yesterday = cal.date(byAdding: .day, value: -1, to: shifted)!
        return (DateFmt.compact.string(from: yesterday), "2300")
    }

    /// 오늘 최저·최고기온이 모두 들어있는 0200 발표 (없으면 전날 2300)
    static func morningBase(now: Date = Date()) -> (date: String, time: String) {
        let cal = DateFmt.calendar
        let shifted = now.addingTimeInterval(-15 * 60)
        if cal.component(.hour, from: shifted) >= 2 && cal.isDate(shifted, inSameDayAs: now) {
            return (DateFmt.compact.string(from: now), "0200")
        }
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        return (DateFmt.compact.string(from: yesterday), "2300")
    }

    static func fetchShort(nx: Int, ny: Int) async throws -> [String: ShortDay] {
        let morning = morningBase()
        let latest = latestBase()
        var bases = [morning]
        if latest != morning { bases.append(latest) }

        // (fcstDate, fcstTime, category) → value. 최신 발표가 덮어쓴다.
        var merged: [String: [String: [String: String]]] = [:]
        var anySuccess = false
        var lastError: Error?
        for b in bases {
            do {
                let items = try await APIClient.items(shortBase, [
                    "pageNo": "1", "numOfRows": "2000", "dataType": "JSON",
                    "base_date": b.date, "base_time": b.time, "nx": "\(nx)", "ny": "\(ny)",
                ])
                anySuccess = true
                for it in items {
                    guard let d = it.string("fcstDate"), let t = it.string("fcstTime"),
                          let c = it.string("category"), let v = it.string("fcstValue") else { continue }
                    merged[d, default: [:]][t, default: [:]][c] = v
                }
            } catch {
                lastError = error
            }
        }
        if !anySuccess { throw lastError ?? APIError.empty }

        var out: [String: ShortDay] = [:]
        for (d, times) in merged {
            var day = ShortDay()
            for (t, cats) in times.sorted(by: { $0.key < $1.key }) {
                if let v = cats["TMP"].flatMap(Double.init) { day.tmp.append((t, v)) }
                if let v = cats["REH"].flatMap(Double.init) { day.reh.append((t, v)) }
                if let v = cats["WSD"].flatMap(Double.init) { day.wsd.append((t, v)) }
                if let v = cats["SKY"].flatMap(Int.init) { day.sky[t] = v }
                if let v = cats["PTY"].flatMap(Int.init) { day.pty[t] = v }
                if let v = cats["POP"].flatMap(Int.init) { day.pop.append(v) }
                if let v = cats["TMN"].flatMap(Double.init) { day.tmn = v }
                if let v = cats["TMX"].flatMap(Double.init) { day.tmx = v }
            }
            out[d] = day
        }
        return out
    }

    /// 기상청 겨울철 체감온도 (기온 10℃ 이하, 풍속 1.3m/s 이상)
    static func windChill(tempC: Double, windMs: Double) -> Double? {
        let v = windMs * 3.6
        guard tempC <= 10, windMs >= 1.3 else { return nil }
        let p = pow(v, 0.16)
        return 13.12 + 0.6215 * tempC - 11.37 * p + 0.3965 * tempC * p
    }

    static func skyInfo(sky: Int?, pty: Int?) -> (icon: String, text: String) {
        switch pty ?? 0 {
        case 1: return ("cloud.rain.fill", "비")
        case 2: return ("cloud.sleet.fill", "비/눈")
        case 3: return ("cloud.snow.fill", "눈")
        case 4: return ("cloud.heavyrain.fill", "소나기")
        default: break
        }
        switch sky ?? 1 {
        case 3: return ("cloud.sun.fill", "구름많음")
        case 4: return ("cloud.fill", "흐림")
        default: return ("sun.max.fill", "맑음")
        }
    }

    static func skyInfo(text: String) -> (icon: String, text: String) {
        if text.contains("눈") && text.contains("비") { return ("cloud.sleet.fill", text) }
        if text.contains("눈") { return ("cloud.snow.fill", text) }
        if text.contains("소나기") { return ("cloud.heavyrain.fill", text) }
        if text.contains("비") { return ("cloud.rain.fill", text) }
        if text.contains("흐림") { return ("cloud.fill", text) }
        if text.contains("구름") { return ("cloud.sun.fill", text) }
        return ("sun.max.fill", text.isEmpty ? "맑음" : text)
    }

    static func makeDaily(date: String, short d: ShortDay) -> DailyForecast {
        var fc = DailyForecast(date: date)
        let temps = d.tmp.map(\.1)
        fc.tempMinC = d.tmn ?? temps.min()
        fc.tempMaxC = d.tmx ?? temps.max()
        fc.humidityMinPct = d.reh.map(\.1).min()
        fc.humidityMaxPct = d.reh.map(\.1).max()
        // 최저기온 시각 부근의 풍속으로 체감온도 계산
        if let tmin = fc.tempMinC {
            let coldest = d.tmp.min(by: { $0.1 < $1.1 })?.0 ?? "0600"
            let wind = d.wsd.first(where: { $0.0 == coldest })?.1 ?? d.wsd.map(\.1).max()
            fc.feelsLikeMinC = wind.flatMap { windChill(tempC: tmin, windMs: $0) }
        }
        let noonKey = d.sky.keys.sorted().first(where: { $0 >= "1200" }) ?? d.sky.keys.sorted().first
        let wetPty = d.pty.values.first(where: { $0 > 0 })
        let s = skyInfo(sky: noonKey.flatMap { d.sky[$0] }, pty: wetPty)
        fc.skyIcon = s.icon
        fc.skyText = s.text
        fc.rainChancePct = d.pop.max()
        fc.hourly = d.tmp.map { t, v in
            let hum = d.reh.first(where: { $0.0 == t })?.1
            return HourlyPoint(time: "\(t.prefix(2)):\(t.suffix(2))", tempC: v, humidity: hum)
        }
        return fc
    }

    // MARK: 중기예보

    static func midTmFc(now: Date = Date()) -> (tmFc: String, baseDate: Date) {
        let cal = DateFmt.calendar
        let h = cal.component(.hour, from: now), m = cal.component(.minute, from: now)
        let today = cal.startOfDay(for: now)
        if h > 18 || (h == 18 && m >= 15) {
            return (DateFmt.compact.string(from: now) + "1800", today)
        }
        if h > 6 || (h == 6 && m >= 15) {
            return (DateFmt.compact.string(from: now) + "0600", today)
        }
        let y = cal.date(byAdding: .day, value: -1, to: today)!
        return (DateFmt.compact.string(from: y) + "1800", y)
    }

    struct MidDay {
        var tmin: Double?
        var tmax: Double?
        var sky: String?
        var rain: Int?
    }

    static func fetchMid(tempRegId: String, landRegId: String) async throws -> [String: MidDay] {
        let (tmFc, baseDate) = midTmFc()
        var out: [String: MidDay] = [:]
        func key(_ n: Int) -> String { DateFmt.day.string(from: DateFmt.addDays(n, to: baseDate)) }

        var ok = false
        if let ta = try? await APIClient.items(midTaBase, ["pageNo": "1", "numOfRows": "10", "dataType": "JSON", "regId": tempRegId, "tmFc": tmFc]).first {
            ok = true
            for n in 3...10 {
                var d = out[key(n)] ?? MidDay()
                d.tmin = ta.double("taMin\(n)")
                d.tmax = ta.double("taMax\(n)")
                if d.tmin != nil || d.tmax != nil { out[key(n)] = d }
            }
        }
        if let land = try? await APIClient.items(midLandBase, ["pageNo": "1", "numOfRows": "10", "dataType": "JSON", "regId": landRegId, "tmFc": tmFc]).first {
            ok = true
            for n in 3...10 {
                var d = out[key(n)] ?? MidDay()
                d.sky = land.string("wf\(n)Pm") ?? land.string("wf\(n)")
                let rains = [land.double("rnSt\(n)Am"), land.double("rnSt\(n)Pm"), land.double("rnSt\(n)")].compactMap { $0 }
                d.rain = rains.max().map { Int($0) }
                if d.sky != nil || d.rain != nil || d.tmin != nil { out[key(n)] = d }
            }
        }
        if !ok { throw APIError.empty }
        return out
    }

    // MARK: 특보 (현재 발효 중) — 한파·황사만 사용

    struct Warnings {
        var coldWave = false
        var yellowDust = false
    }

    static func fetchWarnings(sidoShort: String, sidoFull: String) async -> Warnings? {
        guard let items = try? await APIClient.items(warnBase, ["pageNo": "1", "numOfRows": "10", "dataType": "JSON"]) else { return nil }
        let text = items.compactMap { $0.string("t6") ?? $0.string("t1") }.joined(separator: "\n")
        var w = Warnings()
        let names = [sidoShort, sidoFull, String(sidoFull.prefix(2))]
        for line in text.components(separatedBy: CharacterSet(charactersIn: "\no")) {
            let hit = names.contains { !$0.isEmpty && line.contains($0) }
            guard hit else { continue }
            if line.contains("한파") { w.coldWave = true }
            if line.contains("황사") { w.yellowDust = true }
        }
        return w
    }
}
