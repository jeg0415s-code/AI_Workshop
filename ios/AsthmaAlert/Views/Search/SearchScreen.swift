import SwiftUI
import CoreLocation
import MapKit

/// 지역 검색 (§5-5): 초성·자동완성, 최근 검색, 즐겨찾기
struct SearchScreen: View {
    @Environment(AppState.self) private var app
    @State private var query = ""
    @State private var geoResults: [SavedRegion] = []

    var body: some View {
        List {
            if query.isEmpty {
                if !app.s.favorites.isEmpty {
                    Section("즐겨찾기") {
                        ForEach(app.s.favorites) { r in link(r, star: true) }
                    }
                }
                if !app.s.recents.isEmpty {
                    Section("최근 검색") {
                        ForEach(app.s.recents) { r in link(r, star: app.isFavorite(r)) }
                    }
                }
                Section {
                    Text("시·군·구 이름이나 초성으로 검색하세요 (예: 해운대, ㄱㄴ)").font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                let local = RegionCatalog.search(query).map(\.saved)
                if local.isEmpty && geoResults.isEmpty {
                    Text("검색 결과가 없어요").foregroundStyle(.secondary)
                }
                ForEach(local) { r in link(r, star: app.isFavorite(r)) }
                if !geoResults.isEmpty {
                    Section("주소 검색") {
                        ForEach(geoResults) { r in link(r, star: false) }
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "전국 지역 검색")
        .task(id: query) { await geocode() }
        .canvasBackground()
        .navigationTitle("지역 검색")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func link(_ r: SavedRegion, star: Bool) -> some View {
        NavigationLink {
            RegionResultScreen(region: r)
        } label: {
            HStack {
                Image(systemName: star ? "star.fill" : "mappin.circle").foregroundStyle(star ? .yellow : .secondary)
                Text(r.name)
            }
        }
    }

    /// 지역표에 없을 때 주소 검색 (Apple 지오코딩)
    private func geocode() async {
        geoResults = []
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2, RegionCatalog.search(q).isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        let marks = (try? await CLGeocoder().geocodeAddressString(q, in: nil, preferredLocale: Locale(identifier: "ko_KR"))) ?? []
        geoResults = marks.compactMap { p in
            guard let loc = p.location, RegionCatalog.isInKorea(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude),
                  let near = RegionCatalog.nearest(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude) else { return nil }
            var r = near.saved
            r.lat = loc.coordinate.latitude
            r.lon = loc.coordinate.longitude
            let extra = [p.locality, p.subLocality, p.name].compactMap { $0 }.first { !r.name.contains($0) }
            if let extra { r.name += " \(extra)" }
            return r
        }
    }
}

/// 검색 지역 결과 — 메인 화면과 같은 구성 + 알림 지역 변경
struct RegionResultScreen: View {
    @Environment(AppState.self) private var app
    let region: SavedRegion
    @State private var bundle: ForecastBundle?
    @State private var results: [DayResult] = []
    @State private var loading = true

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if loading {
                    ProgressView("불러오는 중…").padding(.top, 60)
                } else if let today = results.first {
                    Card {
                        HStack {
                            RiskBadge(level: today.riskLevel, large: true)
                            Spacer()
                            if let fc = bundle?.days.first {
                                Image(systemName: fc.skyIcon).symbolRenderingMode(.multicolor).font(.largeTitle)
                            }
                        }
                        Text(MessageBuilder.main(today).title).font(.title3.bold())
                        Text(MessageBuilder.summaryLine(today)).font(.subheadline).foregroundStyle(.secondary)
                        Text("내 처방약·심각도 기준으로 판단했어요").font(.caption).foregroundStyle(.secondary)
                    }
                    weekCard
                    if let fc = bundle?.days.first { WeatherDetailCard(forecast: fc, station: bundle?.stationName) }

                    Button {
                        Task { await app.setAlertRegion(region) }
                    } label: {
                        Label("이 지역으로 알림 받기", systemImage: "bell.and.waves.left.and.right").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.pill)
                    .controlSize(.large)
                    .disabled(!app.s.useCurrentLocation && app.s.homeRegion.id == region.id)
                } else {
                    Text("날씨 정보를 불러올 수 없어요").padding(.top, 60)
                }
                DisclaimerFooter()
            }
            .padding(16)
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle(region.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { app.toggleFavorite(region) } label: {
                Image(systemName: app.isFavorite(region) ? "star.fill" : "star")
            }
            .accessibilityLabel(app.isFavorite(region) ? "즐겨찾기 해제" : "즐겨찾기")
        }
        .task {
            app.addRecent(region)
            if let b = await app.loadBundle(for: region) {
                bundle = b
                results = AppState.compute(b, profile: app.s.profile, demo: DemoSettings())
            }
            loading = false
        }
    }

    private var weekCard: some View {
        Card {
            SectionTitle(text: "이번 주")
            HScroll {
                HStack(spacing: 10) {
                    ForEach(results.prefix(7)) { r in
                        let fc = bundle?.days.first { $0.date == r.forecastDate }
                        NavigationLink {
                            DayDetailView(date: r.forecastDate, forecastOverride: fc, resultOverride: r)
                        } label: {
                            VStack(spacing: 6) {
                                Text(DateFmt.weekday.string(from: fc?.dateValue ?? Date())).font(.caption.weight(.semibold))
                                Image(systemName: fc?.skyIcon ?? "cloud").symbolRenderingMode(.multicolor)
                                RiskDot(level: r.riskLevel, size: 14)
                                Text(r.riskLevel.displayName).font(.caption2.bold()).foregroundStyle(r.riskLevel.color)
                            }
                            .frame(width: 54).padding(.vertical, 10)
                            .background(r.riskLevel.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// 지역 선택 (온보딩·메인 상단 지역 버튼) — 목록에서 고르거나 지도에서 움직여 고르기
struct RegionPickerView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    var showCurrentLocation = false
    var onPick: (SavedRegion) -> Void
    @State private var query = ""
    @State private var mode = 0   // 0 목록, 1 지도

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Chip(title: "목록에서 선택", icon: "list.bullet", selected: mode == 0) { mode = 0 }
                Chip(title: "지도에서 선택", icon: "map.fill", selected: mode == 1) { mode = 1 }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            if mode == 0 {
                list
            } else {
                MapRegionPicker(start: app.currentRegion, onPick: onPick)
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle("지역 선택")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
    }

    private var list: some View {
        List {
            if showCurrentLocation {
                Button {
                    Task {
                        _ = await LocationService.shared.requestPermission()
                        await app.useCurrentLocation()
                        dismiss()
                    }
                } label: {
                    Label("현재 위치 사용", systemImage: "location.fill").foregroundStyle(Color.ink)
                }
            }
            if query.isEmpty && !app.s.favorites.isEmpty {
                Section("즐겨찾기") {
                    ForEach(app.s.favorites) { r in Button(r.name) { onPick(r) }.foregroundStyle(Color.ink) }
                }
            }
            Section(query.isEmpty ? "전체 지역" : "검색 결과") {
                ForEach(query.isEmpty ? RegionCatalog.all.map(\.saved) : RegionCatalog.search(query).map(\.saved)) { r in
                    Button(r.name) { onPick(r) }.foregroundStyle(Color.ink)
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "시·군·구 검색")
        .scrollContentBackground(.hidden)
    }
}

/// 지도를 움직여 가운데 핀 위치의 지역을 고른다
struct MapRegionPicker: View {
    let start: SavedRegion
    var onPick: (SavedRegion) -> Void
    @State private var camera: MapCameraPosition = .automatic
    @State private var center: CLLocationCoordinate2D?
    @State private var nearest: CatalogRegion?
    @State private var placeName: String?
    @State private var geocodeTask: Task<Void, Never>?

    private var inKorea: Bool {
        guard let c = center else { return false }
        return RegionCatalog.isInKorea(lat: c.latitude, lon: c.longitude)
    }

    var body: some View {
        ZStack {
            Map(position: $camera) {
                UserAnnotation()
            }
            .mapControls { MapUserLocationButton(); MapCompass() }
            .onMapCameraChange(frequency: .onEnd) { ctx in
                update(ctx.region.center)
            }

            // 가운데 고정 핀
            VStack(spacing: 0) {
                IconBadge(systemName: "mappin", size: 44)
                Rectangle().fill(Color.ink).frame(width: 3, height: 14)
                Ellipse().fill(Color.black.opacity(0.2)).frame(width: 14, height: 5)
            }
            .offset(y: -30)
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            VStack {
                Spacer()
                VStack(alignment: .leading, spacing: 12) {
                    Text("지도를 움직여 핀을 원하는 곳에 놓으세요").font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        IconBadge(systemName: "location.north.fill", size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(inKorea ? (nearest?.saved.name ?? "지역 찾는 중…") : "국내 지역만 지원해요")
                                .font(.headline.weight(.bold))
                            if inKorea, let p = placeName { Text(p).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    Button {
                        guard let c = center, let n = nearest else { return }
                        var r = n.saved
                        r.lat = c.latitude
                        r.lon = c.longitude
                        if let p = placeName, !r.name.contains(p) { r.name += " \(p)" }
                        onPick(r)
                    } label: {
                        Label("이 위치로 선택", systemImage: "checkmark")
                    }
                    .buttonStyle(.pillWide)
                    .disabled(!inKorea || nearest == nil)
                }
                .padding(20)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .padding(16)
            }
        }
        .onAppear {
            let c = CLLocationCoordinate2D(latitude: start.lat, longitude: start.lon)
            camera = .region(MKCoordinateRegion(center: c, latitudinalMeters: 20000, longitudinalMeters: 20000))
            update(c)
        }
    }

    private func update(_ c: CLLocationCoordinate2D) {
        center = c
        nearest = RegionCatalog.isInKorea(lat: c.latitude, lon: c.longitude) ? RegionCatalog.nearest(lat: c.latitude, lon: c.longitude) : nil
        placeName = nil
        geocodeTask?.cancel()
        geocodeTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let loc = CLLocation(latitude: c.latitude, longitude: c.longitude)
            if let p = try? await CLGeocoder().reverseGeocodeLocation(loc, preferredLocale: Locale(identifier: "ko_KR")).first,
               !Task.isCancelled {
                placeName = p.subLocality ?? p.thoroughfare ?? p.locality
            }
        }
    }
}
