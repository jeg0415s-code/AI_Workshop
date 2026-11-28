import SwiftUI

/// 설정 (§5-7)
struct SettingsScreen: View {
    @Environment(AppState.self) private var app
    @State private var versionTaps = 0
    @State private var confirmWipe = false

    var body: some View {
        List {
            Section("알림") {
                Button {
                    app.tab = .alerts
                } label: {
                    LabeledContent("알림 설정") {
                        Text(app.s.alert.enabled ? app.s.alert.mode.title : "꺼짐")
                    }
                }
                .foregroundStyle(Color.ink)
                Text(app.s.alert.enabled ? app.s.alert.summary() : "알림이 꺼져 있어요").font(.caption).foregroundStyle(.secondary)
            }

            Section("내 건강 정보") {
                NavigationLink("내 처방약 관리") { MedicationsScreen() }
                NavigationLink {
                    SeverityScreen()
                } label: {
                    LabeledContent("심각도") {
                        Text("\(app.s.profile.severityLevel)단계 · \(app.data.severity[app.s.profile.severityLevel]?.nameKo ?? "")")
                    }
                }
                NavigationLink("건강 질문 다시 하기") { HealthScreen() }
                NavigationLink("챙길 물품 관리") { ItemsScreen() }
            }

            Section("위치") {
                LabeledContent("알림 기준 지역", value: app.s.useCurrentLocation ? "현재 위치 (\(app.currentRegion.shortName))" : app.s.homeRegion.name)
                if !app.s.useCurrentLocation {
                    Button("현재 위치 사용하기") {
                        Task {
                            _ = await LocationService.shared.requestPermission()
                            await app.useCurrentLocation()
                        }
                    }
                }
            }

            Section("공공데이터 인증키") {
                NavigationLink {
                    APIKeyScreen()
                } label: {
                    LabeledContent("data.go.kr 인증키", value: APIClient.hasKey ? "등록됨" : "없음 (시연 데이터)")
                }
            }

            Section("약관·정보") {
                NavigationLink("면책 고지") { TextScreen(title: "면책 고지", text: Legal.disclaimer) }
                NavigationLink("개인정보 처리방침") { TextScreen(title: "개인정보 처리방침", text: Legal.privacy + "\n\n" + Legal.sensitive + "\n\n" + Legal.location) }
                NavigationLink("이용약관") { TextScreen(title: "이용약관", text: Legal.terms) }
                NavigationLink("데이터 출처") { TextScreen(title: "데이터 출처", text: Legal.sources) }
            }

            if app.s.demo.unlocked {
                Section("시연") {
                    NavigationLink { DemoScreen() } label: { Label("시연 모드", systemImage: "wand.and.stars") }
                }
            }

            Section {
                Button("내 데이터 모두 삭제", role: .destructive) { confirmWipe = true }
            } footer: {
                Text("기기에 저장된 약·증상·설정·알림이 모두 지워지고 처음 화면으로 돌아가요.")
            }

            Section {
                Button {
                    versionTaps += 1
                    if versionTaps >= 7 && !app.s.demo.unlocked {
                        app.s.demo.unlocked = true
                        app.showToast("시연 모드 메뉴가 열렸어요")
                    }
                } label: {
                    LabeledContent("버전", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                }
                .foregroundStyle(.primary)
            }
        }
        .canvasBackground()
        .navigationTitle("설정")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("모든 데이터를 삭제할까요?", isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("삭제하고 처음으로", role: .destructive) { app.wipeAll() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("되돌릴 수 없어요.")
        }
    }
}

/// 알림 설정 탭 — 언제든 방식·요일별 시간을 바꾸고 바로 저장 (§4-1)
struct AlertSettingsScreen: View {
    @Environment(AppState.self) private var app
    @State private var draft = AlertSettings()
    @State private var loaded = false
    @State private var saveTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                BigTitle(light: "요일마다 원하는 시간에", bold: "알림 받기")
                    .padding(.top, 4)
                if app.notificationStatus != .authorized && app.notificationStatus != .provisional {
                    Banner(icon: "bell.slash.fill", text: "알림 권한이 없어요", action: "권한 요청", tint: .riskCaution) {
                        Task { await app.requestNotificationPermission() }
                    }
                }
                AlertSettingsEditor(settings: $draft, demoOneMinute: app.s.demo.unlocked && app.s.demo.oneMinuteInterval)
                Label("바꾸면 바로 저장되고, 예약된 알림도 새로 맞춰져요", systemImage: "checkmark.seal")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle("알림")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if !loaded { draft = app.s.alert; loaded = true }
        }
        .onChange(of: draft) { old, new in
            guard loaded, new != app.s.alert else { return }
            // 시간 휠을 돌리는 동안 여러 번 저장하지 않도록 잠깐 기다렸다 저장
            saveTask?.cancel()
            let modeChanged = old.mode != new.mode
            saveTask = Task {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                guard !new.enabled || new.isWindowValid else { return }
                await app.updateAlertSettings(new)
                app.showToast(modeChanged ? "알림 방식을 바꾸고 다시 예약했어요" : "알림 설정을 저장했어요")
            }
        }
    }
}

