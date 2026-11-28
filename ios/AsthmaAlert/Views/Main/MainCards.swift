import SwiftUI

// MARK: - 오늘 위험도 (연보라 메인 카드)

struct HeroRiskCard: View {
    @Environment(AppState.self) private var app
    let result: DayResult
    let forecast: DailyForecast?
    var onPharmacy: () -> Void

    var body: some View {
        let msg = MessageBuilder.main(result)
        let done = result.checklist.filter { app.isChecked($0.itemId, date: result.forecastDate) }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                IconBadge(systemName: forecast?.skyIcon ?? result.riskLevel.icon, size: 54, fill: .surface, tint: .ink)
                Spacer()
                ProgressRing(done: done, total: result.checklist.count)
            }
            HStack(spacing: 8) {
                RiskBadge(level: result.riskLevel, large: true)
                Text("오늘 · \(DateFmt.monthDayWeek.string(from: forecast?.dateValue ?? Date()))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.ink.opacity(0.65))
            }
            Text(msg.title)
                .font(.title2.weight(.heavy))
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(MessageBuilder.summaryLine(result))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.ink.opacity(0.7))
            HStack {
                if result.riskLevel != .low {
                    Button(action: onPharmacy) {
                        Label("주변 약국 보기", systemImage: "cross.case.fill")
                    }
                    .buttonStyle(.pill)
                }
                Spacer()
                if let fc = forecast {
                    Text(tempRange(fc)).font(.title3.weight(.bold)).foregroundStyle(Color.ink)
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottomTrailing) {
            Doodles().padding(.trailing, 70).padding(.bottom, 90)
        }
        .background(Color.brand, in: RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
    }

    private func tempRange(_ fc: DailyForecast) -> String {
        let lo = fc.tempMinC.map { "\(Int($0.rounded()))°" } ?? "-"
        let hi = fc.tempMaxC.map { "\(Int($0.rounded()))°" } ?? "-"
        return "\(lo) / \(hi)"
    }
}

// MARK: - 체크리스트 + 오늘 알림 해제

struct ChecklistCard: View {
    @Environment(AppState.self) private var app
    let result: DayResult
    var showMute = true

