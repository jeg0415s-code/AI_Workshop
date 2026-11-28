import Foundation

/// 여러 API 결과를 엔진 입력(DailyForecast) 11일치로 합친다 (§2-3).
struct ForecastBundle: Codable, Hashable {
    var regionId: String
    var days: [DailyForecast]
    var fetchedAt: Date
    var isMock: Bool
    var stationName: String?
    /// 일부 API 실패 안내 문구
    var notices: [String] = []
}

enum ForecastProvider {
    static let horizonDays = 11   // 오늘 ~ +10일

    static func fetch(region: SavedRegion) async throws -> ForecastBundle {
        let info = RegionCatalog.info(for: region)
        var notices: [String] = []

        async let shortTask = WeatherService.fetchShort(nx: info.gridNx, ny: info.gridNy)
        async let midTask = WeatherService.fetchMid(tempRegId: info.midTempRegId, landRegId: info.midLandRegId)
        async let realtimeTask = AirService.fetchRealtime(sido: info.airSidoName, sigungu: region.sigungu)
        async let airFcTask = AirService.fetchForecast(area: info.airForecastArea)
        async let weeklyTask = AirService.fetchWeekly(area: info.airForecastArea)
        async let pollenTask = PollenService.fetch(areaNos: info.pollenAreaNos)
        async let warnTask = WeatherService.fetchWarnings(sidoShort: info.airSidoName, sidoFull: region.sido)

        let short: [String: WeatherService.ShortDay]
        do { short = try await shortTask } catch {
            // 단기예보가 없으면 판단 자체가 어렵다 → 상위에서 캐시/시연 데이터로 처리
            throw error
        }
        let mid = (try? await midTask) ?? [:]
        if mid.isEmpty { notices.append("중기예보(4일 이후)를 불러오지 못했어요") }
        let realtime = try? await realtimeTask
        let airFc = (try? await airFcTask) ?? [:]
        let weekly = (try? await weeklyTask) ?? [:]
        if realtime == nil && airFc.isEmpty { notices.append("미세먼지 정보를 불러오지 못했어요") }
        let pollen = await pollenTask
        let warn = await warnTask

        let today = DateFmt.todayString()
        var days: [DailyForecast] = []
        for n in 0..<horizonDays {
            let date = DateFmt.day.string(from: DateFmt.addDays(n))
            var fc: DailyForecast
            if let s = short[date.replacingOccurrences(of: "-", with: "")], !s.tmp.isEmpty {
                fc = WeatherService.makeDaily(date: date, short: s)
            } else if let m = mid[date] {
                fc = DailyForecast(date: date)
                fc.tempMinC = m.tmin
                fc.tempMaxC = m.tmax
                let sky = WeatherService.skyInfo(text: m.sky ?? "")
                fc.skyIcon = sky.icon
                fc.skyText = sky.text
                fc.rainChancePct = m.rain
                fc.isPartial = true
            } else {
                continue
            }

            // 대기질: 오늘은 실시간, 이후는 예보 등급 → 대표값
            if date == today, let rt = realtime, rt.pm25 != nil || rt.pm10 != nil {
                fc.pm25 = rt.pm25
                fc.pm10 = rt.pm10
                fc.ozonePpm = rt.o3
            } else if let g = airFc[date] {
                fc.pm25 = g.pm25?.pm25
                fc.pm10 = g.pm10?.pm10
                fc.ozonePpm = g.o3?.ozone
                fc.airFromGrade = true
                fc.airGradeText = g.pm25?.rawValue ?? g.pm10?.rawValue
            } else if let g = weekly[date] {
                fc.pm25 = g.pm25
                fc.airFromGrade = true
                fc.airGradeText = g == .bad ? "높음" : "낮음"
            }
            if date == today, fc.pm25 == nil, let g = airFc[date] {
                fc.pm25 = g.pm25?.pm25
                fc.pm10 = g.pm10?.pm10
            }

            fc.pollen = pollen[date]

            if date == today, let w = warn {
                fc.yellowDust = w.yellowDust
                if w.coldWave { fc.warnings.append("cold_wave") }
            }
            days.append(fc)
        }

        if days.isEmpty { throw APIError.empty }
        return ForecastBundle(regionId: region.id, days: days, fetchedAt: Date(), isMock: false,
                              stationName: realtime?.station, notices: notices)
    }
}

