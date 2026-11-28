import SwiftUI

// MARK: - 처방약 등록·관리 (§5-1 5단계, §5-7)

struct MedicationEditor: View {
    @Binding var meds: [UserMedication]
    @State private var query = ""
    @State private var custom = false
    @State private var editing: UserMedication?
    private let data = RuleData.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !meds.isEmpty {
                Card {
                    SectionTitle(text: "등록한 약", trailing: "\(meds.filter(\.active).count)개")
                    ForEach(meds) { m in
                        HStack(spacing: 12) {
                            Image(systemName: data.medCategories[m.categoryCode]?.formIcon ?? "pills.fill")
                                .foregroundStyle(.tint).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.displayName(data)).font(.subheadline.weight(.semibold))
                                    .strikethrough(!m.active)
                                Text(data.categoryName(m.categoryCode)).font(.caption).foregroundStyle(.secondary)
                                if let r = m.remainingDoses { Text("잔량 \(r)회").font(.caption2).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            Button { editing = m } label: { Image(systemName: "slider.horizontal.3") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("\(m.displayName(data)) 상세 설정")
                            Button(role: .destructive) { meds.removeAll { $0.id == m.id } } label: { Image(systemName: "minus.circle.fill") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("\(m.displayName(data)) 삭제")
                        }
                    }
                }
            }

            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("약 이름·성분 검색 (예: 벤토린, 심비코트)", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) } }
            }
            .padding(12)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            VStack(spacing: 8) {
                ForEach(results) { m in
                    let added = meds.contains { $0.medicationId == m.id }
                    Button {
                        if !added {
                            meds.append(UserMedication(medicationId: m.id, categoryCode: m.categoryCode))
                            if m.categoryCode == "ics_formoterol", let last = meds.last { editing = last }
                        }
                    } label: {
                        MedicationRow(med: m, added: added)
                    }
                    .buttonStyle(.plain)
                }
            }

            Button { custom = true } label: { Label("목록에 없어요 · 직접 입력", systemImage: "plus.circle") }
        }
        .sheet(isPresented: $custom) {
            CustomMedicationSheet { meds.append($0) }
        }
        .sheet(item: $editing) { m in
            MedicationDetailSheet(med: m) { updated in
                if let i = meds.firstIndex(where: { $0.id == updated.id }) { meds[i] = updated }
            }
        }
    }

    private var results: [Medication] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let list = data.medications
        guard !q.isEmpty else {
            // 검색 전에는 자주 쓰는 약 위주로
            let common = ["salbutamol", "budesonide_formoterol", "fluticasone_salmeterol", "fluticasone_vilanterol", "montelukast", "tiotropium"]
            return common.compactMap { id in list.first { $0.id == id } }
        }
        return list.filter { m in
            m.ingredientKo.lowercased().contains(q) || m.ingredientEn.lowercased().contains(q)
                || m.brandExamples.contains { $0.lowercased().contains(q) }
                || data.categoryName(m.categoryCode).lowercased().contains(q)
        }
    }
}

struct MedicationRow: View {
    let med: Medication
    let added: Bool
    private let data = RuleData.shared