    var body: some View {
        let date = result.forecastDate
        let isToday = date == DateFmt.todayString()
        Card {
            SectionTitle(text: isToday ? "오늘 챙길 것" : "챙길 것", trailing: "\(checkedCount)/\(result.checklist.count)")
            if result.checklist.isEmpty {
                Text("등록된 약·물품이 없어요").font(.subheadline).foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                ForEach(result.checklist) { e in
                    let on = app.isChecked(e.itemId, date: date)
                    Button {
                        withAnimation(.snappy) { app.toggleCheck(e.itemId, date: date) }
                    } label: {
                        HStack(spacing: 12) {
                            IconBadge(systemName: icon(for: e), size: 42,
                                      fill: on ? Color.riskSafe : Color.ink,
                                      tint: on ? .white : .onInk)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(e.label).font(.subheadline.weight(.bold))
                                    .strikethrough(on)
                                    .foregroundStyle(on ? .secondary : Color.ink)
                                Text(e.reasons.filter { $0 != "알림 기준표" }.prefix(2).joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.title2)
                                .foregroundStyle(on ? Color.riskSafe : Color.hairline)
                        }
                        .padding(10)
                        .background(Color.canvas, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(e.label), \(on ? "챙김" : "안 챙김")")
                }
            }

            if showMute && isToday && app.s.alert.mode == .repeat && app.s.alert.enabled {
                muteSection
            }
        }
    }

    private func icon(for e: ChecklistEntry) -> String {
        if !e.medications.isEmpty { return "lungs.fill" }
        switch e.itemId {
        case "kf94_mask": return "facemask.fill"
        case "neck_warmer", "warm_outerwear": return "thermometer.snowflake"
        case "warm_water": return "cup.and.saucer.fill"
        case "peak_flow_meter", "pulse_oximeter": return "waveform.path.ecg"
        case "action_plan_card", "medical_id_card": return "person.text.rectangle"
        case "saline_rinse": return "drop.fill"
        case "sunglasses_hat": return "sunglasses.fill"
        case "hand_sanitizer": return "hands.sparkles.fill"
        default: return "bag.fill"
        }
    }

    private var checkedCount: Int {
        result.checklist.filter { app.isChecked($0.itemId, date: result.forecastDate) }.count
    }

    @ViewBuilder private var muteSection: some View {
        let end = app.todaySchedule.enabled ? app.todaySchedule.endMinute : -1
        let cal = DateFmt.calendar
        let nowMin = cal.component(.hour, from: Date()) * 60 + cal.component(.minute, from: Date())
        if app.isMutedToday {
            HStack {
                Label("오늘 알림 꺼짐", systemImage: "bell.slash.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button("다시 켜기") { Task { await app.unmuteToday() } }.buttonStyle(.softPill)
            }
        } else if nowMin <= end || (app.s.demo.unlocked && app.s.demo.oneMinuteInterval) {
            if app.allChecked(result) {
                Text("다 챙기셨네요! 오늘 남은 알림을 끌까요?").font(.footnote.weight(.semibold)).foregroundStyle(Color.riskSafe)
            }
            Button {
                Task { await app.muteToday() }
            } label: {
                Label("챙겼어요 · 오늘 알림 해제", systemImage: "bell.slash")
            }
            .buttonStyle(PillButtonStyle(fill: app.allChecked(result) ? .riskSafe : .ink,
                                         fg: app.allChecked(result) ? .white : .onInk, expand: true))
        }
    }
}

struct WarningsCard: View {
    let warnings: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(warnings, id: \.self) { w in
                Label(w, systemImage: "exclamationmark.circle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.riskCaution)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tangerine.opacity(0.14), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// MARK: - 이번 주 (시안의 컬러 카드)

struct WeekCards: View {
    @Environment(AppState.self) private var app
    let results: [DayResult]
    var onTap: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "이번 주", trailing: weekSummary)
            HScroll {
                HStack(spacing: 12) {
                    ForEach(results) { r in
                        let fc = app.forecast(for: r.forecastDate)
                        Button { onTap(r.forecastDate) } label: {
                            DayColorCard(result: r, forecast: fc)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(r.forecastDate) 위험도 \(r.riskLevel.displayName)")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var weekSummary: String {
        let c = results.filter { $0.riskLevel == .moderate }.count
        let h = results.filter { $0.riskLevel == .high }.count
        return "주의 \(c)일 · 위험 \(h)일"
    }
}

struct DayColorCard: View {
    let result: DayResult
    let forecast: DailyForecast?

    var body: some View {
        let date = forecast?.dateValue ?? DateFmt.day.date(from: result.forecastDate) ?? Date()
        let isToday = result.forecastDate == DateFmt.todayString()
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                IconBadge(systemName: forecast?.skyIcon ?? "cloud", size: 46)
                Spacer()
                Text(isToday ? "오늘" : DateFmt.weekday.string(from: date))
                    .font(.caption.weight(.bold))
                    .frame(width: 40, height: 40)
                    .overlay(Circle().stroke(Color.ink.opacity(0.5), lineWidth: 1.5))
            }
            Spacer(minLength: 0)
            Label(result.riskLevel.displayName, systemImage: result.riskLevel.icon)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.surface.opacity(0.85), in: Capsule())
                .foregroundStyle(result.riskLevel.color)
            Text(DateFmt.monthDay.string(from: date) + " " + (MessageBuilder.conditionNames(result).first ?? "맑은 날"))
                .font(.subheadline.weight(.heavy))
                .lineLimit(2)
            Text("\(forecast?.tempMinC.map { "\(Int($0.rounded()))°" } ?? "-") / \(forecast?.tempMaxC.map { "\(Int($0.rounded()))°" } ?? "-")\(forecast?.isPartial == true ? " · 일부 예측" : "")")
                .font(.caption.weight(.medium))
                .opacity(0.75)
        }
        .foregroundStyle(Color.ink)
        .padding(16)
        .frame(width: 168, height: 200, alignment: .topLeading)
        .background(result.riskLevel.cardColor, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

// MARK: - 알림 일정 카드 (언제든 수정)

struct AlertScheduleCard: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Card {
            HStack(spacing: 12) {
                IconBadge(systemName: app.s.alert.enabled ? "bell.fill" : "bell.slash.fill", size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text("알림 · \(app.s.alert.mode.title)").font(.headline.weight(.bold))
                    Text(app.s.alert.summary()).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Button("수정") { app.tab = .alerts }.buttonStyle(.softPill)
            }
            WeekdayStrip(settings: app.s.alert, selected: nil, compact: true) { _ in app.tab = .alerts }
        }
    }
}

/// 요일 선택 줄 (시안의 Sun–Sat 원형 아이콘 줄)
struct WeekdayStrip: View {
    let settings: AlertSettings
    var selected: Int?
    var compact = false
    var onTap: (Int) -> Void

    var body: some View {
        let today = AlertSettings.weekdayIndex(of: Date())
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let d = settings.days[i]
                Button { onTap(i) } label: {
                    VStack(spacing: 6) {
                        Text(AlertSettings.weekdayNames[i])
                            .font(.caption.weight(i == today ? .heavy : .medium))
                            .foregroundStyle(i == 0 ? Color.riskDanger : Color.ink)
                        ZStack {
                            if !settings.enabled || !d.enabled {
                                Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [3]))
                                    .foregroundStyle(.secondary)
                            } else {
                                Circle().fill(selected == i ? Color.tangerine : Color.ink)
                                Image(systemName: "bell.fill").font(.system(size: compact ? 11 : 13, weight: .bold))
                                    .foregroundStyle(selected == i ? Color.white : Color.onInk)
                            }
                        }
                        .frame(width: compact ? 30 : 36, height: compact ? 30 : 36)
                        if !compact {
                            Text(d.enabled && settings.enabled ? shortTime(d) : "끔")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(AlertSettings.weekdayNames[i])요일 \(settings.dayText(d))")
                .accessibilityAddTraits(selected == i ? .isSelected : [])
            }
        }
        .padding(.vertical, compact ? 10 : 14)
        .padding(.horizontal, 6)
        .background(compact ? Color.canvas : Color.surface, in: Capsule())
    }

    private func shortTime(_ d: DaySchedule) -> String {
        settings.mode == .once ? AlertSettings.timeText(d.onceMinute) : AlertSettings.timeText(d.startMinute)
    }
}

// MARK: - 상세 날씨

struct WeatherDetailCard: View {
    let forecast: DailyForecast
    var station: String?

    var body: some View {
        Card {
            SectionTitle(text: "상세 날씨", trailing: station)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                tile("기온", "\(fmt(forecast.tempMinC))° / \(fmt(forecast.tempMaxC))°", "thermometer.medium", nil)
                tile("체감 최저", forecast.feelsLikeMinC.map { "\(fmt($0))°" } ?? "-", "wind", nil)
                tile("습도", humidity, "humidity.fill", nil)
                tile("초미세먼지", pm25Text, "aqi.medium", forecast.pm25.map { AirService.Grade.forPM25($0) })
                tile("미세먼지", pm10Text, "aqi.low", forecast.pm10.map { AirService.Grade.forPM10($0) })
                tile("오존", forecast.ozonePpm.map { String(format: "%.3f", $0) } ?? "-", "sun.haze.fill", forecast.ozonePpm.map { AirService.Grade.forOzone($0) })
                tile("꽃가루", forecast.pollen?.displayName ?? (PollenService.isSeason(forecast.dateValue) ? "-" : "기간 아님"), "leaf.fill", nil)
                tile("하늘", forecast.skyText.isEmpty ? "-" : forecast.skyText, forecast.skyIcon, nil)
                tile("강수확률", forecast.rainChancePct.map { "\($0)%" } ?? "-", "umbrella.fill", nil)
            }
            if forecast.airFromGrade {
                Text("미세먼지는 예보 등급을 대표값으로 바꿔 판단했어요").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var humidity: String {
        guard let lo = forecast.humidityMinPct, let hi = forecast.humidityMaxPct else { return "-" }
        return "\(Int(lo))~\(Int(hi))%"
    }

    private var pm25Text: String {
        guard let v = forecast.pm25 else { return "-" }
        return forecast.airFromGrade ? AirService.Grade.forPM25(v).rawValue : "\(Int(v.rounded()))㎍"
    }

    private var pm10Text: String {
        guard let v = forecast.pm10 else { return "-" }
        return forecast.airFromGrade ? AirService.Grade.forPM10(v).rawValue : "\(Int(v.rounded()))㎍"
    }

    private func fmt(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))" } ?? "-" }

    private func tile(_ title: String, _ value: String, _ icon: String, _ grade: AirService.Grade?) -> some View {
        VStack(spacing: 6) {
            IconBadge(systemName: icon, size: 32, fill: grade?.color ?? .ink, tint: grade == nil ? .onInk : .white)
            Text(value).font(.subheadline.weight(.bold)).minimumScaleFactor(0.7).lineLimit(1)
            Text(grade.map { "\(title) · \($0.rawValue)" } ?? title).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.canvas, in: RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
    }
}
