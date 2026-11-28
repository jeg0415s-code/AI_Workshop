import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Group {
            if app.s.onboardingDone {
                TabRoot()
            } else {
                OnboardingFlow()
            }
        }
        .toast(app.toast)
        .tint(Color.accentColor)
        .task {
            if app.s.onboardingDone { await app.bootstrap() }
        }
    }
}

enum AppTab: String, CaseIterable, Identifiable {
    case home, calendar, alerts, pharmacy, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "홈"
        case .calendar: "캘린더"
        case .alerts: "알림"
        case .pharmacy: "약국"
        case .settings: "설정"
        }
    }

    var icon: String {
        switch self {
        case .home: "house.fill"
        case .calendar: "calendar"
        case .alerts: "bell.fill"
        case .pharmacy: "cross.case.fill"
        case .settings: "person.crop.circle"
        }
    }
}

/// 하단 탭 구조 (시안의 Home · Reminders · … 탭바)
struct TabRoot: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        ZStack(alignment: .bottom) {
            Group {
                switch app.tab {
                case .home: MainView()
                case .calendar: NavigationStack { CalendarScreen().withRoutes() }
                case .alerts: NavigationStack { AlertSettingsScreen().withRoutes() }
                case .pharmacy: NavigationStack { PharmacyMapScreen().withRoutes() }
                case .settings: NavigationStack { SettingsScreen().withRoutes() }
                }
            }
            // 탭바 높이만큼 모든 스크롤 화면(이동한 화면 포함) 아래에 여백을 둔다
            .contentMargins(.bottom, TabBar.height, for: .scrollContent)
            .contentMargins(.bottom, TabBar.height, for: .scrollIndicators)
            .environment(\.tabBarInset, TabBar.height)

            TabBar(selected: $app.tab)
        }
        .ignoresSafeArea(.keyboard)
    }
}

struct TabBar: View {
    /// 탭바가 차지하는 높이 (홈 인디케이터 위쪽)
    static let height: CGFloat = 76
    @Binding var selected: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { t in
                Button {
                    withAnimation(.snappy) { selected = t }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: t.icon)
                            .font(.system(size: 19, weight: selected == t ? .bold : .regular))
                        Text(t.title).font(.caption2.weight(selected == t ? .bold : .regular))
                        Circle().fill(selected == t ? Color.accentColor : .clear).frame(width: 5, height: 5)
                    }
                    .foregroundStyle(selected == t ? Color.ink : Color.secondary.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.title)
                .accessibilityAddTraits(selected == t ? .isSelected : [])
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                .fill(Color.surface)
                .shadow(color: .black.opacity(0.06), radius: 14, y: -4)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

private struct TabBarInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// 스크롤이 아닌 화면(지도 등)이 탭바를 피할 때 쓰는 높이
    var tabBarInset: CGFloat {
        get { self[TabBarInsetKey.self] }
        set { self[TabBarInsetKey.self] = newValue }
    }
}

extension View {
    /// 탭마다 공통 화면 이동
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .day(let d): DayDetailView(date: d)
            case .search: SearchScreen()
            case .calendar: CalendarScreen()
            case .settings: SettingsScreen()
            case .pharmacy: PharmacyMapScreen()
            }
        }
    }
}