    var body: some View {
        let cat = data.medCategories[med.categoryCode]
        HStack(spacing: 12) {
            Image(systemName: cat?.formIcon ?? "pills.fill")
                .font(.title3).foregroundStyle(.tint)
                .frame(width: 40, height: 40)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(med.brandExamples.isEmpty ? med.ingredientKo : "\(med.brandExamples.joined(separator: "·")) (\(med.ingredientKo))")
                    .font(.subheadline.weight(.semibold))
                Text("\(cat?.nameKo ?? "") · \(cat?.formName ?? "")").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                .foregroundStyle(added ? Color.riskSafe : Color.accentColor)
                .font(.title3)
        }
        .padding(10)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct CustomMedicationSheet: View {
    var onAdd: (UserMedication) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var category = "saba"
    private let data = RuleData.shared

    var body: some View {
        NavigationStack {
            Form {
                TextField("약 이름 (처방전에 적힌 대로)", text: $name)
                Picker("분류", selection: $category) {
                    ForEach(data.medCategoryList) { c in Text(c.nameKo).tag(c.code) }
                }
                Section { Text(data.medCategories[category]?.description ?? "").font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle("직접 입력")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("추가") {
                        onAdd(UserMedication(categoryCode: category, customName: name.trimmingCharacters(in: .whitespaces)))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct MedicationDetailSheet: View {
    @State var med: UserMedication
    var onSave: (UserMedication) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var hasRemaining = false
    @State private var remaining = 100
    @State private var hasExpiry = false
    @State private var expiry = Date()
    private let data = RuleData.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(med.displayName(data)).font(.headline)
                    Text(data.categoryName(med.categoryCode)).font(.footnote).foregroundStyle(.secondary)
                }
                if med.categoryCode == "ics_formoterol" {
                    Section("어떻게 사용하세요?") {
                        Picker("사용 방식", selection: $med.dailyUse) {
                            Text("필요할 때만").tag(false)
                            Text("매일 정해진 시간에").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                }
                Section("흡입기 잔량 (선택)") {
                    Toggle("잔량 기록", isOn: $hasRemaining)
                    if hasRemaining { Stepper("\(remaining)회", value: $remaining, in: 0...400, step: 5) }
                }
                Section("유효기간 (선택)") {
                    Toggle("유효기간 기록", isOn: $hasExpiry)
                    if hasExpiry { DatePicker("유효기간", selection: $expiry, displayedComponents: .date) }
                }
                Section { Toggle("현재 사용 중", isOn: $med.active) }
            }
            .navigationTitle("약 상세")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        med.remainingDoses = hasRemaining ? remaining : nil
                        med.expiresOn = hasExpiry ? DateFmt.day.string(from: expiry) : nil
                        onSave(med)
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let r = med.remainingDoses { hasRemaining = true; remaining = r }
                if let e = med.expiresOn, let d = DateFmt.day.date(from: e) { hasExpiry = true; expiry = d }
            }
        }
    }
}

// MARK: - 챙길 물품 (user_item_overrides)

struct ItemOverrideEditor: View {
    @Binding var overrides: [String: ItemOverride]
    let severity: Int
    let flags: Set<String>
    private let data = RuleData.shared

    private var relevant: [Item] {
        data.items.filter { it in
            (it.requiresFlag == nil || flags.contains(it.requiresFlag!)) && it.minSeverity <= max(severity, 1) + 1
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(relevant) { it in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(it.nameKo).font(.subheadline.weight(.semibold))
                            Text(it.purpose).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    Picker(it.nameKo, selection: Binding(
                        get: { overrides[it.id].map { $0.rawValue } ?? "auto" },
                        set: { v in overrides[it.id] = ItemOverride(rawValue: v) }
                    )) {
                        Text("자동").tag("auto")
                        Text("항상").tag("always")
                        Text("안 함").tag("never")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                .padding(12)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }
}

// MARK: - 알림 설정 (§4-1 + 요일별 시간)

struct AlertSettingsEditor: View {
    @Binding var settings: AlertSettings
    var demoOneMinute: Bool
    @State private var day = AlertSettings.weekdayIndex(of: Date())

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card {
                HStack(spacing: 12) {
                    IconBadge(systemName: settings.enabled ? "bell.fill" : "bell.slash.fill", size: 44)
                    Toggle(isOn: $settings.enabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("알림 받기").font(.headline.weight(.bold))
                            Text(settings.summary()).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if settings.enabled {
                // 방식 선택
                VStack(alignment: .leading, spacing: 10) {
                    Text("알림 방식").font(.headline.weight(.bold))
                    HStack(spacing: 8) {
                        Chip(title: "한 번만", icon: "bell", selected: settings.mode == .once) { settings.mode = .once }
                        Chip(title: "여러 번", icon: "bell.and.waves.left.and.right", selected: settings.mode == .repeat) { settings.mode = .repeat }
                    }
                    Text(settings.mode == .once
                         ? "정해진 시간에 하루 한 번 알려드려요."
                         : "시간대 안에서 정해진 주기마다 알려드려요. 챙긴 뒤 '오늘 알림 해제'를 누르면 그날은 더 오지 않아요.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                // 요일 선택
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("요일별 시간").font(.headline.weight(.bold))
                        Spacer()
                        Text("요일을 눌러 시간을 바꿔요").font(.caption).foregroundStyle(.secondary)
                    }
                    WeekdayStrip(settings: settings, selected: day) { i in withAnimation(.snappy) { day = i } }
                }

                dayEditor

                if settings.mode == .repeat {
                    Card {
                        Text("반복 주기 (모든 요일 공통)").font(.subheadline.weight(.bold))
                        HStack(spacing: 8) {
                            ForEach(AlertSettings.intervalOptions, id: \.self) { m in
                                Chip(title: m >= 60 ? "\(m / 60)시간" : "\(m)분", selected: settings.intervalMinutes == m) {
                                    settings.intervalMinutes = m
                                }
                            }
                        }
                        if demoOneMinute {
                            Label("시연 모드: 1분 주기가 켜져 있어 지금부터 1분마다 알림이 와요", systemImage: "wand.and.stars")
                                .font(.caption).foregroundStyle(Color.accentColor)
                        }
                    }
                }

                dayList
            }
        }
    }

    // 선택한 요일 편집 (시안의 검정 알약 행 느낌)
    private var dayEditor: some View {
        let name = AlertSettings.weekdayNames[day]
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("\(name)요일").font(.title3.weight(.heavy))
                Spacer()
                Toggle("\(name)요일 알림", isOn: $settings.days[day].enabled).labelsHidden()
            }
            if settings.days[day].enabled {
                if settings.mode == .once {
                    MinutePicker(title: "알림 시각", minute: $settings.days[day].onceMinute, step: 1)
                } else {
                    MinutePicker(title: "시작 시각", minute: $settings.days[day].startMinute, step: 1)
                    MinutePicker(title: "종료 시각", minute: $settings.days[day].endMinute, step: 1)
                    if !settings.days[day].isWindowValid {
                        Label("종료 시각은 시작 시각보다 늦어야 해요", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold)).foregroundStyle(Color.riskDanger)
                    }
                }
                Button {
                    settings.copyToAll(from: day)
                } label: {
                    Label("켜진 모든 요일에 똑같이 적용", systemImage: "square.on.square")
                }
                .buttonStyle(.softPillWide)
            } else {
                Text("\(name)요일에는 알림을 보내지 않아요").font(.subheadline).foregroundStyle(Color.ink.opacity(0.7))
            }
        }
        .padding(20)
        .background(Color.brand, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .foregroundStyle(Color.ink)
    }

    // 전체 요일 한눈에 보기
    private var dayList: some View {
        VStack(spacing: 8) {
            ForEach(0..<7, id: \.self) { i in
                let d = settings.days[i]
                let isSel = i == day
                Button { withAnimation(.snappy) { day = i } } label: {
                    HStack(spacing: 12) {
                        Text(AlertSettings.weekdayNames[i])
                            .font(.headline.weight(.bold))
                            .frame(width: 40, height: 40)
                            .background(isSel ? Color.surface : Color.ink.opacity(0.08), in: Circle())
                            .foregroundStyle(Color.ink)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(AlertSettings.weekdayNames[i])요일").font(.subheadline.weight(.bold))
                            Text(settings.dayText(d) == "끔" ? "알림 없음" : settings.dayText(d))
                                .font(.caption).opacity(0.7)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .frame(width: 34, height: 34)
                            .background(isSel ? Color.surface.opacity(0.2) : Color.ink.opacity(0.06), in: Circle())
                    }
                    .padding(10)
                    .foregroundStyle(isSel ? Color.onInk : Color.ink)
                    .background(isSel ? Color.ink : (d.enabled ? Color.surface : Color.surface.opacity(0.5)),
                                in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct MinutePicker: View {
    let title: String
    @Binding var minute: Int
    let step: Int

    var body: some View {
        DatePicker(title, selection: Binding(
            get: {
                DateFmt.calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
            },
            set: { d in
                let c = DateFmt.calendar.dateComponents([.hour, .minute], from: d)
                let raw = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                minute = (raw / step) * step
            }
        ), displayedComponents: .hourAndMinute)
        .environment(\.locale, Locale(identifier: "ko_KR"))
        .environment(\.timeZone, DateFmt.seoul)
    }
}