struct MedicationsScreen: View {
    @Environment(AppState.self) private var app
    @State private var meds: [UserMedication] = []
    @State private var loaded = false
    @State private var suggest: SeverityEstimator.Result?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MedicationEditor(meds: $meds)
                if let s = suggest, s.level != app.s.profile.severityLevel {
                    Card {
                        Text("약이 바뀌어 심각도를 다시 추정했어요").font(.headline)
                        Text("추정: \(s.level)단계 · \(app.data.severity[s.level]?.nameKo ?? "") (현재 \(app.s.profile.severityLevel)단계)")
                            .font(.subheadline)
                        Button("추정값으로 바꾸기") {
                            var p = app.s.profile
                            p.severityLevel = s.level
                            p.estimatedSeverity = s.level
                            Task { await app.saveProfile(p) }
                        }
                        .buttonStyle(.softPill)
                    }
                }
            }
            .padding(16)
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle("내 처방약")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if !loaded { meds = app.s.profile.medications; loaded = true } }
        .onChange(of: meds) { _, new in
            var p = app.s.profile
            p.medications = new
            suggest = SeverityEstimator.estimate(medications: new, health: p.health)
            Task { await app.saveProfile(p) }
        }
    }
}

struct SeverityScreen: View {
    @Environment(AppState.self) private var app
    @State private var level = 1

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StepHeader(title: "내 상태와 비슷한 단계를 골라주세요", subtitle: "정확한 중증도는 주치의와 상의하세요.")
                SeverityPicker(selected: $level, estimated: app.s.profile.estimatedSeverity)
            }
            .padding(16)
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle("심각도")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { level = app.s.profile.severityLevel }
        .onChange(of: level) { _, v in
            var p = app.s.profile
            p.severityLevel = v
            Task { await app.saveProfile(p) }
        }
    }
}

struct HealthScreen: View {
    @Environment(AppState.self) private var app
    @State private var health = HealthAnswers()
    @State private var loaded = false

    var body: some View {
        Form {
            Toggle("최근 4주간 밤에 천식으로 깬 날이 주 1회 이상", isOn: $health.nightWaking)
            Toggle("최근 1년간 응급실 방문 또는 입원", isOn: $health.erVisit)
            Toggle("알레르기 비염", isOn: $health.allergicRhinitis)
            Toggle("아나필락시스 경험", isOn: $health.anaphylaxis)
            Toggle("행동계획에 경구 스테로이드 포함", isOn: $health.ocsInPlan)
            Section {
                let est = SeverityEstimator.estimate(medications: app.s.profile.medications, health: health)
                Text("이 답변으로 추정한 심각도: \(est.level)단계").font(.footnote)
            }
        }
        .canvasBackground()
        .navigationTitle("건강 질문")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if !loaded { health = app.s.profile.health; loaded = true } }
        .onChange(of: health) { _, h in
            var p = app.s.profile
            p.health = h
            p.estimatedSeverity = SeverityEstimator.estimate(medications: p.medications, health: h).level
            Task { await app.saveProfile(p) }
        }
    }
}

struct ItemsScreen: View {
    @Environment(AppState.self) private var app
    @State private var overrides: [String: ItemOverride] = [:]
    @State private var loaded = false