// MARK: - 시연용 가짜 날씨 (§5-8)

enum MockForecasts {
    static func bundle(region: SavedRegion, scenario: DemoScenario) -> ForecastBundle {
        let patterns: [DemoScenario: [String]] = [
            .safe:    ["s", "s", "s", "s", "s", "s", "s", "s", "s", "s", "s"],
            .caution: ["c", "c", "s", "c", "s", "c", "c", "s", "s", "c", "s"],
            .danger:  ["d", "d", "c", "d", "c", "d", "s", "d", "c", "s", "s"],
            .mixed:   ["c", "d", "s", "s", "c", "s", "d", "s", "c", "s", "s"],
        ]
        let p = patterns[scenario] ?? patterns[.mixed]!
        let days = p.enumerated().map { i, kind in day(offset: i, kind: kind) }
        return ForecastBundle(regionId: region.id, days: days, fetchedAt: Date(), isMock: true,
                              stationName: "시연용 가상 측정소", notices: [])
    }

    static func day(offset: Int, kind: String) -> DailyForecast {
        let date = DateFmt.day.string(from: DateFmt.addDays(offset))
        var fc = DailyForecast(date: date)
        let partial = offset >= 4
        switch kind {
        case "d":
            // 초미세먼지 매우나쁨 + 추위
            fc.tempMinC = -6; fc.tempMaxC = 3; fc.feelsLikeMinC = -11
            fc.humidityMinPct = 25; fc.humidityMaxPct = 55
            fc.pm25 = 82; fc.pm10 = 120; fc.ozonePpm = 0.02
            fc.skyIcon = "cloud.fill"; fc.skyText = "흐림"; fc.rainChancePct = 20
        case "c":
            // 초미세먼지 나쁨
            fc.tempMinC = 6; fc.tempMaxC = 13; fc.feelsLikeMinC = nil
            fc.humidityMinPct = 40; fc.humidityMaxPct = 70
            fc.pm25 = 48; fc.pm10 = 70; fc.ozonePpm = 0.03
            fc.skyIcon = "cloud.sun.fill"; fc.skyText = "구름많음"; fc.rainChancePct = 10
        default:
            fc.tempMinC = 9; fc.tempMaxC = 16
            fc.humidityMinPct = 45; fc.humidityMaxPct = 65
            fc.pm25 = 12; fc.pm10 = 25; fc.ozonePpm = 0.025
            fc.skyIcon = "sun.max.fill"; fc.skyText = "맑음"; fc.rainChancePct = 0
        }
        if partial {
            fc.humidityMinPct = nil; fc.humidityMaxPct = nil; fc.feelsLikeMinC = nil
            fc.ozonePpm = nil
            fc.isPartial = true
            if kind == "d" { fc.tempMinC = 1; fc.tempMaxC = 14 }   // 일교차로만 판단
            if offset >= 7 { fc.pm25 = nil; fc.pm10 = nil }
            else { fc.airFromGrade = true }
        }
        if !partial {
            fc.hourly = stride(from: 0, to: 24, by: 3).map { h in
                let t = (fc.tempMinC ?? 0) + ((fc.tempMaxC ?? 0) - (fc.tempMinC ?? 0)) * sin(Double(max(0, h - 5)) / 19.0 * .pi)
                return HourlyPoint(time: String(format: "%02d:00", h), tempC: (t * 10).rounded() / 10,
                                   humidity: fc.humidityMaxPct.map { $0 - Double(h) })
            }
        }
        return fc
    }
}
