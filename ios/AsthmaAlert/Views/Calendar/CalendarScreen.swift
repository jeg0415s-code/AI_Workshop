import SwiftUI

/// 월간 캘린더 (§5-4). 앱 안의 캘린더이며 휴대폰 캘린더 앱과 연동하지 않는다.
struct CalendarScreen: View {
    @Environment(AppState.self) private var app
    @State private var month = DateFmt.calendar.date(from: DateFmt.calendar.dateComponents([.year, .month], from: Date()))!
    @State private var noForecastAlert = false

    private let cal = DateFmt.calendar
    private let weekdays = ["일", "월", "화", "수", "목", "금", "토"]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Card {
                    SectionTitle(text: "이번 주 요약")
                    let week = Array(app.results.prefix(7))
                    let c = week.filter { $0.riskLevel == .moderate }.count
                    let h = week.filter { $0.riskLevel == .high }.count
                    Text("이번 주 주의 \(c)일, 위험 \(h)일").font(.title3.bold())
                    if let next = app.results.first(where: { $0.riskLevel == .high }) {
                        Text("가장 가까운 위험일: \(DateFmt.monthDayWeek.string(from: DateFmt.day.date(from: next.forecastDate)!))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }

                Card {
                    HStack {
                        Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel("이전 달")
                        Spacer()
                        Text(monthTitle).font(.headline)
                        Spacer()
                        Button { shift(1) } label: { Image(systemName: "chevron.right") }
                            .accessibilityLabel("다음 달")
                    }
                    .padding(.bottom, 4)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                        ForEach(weekdays.indices, id: \.self) { i in
                            Text(weekdays[i]).font(.caption.weight(.semibold))
                                .foregroundStyle(i == 0 ? Color.riskDanger : i == 6 ? .blue : .secondary)
                        }
                        ForEach(Array(cells.enumerated()), id: \.offset) { _, d in
                            if let d { dayCell(d) } else { Color.clear.frame(height: 52) }
                        }
                    }

                    legend
                }

                DisclaimerFooter()
            }
            .padding(16)
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle("캘린더")
        .navigationBarTitleDisplayMode(.inline)
        .alert("아직 예보가 없어요", isPresented: $noForecastAlert) {
            Button("확인", role: .cancel) {}
        } message: {
            Text("예보는 오늘부터 최대 10일까지 제공돼요.")
        }
    }

    private var monthTitle: String {
        let c = cal.dateComponents([.year, .month], from: month)
        return "\(c.year!)년 \(c.month!)월"
    }

    private func shift(_ n: Int) {
        if let m = cal.date(byAdding: .month, value: n, to: month) { month = m }
    }

    private var cells: [Date?] {
        guard let range = cal.range(of: .day, in: .month, for: month) else { return [] }
        let firstWeekday = cal.component(.weekday, from: month) - 1
        var out: [Date?] = Array(repeating: nil, count: firstWeekday)
        for d in range {
            out.append(cal.date(byAdding: .day, value: d - 1, to: month))
        }
        return out
    }

    @ViewBuilder private func dayCell(_ d: Date) -> some View {
        let key = DateFmt.day.string(from: d)
        let today = DateFmt.todayString()
        let r = app.result(for: key)
        let fc = app.forecast(for: key)
        let past = key < today
        let level = r?.riskLevel ?? (past ? app.s.riskHistory[key] : nil)

        let content = VStack(spacing: 3) {
            Text("\(cal.component(.day, from: d))")
                .font(.subheadline.weight(key == today ? .bold : .regular))
                .foregroundStyle(level == nil && !past ? .secondary : .primary)
            if let level {
                RiskDot(level: level, size: 12).opacity(past ? 0.5 : 1)
            } else {
                Circle().fill(Color.secondary.opacity(0.15)).frame(width: 6, height: 6)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(key == today ? Color.accentColor.opacity(0.15) : (level?.color.opacity(past ? 0.04 : 0.1) ?? Color.clear))
        )
        .overlay {
            if fc?.isPartial == true {
                RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3])).foregroundStyle(.secondary.opacity(0.6))
            }
        }

        if r != nil {
            NavigationLink(value: Route.day(key)) { content }
                .buttonStyle(.plain)
                .accessibilityLabel("\(key) \(level?.displayName ?? "")")
        } else {
            Button { if !past { noForecastAlert = true } } label: { content }
                .buttonStyle(.plain)
                .accessibilityLabel("\(key) 예보 없음")
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                ForEach(RiskLevel.allCases, id: \.self) { l in
                    HStack(spacing: 4) { RiskDot(level: l, size: 12); Text(l.displayName).font(.caption) }
                }
            }
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 4).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3])).frame(width: 16, height: 12)
                Text("4일 이후는 예측 정확도가 낮아요").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 8)
    }
}