    var body: some View {
        ScrollView {
            ItemOverrideEditor(overrides: $overrides, severity: app.s.profile.severityLevel, flags: Set(app.s.profile.flags.map(\.rawValue)))
                .padding(16)
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle("챙길 물품")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if !loaded { overrides = app.s.profile.itemOverrides; loaded = true } }
        .onChange(of: overrides) { _, o in
            var p = app.s.profile
            p.itemOverrides = o.filter { $0.value == .always || $0.value == .never }
            Task { await app.saveProfile(p) }
        }
    }
}

struct APIKeyScreen: View {
    @Environment(AppState.self) private var app
    @State private var key = UserDefaults.standard.string(forKey: APIClient.keyDefaultsKey) ?? ""

    var body: some View {
        Form {
            Section {
                SecureField("일반 인증키 (Decoding 또는 Encoding)", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("저장하고 날씨 새로고침") {
                    UserDefaults.standard.set(key.trimmingCharacters(in: .whitespacesAndNewlines), forKey: APIClient.keyDefaultsKey)
                    Task {
                        await app.refresh(force: true)
                        app.showToast(APIClient.hasKey ? "인증키를 저장했어요" : "인증키를 지웠어요")
                    }
                }
            } footer: {
                Text("공공데이터포털(data.go.kr)에서 기상청 단기·중기예보, 기상특보, 꽃가루농도위험지수, 에어코리아 대기오염정보, 국립중앙의료원 약국정보를 활용 신청한 뒤 발급받은 인증키를 넣어주세요. 키는 이 기기에만 저장돼요. 키가 없으면 시연용 날씨를 보여드려요.")
            }
        }
        .canvasBackground()
        .navigationTitle("인증키")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct DemoScreen: View {
    @Environment(AppState.self) private var app
    @State private var demo = DemoSettings()
    @State private var loaded = false

    var body: some View {
        Form {
            Section {
                Toggle("가짜 날씨 사용", isOn: $demo.useMockWeather)
                if demo.useMockWeather || !APIClient.hasKey {
                    Picker("시나리오", selection: $demo.scenario) {
                        ForEach(DemoScenario.allCases) { Text($0.title).tag($0) }
                    }
                }
            } footer: { Text("API 대신 시연용 예보를 써요. 인증키가 없으면 항상 시연용 예보를 써요.") }

            Section("오늘 위험도 강제 설정") {
                Picker("오늘 위험도", selection: $demo.forcedRisk) {
                    Text("실제 판단").tag(RiskLevel?.none)
                    ForEach(RiskLevel.allCases, id: \.self) { Text($0.displayName).tag(RiskLevel?.some($0)) }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Toggle("알림 주기 1분 (지금부터 1분마다)", isOn: $demo.oneMinuteInterval)
            } footer: { Text("'여러 번' 방식에서만 동작해요. 지금부터 30분 동안 1분마다 알림이 와요.") }

            Section {
                Button("적용") { Task { await app.updateDemo(demo); app.showToast("시연 설정을 적용했어요") } }
                Button("5초 뒤 알림 보내기") {
                    Task {
                        guard let r = app.today else { return }
                        let m = MessageBuilder.main(r)
                        let cat = app.s.alert.mode == .repeat ? NotificationManager.categoryRepeat : NotificationManager.categoryOnce
                        await NotificationManager.sendNow(id: "demo-\(UUID().uuidString)", title: m.title, body: m.body,
                                                          date: r.forecastDate, after: 5, category: cat)
                        app.showToast("5초 뒤 알림이 와요. 홈 화면으로 나가 보세요")
                    }
                }
            }

            Section {
                Button("예보 캐시 초기화") {
                    app.s.forecastCache = [:]
                    Task { await app.refresh(force: true) }
                }
                Button("온보딩 다시 보기") { app.s.onboardingDone = false }
                Button("시연 메뉴 숨기기", role: .destructive) {
                    var d = DemoSettings()
                    d.unlocked = false
                    Task { await app.updateDemo(d) }
                }
            }
        }
        .canvasBackground()
        .navigationTitle("시연 모드")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if !loaded { demo = app.s.demo; loaded = true } }
    }
}

struct TextScreen: View {
    let title: String
    let text: String
    var body: some View {
        ScrollView { Text(text).font(.callout).padding(20).frame(maxWidth: .infinity, alignment: .leading) }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}
