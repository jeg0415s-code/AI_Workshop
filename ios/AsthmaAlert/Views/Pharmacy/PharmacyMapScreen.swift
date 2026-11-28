import SwiftUI
import MapKit

/// 주변 약국 지도 (§5-6) — 문 연 약국 찾기 + 시연용 가상 재고
struct PharmacyMapScreen: View {
    @Environment(AppState.self) private var app
    @Environment(\.tabBarInset) private var tabBarInset
    @State private var camera: MapCameraPosition = .automatic
    @State private var center: CLLocationCoordinate2D?
    @State private var pharmacies: [Pharmacy] = []
    @State private var source = ""
    @State private var radius: Double = 1000
    @State private var openOnly = true
    @State private var nightOnly = false
    @State private var selected: Pharmacy?
    @State private var loading = true

    private var filtered: [Pharmacy] {
        pharmacies.filter { p in
            (!openOnly || p.isOpen() != false) && (!nightOnly || p.isNight)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Map(position: $camera, selection: Binding(get: { selected?.id }, set: { id in selected = pharmacies.first { $0.id == id } })) {
                UserAnnotation()
                ForEach(filtered) { p in
                    Marker(p.name, systemImage: "cross.fill", coordinate: p.coordinate)
                        .tint(p.isOpen() == true ? Color.riskSafe : .gray)
                        .tag(p.id)
                }
                if let c = center {
                    MapCircle(center: c, radius: radius)
                        .foregroundStyle(Color.accentColor.opacity(0.06))
                        .stroke(Color.accentColor.opacity(0.4), lineWidth: 1)
                }
            }
            .mapControls { MapUserLocationButton(); MapCompass() }
            .frame(maxHeight: .infinity)

            controls
        }
        .navigationTitle("주변 약국")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: radius) { await load() }
        .sheet(item: $selected) { p in
            PharmacySheet(pharmacy: p)
                .presentationDetents([.medium, .large])
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("반경", selection: $radius) {
                Text("500m").tag(500.0)
                Text("1km").tag(1000.0)
                Text("3km").tag(3000.0)
            }
            .pickerStyle(.segmented)
            HStack {
                Toggle("지금 영업 중", isOn: $openOnly).toggleStyle(.button)
                Toggle("야간 영업", isOn: $nightOnly).toggleStyle(.button)
                Spacer()
                if loading { ProgressView() }
            }
            .font(.footnote)
            if !loading && filtered.isEmpty {
                HStack {
                    Text("반경 \(radiusText) 안에 \(openOnly ? "영업 중인 " : "")약국이 없어요").font(.footnote)
                    Spacer()
                    if radius < 3000 { Button("반경 넓히기") { radius = radius < 1000 ? 1000 : 3000 }.font(.footnote.weight(.semibold)) }
                }
            } else if !loading {
                HScroll {
                    HStack(spacing: 8) {
                        ForEach(filtered.prefix(15)) { p in
                            Button { selected = p } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).font(.caption.weight(.semibold)).lineLimit(1)
                                    Text("\(p.distanceText) · \(p.isOpen() == true ? "영업 중" : p.isOpen() == false ? "영업 종료" : "시간 정보 없음")")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                .padding(10)
                                .frame(width: 140, alignment: .leading)
                                .background(Color.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Text("출처: \(source)").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 16 + tabBarInset)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: Radius.card, topTrailingRadius: Radius.card, style: .continuous)
                .fill(Color.surface)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private var radiusText: String { radius < 1000 ? "\(Int(radius))m" : "\(Int(radius / 1000))km" }

    private func load() async {
        loading = true
        defer { loading = false }
        var c = CLLocationCoordinate2D(latitude: app.currentRegion.lat, longitude: app.currentRegion.lon)
        if LocationService.shared.isAuthorized, let l = await LocationService.shared.currentLocation(precise: true) {
            c = l.coordinate
        }
        center = c
        camera = .region(MKCoordinateRegion(center: c, latitudinalMeters: radius * 2.6, longitudinalMeters: radius * 2.6))
        let res = await PharmacyService.nearby(c, radiusM: radius)
        pharmacies = res.list
        source = res.source
    }
}

struct PharmacySheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL
    let pharmacy: Pharmacy

    private struct StockItem: Identifiable {
        let id: String
        let name: String
        let prescription: Bool
    }

    /// 사용자의 처방약·물품
    private var stockItems: [StockItem] {
        let data = app.data
        var out = app.s.profile.activeMedications.map { m -> StockItem in
            // 항히스타민제 외 천식 약은 대부분 전문의약품
            let otc = m.categoryCode == "antihistamine"
            return StockItem(id: "med-\(m.medicationId ?? m.id)", name: m.displayName(data), prescription: !otc)
        }
        let buyable = ["kf94_mask", "spacer", "saline_rinse", "hand_sanitizer", "pulse_oximeter", "peak_flow_meter"]
        let todayItems = Set(app.today?.checklist.map(\.itemId) ?? [])
        for id in buyable where todayItems.contains(id) || id == "kf94_mask" {
            if let it = data.itemsById[id] { out.append(StockItem(id: "item-\(id)", name: it.nameKo, prescription: false)) }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(pharmacy.name).font(.title3.bold())
                            Spacer()
                            openBadge
                        }
                        Text(pharmacy.address).font(.footnote).foregroundStyle(.secondary)
                        Text("\(pharmacy.distanceText) · 오늘 \(pharmacy.hoursText)\(pharmacy.hoursAreMock ? " (시연용 가상 시간)" : "")")
                            .font(.footnote)
                    }
                    HStack {
                        if let phone = pharmacy.phone, let url = URL(string: "tel://\(phone.filter { $0.isNumber })") {
                            Button { openURL(url) } label: { Label("전화하기", systemImage: "phone.fill").frame(maxWidth: .infinity) }
                                .buttonStyle(.pill)
                        }
                        Button {
                            let item = MKMapItem(placemark: MKPlacemark(coordinate: pharmacy.coordinate))
                            item.name = pharmacy.name
                            item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                        } label: { Label("길찾기", systemImage: "figure.walk").frame(maxWidth: .infinity) }
                            .buttonStyle(.softPill)
                    }
                }

                Section {
                    Label("시연용 가상 재고입니다. 실제 재고는 전화로 확인하세요", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.riskCaution)
                    if stockItems.isEmpty {
                        Text("등록된 약·물품이 없어요").foregroundStyle(.secondary)
                    }
                    ForEach(stockItems) { s in
                        let level = MockStock.level(pharmacyId: pharmacy.id, itemKey: s.id)
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.name).font(.subheadline.weight(.medium))
                                Text(s.prescription ? "처방전이 필요해요" : "약국·편의점에서 구입할 수 있어요")
                                    .font(.caption2)
                                    .foregroundStyle(s.prescription ? Color.riskCaution : .secondary)
                            }
                            Spacer()
                            Label(level.label, systemImage: level.icon)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(level == .inStock ? Color.riskSafe : level == .low ? Color.riskCaution : .secondary)
                        }
                    }
                } header: {
                    Text("내 약·물품 재고")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder private var openBadge: some View {
        switch pharmacy.isOpen() {
        case .some(true):
            Text("영업 중").font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.riskSafe.opacity(0.18), in: Capsule()).foregroundStyle(Color.riskSafe)
        case .some(false):
            Text("영업 종료").font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.gray.opacity(0.18), in: Capsule()).foregroundStyle(.secondary)
        case .none:
            EmptyView()
        }
    }
}
