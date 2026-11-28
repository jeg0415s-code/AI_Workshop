import SwiftUI

/// 온보딩 (프롬프트 §5-1)
struct OnboardingFlow: View {
    @Environment(AppState.self) private var app

    enum Step: Int, CaseIterable {
        case welcome, consent, age, location, meds, health, severity, items, alerts, done
    }

    @State private var step: Step = .welcome
    @State private var profile = UserProfile()
    @State private var alert = AlertSettings()
    @State private var estimate = SeverityEstimator.Result(level: 1, reasons: [])
    @State private var regionPicking = false

    var body: some View {
        VStack(spacing: 0) {
            if step != .welcome {
                ProgressView(value: Double(step.rawValue), total: Double(Step.allCases.count - 1))
                    .tint(.accentColor)
                    .padding(.horizontal)
                    .padding(.top, 8)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    content
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            footer
        }
        .background((step == .welcome ? Color.brand : Color.canvas).ignoresSafeArea())
        .sheet(isPresented: $regionPicking) {
            NavigationStack {
                RegionPickerView { r in
                    app.s.homeRegion = r
                    app.s.useCurrentLocation = false
                    regionPicking = false
                    go(.meds)
                }
            }
        }
    }

    // MARK: 단계별 화면

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: welcome
        case .consent: ConsentStep(consents: $profile.consents)
        case .age: ageStep
        case .location: locationStep
        case .meds:
            StepHeader(title: "처방받은 약을 등록해 주세요", subtitle: "병원에서 처방받은 약만 등록하세요. 앱은 약을 추천하지 않아요.")
            MedicationEditor(meds: $profile.medications)
        case .health: healthStep
        case .severity: severityStep
        case .items:
            StepHeader(title: "챙길 물품을 확인해 주세요", subtitle: "날씨에 따라 자동으로 골라드려요. 항상 챙기거나 빼고 싶은 물품만 바꿔주세요.")
            ItemOverrideEditor(overrides: $profile.itemOverrides, severity: profile.severityLevel, flags: Set(profile.flags.map(\.rawValue)))
        case .alerts:
            StepHeader(title: "언제 알려드릴까요?", subtitle: "알림 방식은 설정에서 언제든 바꿀 수 있어요.")
            AlertSettingsEditor(settings: $alert, demoOneMinute: false)
        case .done: doneStep
        }
    }

    private var welcome: some View {
        VStack(alignment: .center, spacing: 22) {
            Text("이번 주 날씨를 보고\n").font(.title.weight(.medium))
            + Text("챙길 약을 알려드려요").font(.title.weight(.heavy))
            ZStack {
                Doodles(symbols: ["wind", "leaf", "cloud", "sparkle", "pills", "sun.max"])
                    .scaleEffect(1.9)
                Image("AppIconImage")
                    .resizable()
                    .frame(width: 140, height: 140)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.ink, lineWidth: 3))
            }
            .frame(height: 230)
            VStack(spacing: 10) {
                welcomeRow("cloud.sun.fill", "이번 주 날씨와 미세먼지·꽃가루 확인")
                welcomeRow("bell.badge.fill", "천식이 악화되기 쉬운 날 미리 알림")
                welcomeRow("checklist", "그날 챙길 약·물품 체크리스트")
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Color.ink)
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }

    private func welcomeRow(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            IconBadge(systemName: icon, size: 40, fill: .surface, tint: .ink)
            Text(text).font(.subheadline.weight(.bold)).foregroundStyle(Color.onInk)
            Spacer()
        }
        .padding(10)
        .padding(.trailing, 8)
        .background(Color.ink, in: Capsule())
    }

    private var ageStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(title: "출생연도를 알려주세요", subtitle: "어린이·고령자에게 필요한 물품을 함께 알려드려요.")
            Picker("출생연도", selection: $profile.birthYear) {
                ForEach((1930...DateFmt.calendar.component(.year, from: Date())).reversed(), id: \.self) { y in
                    Text(verbatim: "\(y)년").tag(y)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 150)
            if profile.isMinor {
                Card {
                    Label("14세 미만은 보호자 동의가 필요해요", systemImage: "person.2.fill").font(.headline)
                    Text(Legal.guardian).font(.footnote).foregroundStyle(.secondary)
                    TextField("보호자 이름", text: $profile.guardianName)
                        .textFieldStyle(.roundedBorder)
                    Toggle("보호자로서 개인정보·건강정보 처리에 동의합니다", isOn: $profile.consents.guardian)
                }
            }
        }
    }

    private var locationStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(title: "현재 위치를 사용할까요?", subtitle: "현재 지역의 날씨·미세먼지와 주변 약국을 찾는 데만 쓰여요. 정밀 위치는 저장하지 않아요.")
            Image(systemName: "location.circle.fill")
                .font(.system(size: 80))
                .foregroundStyle(.tint)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            Button {
                Task {
                    _ = await LocationService.shared.requestPermission()
                    if LocationService.shared.isAuthorized {
                        app.s.useCurrentLocation = true
                        go(.meds)
                    } else {
                        regionPicking = true
                    }
                }
            } label: {
                Text("위치 권한 허용하기").frame(maxWidth: .infinity)
            }
            .buttonStyle(.pill)
            .controlSize(.large)
            Button("지역 직접 선택") { regionPicking = true }
                .frame(maxWidth: .infinity)
        }
    }

    private var healthStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(title: "몇 가지만 여쭤볼게요", subtitle: "챙길 물품을 더 정확히 고르는 데 쓰여요. 기기 안에만 저장돼요.")
            Card {
                Toggle("최근 4주간 밤에 천식으로 깬 날이 주 1회 이상 있었어요", isOn: $profile.health.nightWaking)
                Divider()
                Toggle("최근 1년간 천식으로 응급실에 가거나 입원했어요", isOn: $profile.health.erVisit)
                Divider()
                Toggle("알레르기 비염이 있어요", isOn: $profile.health.allergicRhinitis)
                Divider()
                Toggle("아나필락시스(심한 알레르기 쇼크)를 겪은 적이 있어요", isOn: $profile.health.anaphylaxis)
                Divider()
                Toggle("천식 행동계획에 경구 스테로이드가 있어요", isOn: $profile.health.ocsInPlan)
            }
        }
    }

    private var severityStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(title: "내 상태와 비슷한가요?", subtitle: "등록한 약과 답변으로 추정했어요. 다르면 직접 골라주세요.")
            SeverityPicker(selected: $profile.severityLevel, estimated: estimate.level)
            if !estimate.reasons.isEmpty {
                Card {
                    Text("추정 근거").font(.subheadline.weight(.semibold))
                    ForEach(estimate.reasons, id: \.self) { Text("• \($0)").font(.footnote).foregroundStyle(.secondary) }
                }
            }
            Label("정확한 중증도는 주치의와 상의하세요", systemImage: "stethoscope")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var doneStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(title: "준비가 끝났어요", subtitle: alert.summary())
            Card {
                Label("꼭 읽어주세요", systemImage: "info.circle.fill").font(.headline)
                Text(Legal.disclaimer).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 하단 버튼

    private var canProceed: Bool {
        switch step {
        case .consent:
            let c = profile.consents
            return c.terms && c.privacy && c.sensitive && c.location
        case .age:
            return !profile.isMinor || (profile.consents.guardian && !profile.guardianName.trimmingCharacters(in: .whitespaces).isEmpty)
        case .alerts:
            return alert.mode == .once || alert.isWindowValid
        default:
            return true
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if step == .meds && !profile.medications.contains(where: { ["saba", "ics_formoterol"].contains($0.categoryCode) }) {
                Label("완화제(벤토린·심비코트 등)를 등록하면 더 정확해요", systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(Color.riskCaution)
            }
            HStack {
                if step != .welcome && step != .location {
                    Button("이전") { back() }
                        .buttonStyle(.softPill)
                        .controlSize(.large)
                }
                if step != .location {
                    Button {
                        next()
                    } label: {
                        Text(nextTitle).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.pill)
                    .controlSize(.large)
                    .disabled(!canProceed)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private var nextTitle: String {
        switch step {
        case .welcome: "시작하기"
        case .alerts: "알림 허용하고 다음"
        case .done: "숨편한날 시작하기"
        default: "다음"
        }
    }

    private func go(_ s: Step) {
        withAnimation { step = s }
    }

    private func back() {
        if let prev = Step(rawValue: step.rawValue - 1) { go(prev == .location ? .age : prev) }
    }

    private func next() {
        switch step {
        case .consent:
            profile.consents.agreedAt = Date()
            go(.age)
        case .health:
            estimate = SeverityEstimator.estimate(medications: profile.medications, health: profile.health)
            profile.estimatedSeverity = estimate.level
            profile.severityLevel = estimate.level
            go(.severity)
        case .alerts:
            Task {
                _ = await NotificationManager.requestPermission()
                go(.done)
            }
        case .done:
            Task { await app.completeOnboarding(profile: profile, alert: alert) }
        default:
            if let n = Step(rawValue: step.rawValue + 1) { go(n) }
        }
    }
}

struct StepHeader: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title2.bold())
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

// MARK: - 약관 동의

struct ConsentStep: View {
    @Binding var consents: Consents
    @State private var showing: (String, String)?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(title: "약관에 동의해 주세요", subtitle: "모든 정보는 이 기기 안에만 저장돼요.")
            Card {
                Toggle(isOn: Binding(get: { allOn }, set: { v in
                    consents.terms = v; consents.privacy = v; consents.sensitive = v; consents.location = v
                })) {
                    Text("모두 동의").font(.headline)
                }
                Divider()
                row("이용약관 (필수)", Legal.terms, $consents.terms)
                row("개인정보 수집·이용 (필수)", Legal.privacy, $consents.privacy)
                row("건강정보(민감정보) 처리 (필수, 별도 동의)", Legal.sensitive, $consents.sensitive)
                row("위치정보 이용 (필수)", Legal.location, $consents.location)
            }
            Text(Legal.shortDisclaimer).font(.caption).foregroundStyle(.secondary)
        }
        .sheet(isPresented: Binding(get: { showing != nil }, set: { if !$0 { showing = nil } })) {
            if let s = showing {
                NavigationStack {
                    ScrollView { Text(s.1).padding() }
                        .navigationTitle(s.0)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { Button("닫기") { showing = nil } }
                }
            }
        }
    }

    private var allOn: Bool { consents.terms && consents.privacy && consents.sensitive && consents.location }

    private func row(_ title: String, _ text: String, _ binding: Binding<Bool>) -> some View {
        HStack {
            Toggle(isOn: binding) { Text(title).font(.subheadline) }
            Button("전문") { showing = (title, text) }
                .font(.caption)
                .buttonStyle(.softPill)
        }
    }
}

// MARK: - 심각도 선택

struct SeverityPicker: View {
    @Binding var selected: Int
    let estimated: Int?
    private let data = RuleData.shared

    var body: some View {
        VStack(spacing: 10) {
            ForEach(data.severityLevels) { lv in
                Button {
                    selected = lv.level
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: selected == lv.level ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(.tint)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\(lv.level)단계 · \(lv.nameKo)").font(.headline)
                                if estimated == lv.level {
                                    Text("추정").font(.caption2.bold())
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                                }
                            }
                            Text(lv.symptomDescription).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(selected == lv.level ? Color.accentColor : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
