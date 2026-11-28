import SwiftUI

// 디자인 시스템 — 연보라 메인 카드, 검정 원형 아이콘, 흰 둥근 카드, 알약 칩, 진행 링.
// 색은 Assets.xcassets 의 토큰(Brand, Ink, Canvas, Surface …)을 쓴다. 다크 모드 값 포함.

enum Radius {
    static let card: CGFloat = 28
    static let hero: CGFloat = 34
    static let tile: CGFloat = 20
}

extension RiskLevel {
    var color: Color {
        switch self {
        case .low: .riskSafe
        case .moderate: .riskCaution
        case .high: .riskDanger
        }
    }

    /// 주간 카드 배경 (시안의 연보라·주황·핑크 카드)
    var cardColor: Color {
        switch self {
        case .low: .brand
        case .moderate: .tangerine
        case .high: .orchid
        }
    }

    /// 색약 사용자를 위해 아이콘을 항상 함께 쓴다 (§3-2)
    var icon: String {
        switch self {
        case .low: "checkmark.circle.fill"
        case .moderate: "exclamationmark.triangle.fill"
        case .high: "exclamationmark.octagon.fill"
        }
    }
}

extension AirService.Grade {
    var color: Color {
        switch self {
        case .good: .riskSafe
        case .normal: .accentColor
        case .bad: .riskCaution
        case .veryBad: .riskDanger
        }
    }
}

// MARK: - 기본 요소

/// 검정 원 안의 흰 아이콘 (시안의 원형 배지)
struct IconBadge: View {
    let systemName: String
    var size: CGFloat = 44
    var fill: Color = .ink
    var tint: Color = .onInk

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(fill, in: Circle())
    }
}

/// 테두리가 있는 원형 버튼 (상단 뒤로가기·종 버튼)
struct CircleButton: View {
    let systemName: String
    var size: CGFloat = 46
    var badge = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.ink)
                .frame(width: size, height: size)
                .background(Color.surface, in: Circle())
                .overlay(Circle().stroke(Color.hairline, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if badge { Circle().fill(Color.riskDanger).frame(width: 9, height: 9).offset(x: -9, y: 9) }
                }
        }
        .buttonStyle(.plain)
    }
}

/// 검정 알약 버튼
struct PillButtonStyle: ButtonStyle {
    var fill: Color = .ink
    var fg: Color = .onInk
    var expand = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .frame(maxWidth: expand ? .infinity : nil)
            .foregroundStyle(fg)
            .background(fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

/// 흰 알약 버튼 (보조)
struct SoftPillButtonStyle: ButtonStyle {
    var expand = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: expand ? .infinity : nil)
            .foregroundStyle(Color.ink)
            .background(Color.surface, in: Capsule())
            .overlay(Capsule().stroke(Color.hairline, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
    static var pillWide: PillButtonStyle { PillButtonStyle(expand: true) }
}

extension ButtonStyle where Self == SoftPillButtonStyle {
    static var softPill: SoftPillButtonStyle { SoftPillButtonStyle() }
    static var softPillWide: SoftPillButtonStyle { SoftPillButtonStyle(expand: true) }
}

/// 선택 칩 (선택: 검정, 기본: 흰색)
struct Chip: View {
    let title: String
    var icon: String? = nil
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.footnote.weight(.semibold)) }
                Text(title).font(.footnote.weight(.semibold))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .foregroundStyle(selected ? Color.onInk : Color.ink)
            .background(selected ? Color.ink : Color.surface, in: Capsule())
            .overlay(Capsule().stroke(selected ? Color.clear : Color.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 진행 링 ("2/3")
struct ProgressRing: View {
    let done: Int
    let total: Int
    var size: CGFloat = 56
    var color: Color = .ink

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: 3)
            Circle()
                .trim(from: 0, to: total == 0 ? 0 : CGFloat(done) / CGFloat(total))
                .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(done)/\(total)").font(.system(size: size * 0.27, weight: .semibold)).foregroundStyle(color)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("\(total)개 중 \(done)개 챙김")
    }
}

/// 장식용 선 아이콘 (시안의 낙서 일러스트 느낌)
struct Doodles: View {
    var symbols: [String] = ["wind", "leaf", "cloud", "sparkle", "lungs", "drop"]
    var color: Color = .ink

    var body: some View {
        ZStack {
            ForEach(Array(symbols.enumerated()), id: \.offset) { i, s in
                Image(systemName: s)
                    .font(.system(size: [26, 18, 30, 14, 22, 16][i % 6], weight: .light))
                    .foregroundStyle(color.opacity(0.28))
                    .rotationEffect(.degrees(Double([-12, 18, 0, 25, -6, 10][i % 6])))
                    .offset(x: [0, -46, -20, 30, -70, 20][i % 6], y: [0, -30, 34, 40, 10, -46][i % 6])
            }
        }
        .accessibilityHidden(true)
    }
}

struct RiskBadge: View {
    let level: RiskLevel
    var large = false

    var body: some View {
        Label(level.displayName, systemImage: level.icon)
            .font(large ? .subheadline.weight(.bold) : .caption.weight(.semibold))
            .padding(.horizontal, large ? 14 : 9)
            .padding(.vertical, large ? 8 : 5)
            .background(Color.surface, in: Capsule())
            .foregroundStyle(level.color)
            .accessibilityLabel("위험도 \(level.displayName)")
    }
}

struct RiskDot: View {
    let level: RiskLevel
    var size: CGFloat = 10
    var body: some View {
        Image(systemName: level.icon)
            .font(.system(size: size))
            .foregroundStyle(level.color)
            .accessibilityLabel(level.displayName)
    }
}

struct Card<Content: View>: View {
    var fill: Color = .surface
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background(fill, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .shadow(color: .black.opacity(0.04), radius: 12, y: 4)
    }
}

struct SectionTitle: View {
    let text: String
    var trailing: String? = nil
    var body: some View {
        HStack {
            Text(text).font(.headline.weight(.bold))
            Spacer()
            if let trailing { Text(trailing).font(.caption.weight(.medium)).foregroundStyle(.secondary) }
        }
    }
}

/// 큰 제목 (시안의 "Check Your Learning Roadmap" 스타일)
struct BigTitle: View {
    let light: String
    let bold: String
    var body: some View {
        (Text(light + " ").font(.title2) + Text(bold).font(.title2.weight(.heavy)))
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color.onInk)
            .padding(.horizontal, 20).padding(.vertical, 14)
            .background(Color.ink, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
            .padding(.horizontal, 24)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

struct DisclaimerFooter: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Legal.shortDisclaimer)
                .font(.caption)
                .foregroundStyle(.secondary)
            Link(destination: URL(string: "tel://119")!) {
                Label("숨쉬기 매우 힘들면 119", systemImage: "phone.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.riskDanger)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }
}

extension View {
    func toast(_ text: String?) -> some View {
        overlay(alignment: .bottom) {
            if let text {
                ToastView(text: text).padding(.bottom, 110)
            }
        }
        .animation(.spring(duration: 0.35), value: text)
    }

    /// 화면 배경 + 목록 배경 숨김
    func canvasBackground() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Color.canvas.ignoresSafeArea())
    }
}

/// 가로 스크롤 — 탭바용 아래 여백이 가로 목록에 붙지 않게 한다
struct HScroll<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) { content }
            .contentMargins(.vertical, 0, for: .scrollContent)
            .contentMargins(.vertical, 0, for: .scrollIndicators)
    }
}
