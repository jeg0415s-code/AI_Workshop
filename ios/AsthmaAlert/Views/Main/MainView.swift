import SwiftUI

enum Route: Hashable {
    case day(String)
    case calendar
    case search
    case settings
    case pharmacy
}

enum HomeSection: String, CaseIterable, Identifiable {
    case checklist, week, weather
    var id: String { rawValue }
    var title: String {
        switch self {
        case .checklist: "챙길 것"
        case .week: "이번 주"
        case .weather: "날씨"
        }
    }
    var icon: String {
        switch self {
        case .checklist: "checklist"
        case .week: "calendar"
        case .weather: "cloud.sun.fill"
        }
    }
}

/// 메인 화면 (§5-2) — 시안 스타일: 인사 헤더, 검색 알약, 연보라 메인 카드, 칩, 컬러 카드
struct MainView: View {
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var path: [Route] = []
    @State private var regionSheet = false
    @State private var section: HomeSection = .checklist

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    searchPill
                    banners
                    if let r = app.today {
                        HeroRiskCard(result: r, forecast: app.todayForecast) { app.tab = .pharmacy }
                        chips
                        switch section {
                        case .checklist:
                            ChecklistCard(result: r)
                            if !r.warnings.isEmpty { WarningsCard(warnings: r.warnings) }
                        case .week:
                            WeekCards(results: Array(app.results.prefix(7))) { path.append(.day($0)) }
                        case .weather:
                            if let fc = app.todayForecast {
                                WeatherDetailCard(forecast: fc, station: app.bundle?.stationName)
                            }
                        }
                        AlertScheduleCard()
                    } else if app.isLoading {
                        ProgressView("날씨를 불러오는 중…").frame(maxWidth: .infinity).padding(.top, 80)
                    } else {
                        emptyState
                    }
                    footer
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Color.canvas.ignoresSafeArea())
            .refreshable { await app.refresh(force: true) }
            .toolbar(.hidden, for: .navigationBar)
            .withRoutes()
            .sheet(isPresented: $regionSheet) {
                NavigationStack {
                    RegionPickerView(showCurrentLocation: true) { r in
                        regionSheet = false
                        Task { await app.setAlertRegion(r) }
                    }
                }
            }
        }
        .onAppear(perform: consumeDeepLink)
        .onChange(of: app.deepLinkDate) { _, _ in consumeDeepLink() }
    }

    private func consumeDeepLink() {
        if let d = app.deepLinkDate {
            path = [.day(d)]
            app.deepLinkDate = nil
        }
    }

    // MARK: 헤더 — 왼쪽 인사·지역 선택, 오른쪽 알림·캘린더

    private var header: some View {
        HStack(spacing: 12) {
            Image("AppIconImage")
                .resizable()
                .frame(width: 52, height: 52)
                .clipShape(Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("안녕하세요 👋").font(.headline.weight(.bold)).foregroundStyle(Color.ink)
                Button { regionSheet = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: app.s.useCurrentLocation ? "location.fill" : "mappin.and.ellipse").font(.caption2)
                        Text(app.currentRegion.shortName).font(.caption.weight(.semibold))
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(.secondary)
                }
                .accessibilityLabel("지역 선택, 현재 \(app.currentRegion.name)")
            }
            Spacer()
            CircleButton(systemName: "bell", badge: app.pendingTodayCount > 0 && !app.isMutedToday) { app.tab = .alerts }
                .accessibilityLabel("알림 설정")
            CircleButton(systemName: "calendar") { app.tab = .calendar }
                .accessibilityLabel("캘린더")
        }
        .padding(.top, 8)
    }

    private var searchPill: some View {
        Button { path.append(.search) } label: {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.body.weight(.semibold))
                Text("전국 지역 날씨 검색").font(.subheadline)
                Spacer()
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 15)
            .background(Color.surface, in: Capsule())
            .overlay(Capsule().stroke(Color.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("지역 검색")
    }

    private var chips: some View {
        HScroll {
            HStack(spacing: 8) {
                ForEach(HomeSection.allCases) { s in
                    Chip(title: s.title, icon: s.icon, selected: section == s) {
                        withAnimation(.snappy) { section = s }
                    }
                }
            }
        }
    }

    // MARK: 배너 (§6 예외 처리)

    @ViewBuilder private var banners: some View {
        if app.notificationStatus == .denied {
            Banner(icon: "bell.slash.fill", text: "알림이 꺼져 있어요. 체크리스트는 앱에서 계속 볼 수 있어요.", action: "설정 열기", tint: .riskCaution) {
                openURL(URL(string: UIApplication.openSettingsURLString)!)
            }
        }
        if app.s.useCurrentLocation && LocationService.shared.isDenied {
            Banner(icon: "location.slash.fill", text: "위치 권한을 켜면 더 정확해요", action: "설정 열기", tint: .accentColor) {
                openURL(URL(string: UIApplication.openSettingsURLString)!)
            }
        }
        if app.usingMock {
            Banner(icon: "wand.and.stars", text: APIClient.hasKey ? "시연용 가짜 날씨를 보고 있어요" : "공공데이터 인증키가 없어 시연용 날씨를 보여드려요", action: nil, tint: .accentColor) {}
        }
        if let e = app.errorMessage {
            Banner(icon: app.isOffline ? "wifi.slash" : "exclamationmark.triangle.fill", text: e, action: "다시 시도", tint: .gray) {
                Task { await app.refresh(force: true) }
            }
        }
        if let notices = app.bundle?.notices, !notices.isEmpty, !app.usingMock {
            ForEach(notices, id: \.self) { n in
                Banner(icon: "info.circle", text: n, action: nil, tint: .gray) {}
            }
        }
        if app.s.alert.mode == .repeat && app.pendingTodayCount > 0 && !app.isMutedToday {
            Banner(icon: "bell.badge", text: "오늘 알림 \(app.pendingTodayCount)개가 남았어요", action: "오늘 알림 해제", tint: .accentColor) {
                Task { await app.muteToday() }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            IconBadge(systemName: "cloud.sun", size: 72)
            Text("날씨 정보를 불러올 수 없어요").font(.headline)
            Text("항상 휴대하는 물품만 챙겨주세요.").font(.subheadline).foregroundStyle(.secondary)
            Button("다시 시도") { Task { await app.refresh(force: true) } }.buttonStyle(.pill)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let b = app.bundle {
                Text("\(b.isMock ? "시연용 데이터" : "기상청·에어코리아") · \(DateFmt.monthDayWeek.string(from: b.fetchedAt)) \(DateFmt.hm.string(from: b.fetchedAt)) 업데이트")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            DisclaimerFooter()
        }
        .padding(.top, 8)
    }
}

struct Banner: View {
    let icon: String
    let text: String
    let action: String?
    let tint: Color
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: icon, size: 34, fill: tint.opacity(0.16), tint: tint)
            Text(text).font(.footnote.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
            if let action {
                Button(action, action: onTap)
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .foregroundStyle(Color.onInk)
                    .background(Color.ink, in: Capsule())
                    .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
