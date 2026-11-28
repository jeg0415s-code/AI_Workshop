import SwiftUI
import Charts

/// 날짜 상세 (§5-3)
struct DayDetailView: View {
    @Environment(AppState.self) private var app
    let date: String
    /// 검색 지역처럼 다른 예보를 보여줄 때
    var forecastOverride: DailyForecast?
    var resultOverride: DayResult?

    var body: some View {
        let fc = forecastOverride ?? app.forecast(for: date)
        let r = resultOverride ?? app.result(for: date)
        ScrollView {
            VStack(spacing: 16) {
                if let r {
                    Card {
                        HStack {
                            RiskBadge(level: r.riskLevel, large: true)
                            Spacer()
                            if let fc { Image(systemName: fc.skyIcon).symbolRenderingMode(.multicolor).font(.largeTitle) }
                        }
                        let msg = MessageBuilder.main(r, dayLabel: date == DateFmt.todayString() ? "오늘" : "이날")
                        Text(msg.title).font(.title3.bold())
                        Text(msg.body).font(.subheadline).foregroundStyle(.secondary)
                        if fc?.isPartial == true {
                            Label("일부 정보로만 예측했어요 (기온·하늘 위주)", systemImage: "info.circle")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    Card {
                        SectionTitle(text: "위험 요인")
                        if r.matchedRules.isEmpty {
                            Text("감지된 위험 요인이 없어요").font(.subheadline).foregroundStyle(.secondary)
                        }
                        ForEach(r.sortedConditionCodes, id: \.self) { code in
                            let cond = app.data.conditions[code]
                            let level = r.conditions[code] ?? .moderate
                            HStack(alignment: .top, spacing: 10) {
                                RiskDot(level: level, size: 16)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.matchedRules.filter { $0.conditionCode == code }.map(\.labelKo).joined(separator: ", "))
                                        .font(.subheadline.weight(.semibold))
                                    Text("\(cond?.nameKo ?? code) — \(cond?.effect ?? "")").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    ChecklistCard(result: r, showMute: date == DateFmt.todayString())

                    if !r.warnings.isEmpty { WarningsCard(warnings: r.warnings) }
                } else {
                    Text("아직 예보가 없어요").font(.headline).padding(.top, 60)
                }

                if let fc {
                    if fc.hourly.count > 2 { HourlyChart(points: fc.hourly) }
                    WeatherDetailCard(forecast: fc)
                }

                Link(destination: URL(string: "tel://119")!) {
                    Label("119 전화", systemImage: "phone.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.softPill)
                .tint(Color.riskDanger)

                DisclaimerFooter()
            }
            .padding(16)
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle(DateFmt.monthDayWeek.string(from: DateFmt.day.date(from: date) ?? Date()))
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct HourlyChart: View {
    let points: [HourlyPoint]

    var body: some View {
        Card {
            SectionTitle(text: "시간대별 기온", trailing: "℃")
            Chart(points) { p in
                if let t = p.tempC {
                    LineMark(x: .value("시각", p.time), y: .value("기온", t))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Color.accentColor)
                    PointMark(x: .value("시각", p.time), y: .value("기온", t))
                        .symbolSize(18)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .chartXAxis {
                AxisMarks(values: points.enumerated().filter { $0.offset % max(1, points.count / 6) == 0 }.map(\.element.time))
            }
            .frame(height: 160)
        }
    }
}
