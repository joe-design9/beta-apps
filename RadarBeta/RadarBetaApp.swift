import Foundation
import SwiftUI

@main
struct RadarBetaApp: App {
    var body: some Scene {
        WindowGroup {
            RadarHome()
                .preferredColorScheme(.dark)
        }
    }
}

struct Invitation: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let categories: [String]
    let iconURL: String?
    let summary: String?
    let releaseNotes: String?
    let archived: Bool?

    var safeIconURL: URL? {
        guard let iconURL, let url = URL(string: iconURL), url.scheme == "https",
              let host = url.host, host == "mzstatic.com" || host.hasSuffix(".mzstatic.com"),
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        return url
    }

    var descriptionText: String {
        guard let summary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return "Für diese Beta ist keine öffentliche App-Beschreibung hinterlegt." }
        return summary
    }
    var joinURL: URL? {
        guard id.range(of: "^[A-Za-z0-9]{8}$", options: .regularExpression) != nil else { return nil }
        return URL(string: "https://testflight.apple.com/join/" + id)
    }
}

struct Catalog: Decodable {
    let checkedAt: String
    let entries: [Invitation]

    static func bundled() throws -> Self {
        guard let url = Bundle.main.url(forResource: "Catalog", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let decoded = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        return Self(checkedAt: decoded.checkedAt, entries: decoded.entries.filter { $0.joinURL != nil })
    }
}

enum Topic: String, CaseIterable, Identifiable {
    case gaming, agents, ai, tools, productivity, photo, audio, social, health, travel, finance, developer, education, reading, lifestyle, other

    var id: String { rawValue }
    var name: String {
        switch self {
        case .gaming: "Games"
        case .agents: "KI-Agenten"
        case .ai: "KI & Assistenten"
        case .tools: "Tools"
        case .productivity: "Produktivität"
        case .photo: "Foto & Video"
        case .audio: "Musik & Audio"
        case .social: "Social & Chat"
        case .health: "Fitness & Gesundheit"
        case .travel: "Reise & Karten"
        case .finance: "Finanzen"
        case .developer: "Entwicklung"
        case .education: "Lernen"
        case .reading: "Lesen & News"
        case .lifestyle: "Lifestyle"
        case .other: "Sonstiges"
        }
    }
    var icon: String {
        switch self {
        case .gaming: "gamecontroller.fill"
        case .agents: "gearshape.2.fill"
        case .ai: "sparkles"
        case .tools: "wrench.and.screwdriver.fill"
        case .productivity: "checkmark.circle.fill"
        case .photo: "camera.fill"
        case .audio: "waveform"
        case .social: "bubble.left.and.bubble.right.fill"
        case .health: "heart.fill"
        case .travel: "map.fill"
        case .finance: "chart.line.uptrend.xyaxis"
        case .developer: "chevron.left.forwardslash.chevron.right"
        case .education: "graduationcap.fill"
        case .reading: "book.fill"
        case .lifestyle: "cup.and.saucer.fill"
        case .other: "square.grid.2x2.fill"
        }
    }
    var tint: Color {
        switch self {
        case .gaming, .developer, .travel: .cyan
        case .agents, .ai, .audio, .reading: .purple
        case .tools, .education, .productivity: .mint
        case .photo, .health, .social: .pink
        case .finance, .lifestyle: .orange
        case .other: .indigo
        }
    }
}

struct RadarHome: View {
    private enum Section: String, CaseIterable, Identifiable {
        case matches = "Für dich", explore = "Entdecken", live = "Live", saved = "Merkliste"
        var id: Self { self }
        var artwork: String {
            switch self {
            case .matches: "AtlasAurora"
            case .explore, .live: "AtlasEmber"
            case .saved: "AtlasMint"
            }
        }
        var icon: String {
            switch self {
            case .matches: "sparkles"
            case .explore: "square.grid.2x2"
            case .live: "waveform.path"
            case .saved: "bookmark"
            }
        }
    }

    @AppStorage("radar.onboarded") private var onboarded = false
    @AppStorage("radar.topics") private var storedTopics = ""
    @AppStorage("radar.bookmarks") private var storedBookmarks = ""
    @AppStorage("radar.seenRelease") private var seenRelease = ""
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var tracker = RadarTracker()
    @State private var liveFilter: LiveFilter = .open
    @State private var showRelease = false
    @State private var selectedInvitation: Invitation?
    @State private var section: Section = .matches
    @State private var queries: [Section: String] = [:]
    @State private var topic: Topic?
    @State private var showArchive = false
    @State private var editing = false
    @State private var info = false
    @State private var showReleaseAfterInfo = false
    @State private var catalog: Catalog?
    @State private var loadFailed = false

    private var interests: Set<String> { Set(storedTopics.split(separator: ",").map(String.init)) }
    private var bookmarks: Set<String> { Set(storedBookmarks.split(separator: ",").map(String.init)) }
    private var entries: [Invitation] { catalog?.entries ?? [] }
    private func isArchive(_ item: Invitation) -> Bool {
        item.archived == true && tracker.record(item.id) == nil
    }
    private enum LiveFilter: String, CaseIterable {
        case open = "Plätze frei", changes = "Statuswechsel", tracked = "Alle geprüften"
    }

    private func visible(for tab: Section) -> [Invitation] {
        let q = (queries[tab] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = interests
        let saved = bookmarks
        let result = entries.filter { item in
            if tab == .saved && !saved.contains(item.id) { return false }
            if tab == .matches && isArchive(item) { return false }
            if tab == .explore && isArchive(item) && !showArchive { return false }
            if tab == .explore, let topic, !item.categories.contains(topic.rawValue) { return false }
            if tab == .matches && !chosen.isEmpty && chosen.isDisjoint(with: item.categories) { return false }
            if tab == .live {
                guard let record = tracker.record(item.id) else { return false }
                switch liveFilter {
                case .open: if record.current != .available { return false }
                case .changes: if record.history.count < 2 { return false }
                case .tracked: break
                }
            }
            return q.isEmpty || item.name.localizedStandardContains(q)
                || (item.summary?.localizedStandardContains(q) ?? false)
                || item.categories.contains { (Topic(rawValue: $0)?.name ?? "").localizedStandardContains(q) }
        }
        if tab == .matches, !chosen.isEmpty {
            var scored: [(item: Invitation, score: Int)] = []
            scored.reserveCapacity(result.count)
            for item in result {
                let matches = chosen.intersection(item.categories).count
                let availability = tracker.record(item.id)?.current ?? .unknown
                scored.append((item, matches * 20 + availability.recommendationWeight))
            }
            scored.sort { lhs, rhs in
                if lhs.score == rhs.score { return nameOrder(lhs.item, rhs.item) }
                return lhs.score > rhs.score
            }
            return scored.map { $0.item }
        }
        if tab == .live {
            var dated: [(item: Invitation, date: Date)] = []
            dated.reserveCapacity(result.count)
            for item in result {
                let record = tracker.record(item.id)
                let date: Date?
                if liveFilter == .tracked { date = record?.checkedAt }
                else { date = record?.history.first?.observedAt }
                dated.append((item, date ?? .distantPast))
            }
            dated.sort { lhs, rhs in
                if lhs.date == rhs.date { return nameOrder(lhs.item, rhs.item) }
                return lhs.date > rhs.date
            }
            return dated.map { $0.item }
        }
        return result
    }

    private func nameOrder(_ lhs: Invitation, _ rhs: Invitation) -> Bool {
        let comparison = lhs.name.localizedStandardCompare(rhs.name)
        return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
    }

    var body: some View {
        Group {
            if onboarded {
                nativeTabs
            } else {
                InterestPicker(initial: [], firstRun: true) { selection in
                    saveTopics(selection)
                    onboarded = true
                }
            }
        }
        .tint(RadarPalette.lime)
        .sheet(isPresented: $editing) {
            InterestPicker(initial: interests, firstRun: false) {
                saveTopics($0)
                editing = false
            }
        }
        .sheet(isPresented: $info, onDismiss: {
            if showReleaseAfterInfo {
                showReleaseAfterInfo = false
                showRelease = true
            }
        }) { about }
        .sheet(item: $selectedInvitation) { item in
            InvitationDetail(item: item, tracker: tracker,
                             toggleSave: { toggleBookmark(item) })
        }
        .sheet(isPresented: $showRelease, onDismiss: { seenRelease = RadarRelease.version }) {
            ReleaseView()
        }
        .onChange(of: onboarded, initial: true) {
            if onboarded && seenRelease != RadarRelease.version { showRelease = true }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await tracker.refresh()
                do { try await Task.sleep(for: .seconds(60)) } catch { break }
            }
        }
        .task {
            do {
                catalog = try Catalog.bundled()
                loadFailed = false
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--smoke-live") { section = .live }
                if ProcessInfo.processInfo.arguments.contains("--smoke-detail") {
                    section = .live
                    selectedInvitation = entries.first
                }
                #endif
            } catch {
                loadFailed = true
            }
        }
    }

    private var nativeTabs: some View {
        TabView(selection: $section) {
            Tab("Für dich", systemImage: "sparkles", value: Section.matches) {
                dashboard(for: .matches)
            }
            Tab("Entdecken", systemImage: "square.grid.2x2", value: Section.explore) {
                dashboard(for: .explore)
            }
            Tab("Live", systemImage: "waveform.path", value: Section.live) {
                dashboard(for: .live)
            }
            Tab("Merkliste", systemImage: "bookmark", value: Section.saved) {
                dashboard(for: .saved)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    private func dashboard(for tab: Section) -> some View {
        let results = visible(for: tab)
        let savedIDs = bookmarks
        return NavigationStack {
            ZStack {
                RadarBackdrop(artwork: tab.artwork)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 15) {
                        hero(for: tab)
                        if tab == .explore {
                            categoryRail
                            if entries.contains(where: isArchive) {
                                Toggle("Archivierte Einladungen einblenden", isOn: $showArchive)
                                    .font(.subheadline)
                            }
                        }
                        if tab == .live { liveControls }
                        if tab == .matches && !interests.isEmpty && !results.isEmpty {
                            Text("Beste Treffer zuerst").font(.headline)
                                .accessibilityAddTraits(.isHeader)
                        }
                        Text("\(results.count) \(results.count == 1 ? "Beta" : "Betas")")
                            .font(.subheadline.monospaced().weight(.medium))
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                        if loadFailed {
                            ContentUnavailableView("Katalog nicht verfügbar", systemImage: "wifi.exclamationmark",
                                                   description: Text("Die mitgelieferte Katalogdatei konnte nicht geladen werden."))
                        } else if catalog == nil {
                            ProgressView("Katalog wird geladen")
                                .frame(maxWidth: .infinity)
                        } else if results.isEmpty {
                            if tab == .live {
                                ContentUnavailableView(
                                    liveFilter == .changes ? "Keine Statuswechsel gefunden" :
                                        (liveFilter == .open ? "Keine freien Plätze bestätigt" : "Noch keine passenden Prüfungen"),
                                    systemImage: "waveform.path",
                                    description: Text("Die Ansicht zeigt nur bestätigte TestFlight-Beobachtungen.")
                                )
                            } else { empty(for: tab) }
                        } else {
                            ForEach(results) { item in
                                RadarRow(item: item, saved: savedIDs.contains(item.id),
                                         record: tracker.record(item.id),
                                         archived: isArchive(item),
                                         matches: tab == .matches ? Topic.allCases.filter { interests.contains($0.id) && item.categories.contains($0.id) } : [],
                                         showEventDate: tab == .live && liveFilter == .changes,
                                         openDetail: { selectedInvitation = item },
                                         toggleSave: { toggleBookmark(item) })
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 22)
                }
                .refreshable { await tracker.refresh(force: true) }
                .searchable(text: Binding(get: { queries[tab, default: ""] }, set: { queries[tab] = $0 }), placement: .navigationBarDrawer(displayMode: .always), prompt: "App oder Thema suchen")
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Beta Radar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Über Beta Radar", systemImage: "info.circle") { info = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Interessen ändern", systemImage: "slider.horizontal.3") { editing = true }
                }
            }
        }
    }

    private func hero(for tab: Section) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("BETA RADAR  /  TESTFLIGHT", systemImage: "antenna.radiowaves.left.and.right")
                .font(.caption2.monospaced().weight(.bold))
                .tracking(1.7)
                .foregroundStyle(RadarPalette.lime)
            Text(tab.rawValue)
                .font(.system(.title, design: .rounded, weight: .heavy))
                .accessibilityAddTraits(.isHeader)
            Text(heroSubtitle(for: tab))
                .font(.subheadline)
                .foregroundStyle(RadarPalette.soft)
                .fixedSize(horizontal: false, vertical: true)
            if let catalog {
                Label("\(catalog.entries.count) Einladungen inkl. Archiv", systemImage: "square.stack.3d.up")
                    .font(.caption.weight(.semibold))
                    .padding(.top, 3)
                    .foregroundStyle(.white.opacity(0.90))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
        .padding(16)
        .background {
            GeometryReader { geo in
                Image(tab.artwork).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    .clipped()
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 30).strokeBorder(.white.opacity(0.20))
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 30))
    }

    private func heroSubtitle(for tab: Section) -> String {
        switch tab {
        case .matches: interests.isEmpty ? "Wähle oben rechts deine Interessen für persönliche Tipps." : "Sortiert nach deinen Themen und bestätigten freien Plätzen."
        case .explore: "Entdecke den ganzen Katalog oder filtere nach einem Thema."
        case .live: "Beobachtete TestFlight-Status und Statuswechsel, auch wenn die App geschlossen war."
        case .saved: "Deine gemerkten Einladungen an einem Ort."
        }
    }

    private var liveControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Live-Ansicht", selection: $liveFilter) {
                ForEach(LiveFilter.allCases, id: \.self) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                VStack(alignment: .leading, spacing: 4) {
                    if let time = tracker.generatedAt {
                        Text("Letzter Abruf bei TestFlight: " + time.formatted(date: .abbreviated, time: .shortened))
                    } else {
                        Text(tracker.loading ? "Tracker wird geladen …" : "Noch kein Online-Stand geladen.")
                    }
                    if tracker.offline { Text("Abruf fehlgeschlagen. Gespeicherte Prüfdaten sind weiter sichtbar.") }
                    Text("Statuswechsel sind Erkennungszeiten, keine exakten Öffnungszeitpunkte.")
                }
            }
            .font(.footnote)
            .foregroundStyle(RadarPalette.soft)
        }
    }

    private var categoryRail: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                categoryButton("Alle", icon: "square.grid.2x2", value: nil)
                ForEach(Topic.allCases) { group in
                    categoryButton(group.name, icon: group.icon, value: group)
                }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func categoryButton(_ name: String, icon: String, value: Topic?) -> some View {
        if topic == value {
            Button { topic = nil } label: {
                Label(name, systemImage: icon)
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .accessibilityAddTraits(.isSelected)
        } else {
            Button { topic = value } label: {
                Label(name, systemImage: icon)
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func empty(for tab: Section) -> some View {
        ContentUnavailableView {
            Label(tab == .saved && bookmarks.isEmpty ? "Noch nichts gemerkt" : "Keine Treffer",
                  systemImage: tab == .saved ? "bookmark" : "magnifyingglass")
        } description: {
            Text(tab == .saved && bookmarks.isEmpty
                 ? "Tippe bei einer Beta auf das Lesezeichen."
                 : "Probier einen anderen Suchbegriff oder öffne den ganzen Katalog.")
        } actions: {
            Button("Alles entdecken") { queries[.explore] = ""; topic = nil; section = .explore }
                .buttonStyle(.glass)
        }
    }

    private var about: some View {
        NavigationStack {
            List {
                SectionViewTitle(label: "TestFlight", subtitle: "Join öffnet Apples öffentliche Einladung. Installation und Teilnahme passieren in TestFlight. Plätze, Teilnahmebedingungen und Verfügbarkeit können sich jederzeit ändern.")
                if let catalog {
                    SectionViewTitle(label: "Letzte Katalog-Erweiterung", subtitle: "\(catalog.checkedAt) · \(catalog.entries.count) Einladungen. Der Katalog ist offline lesbar und wird mit neuen Builds aktualisiert.")
                }
                Button("Was ist neu?", systemImage: "sparkles") {
                    showReleaseAfterInfo = true
                    info = false
                }
                Link("TestFlight im App Store", destination: URL(string: "https://apps.apple.com/app/testflight/id899247664")!)
                Link("Öffentliche Katalogquelle", destination: URL(string: "https://github.com/pluwen/awesome-testflight-link")!)
                SectionViewTitle(label: "Privatsphäre", subtitle: "Interessen und Merkliste bleiben auf diesem Gerät. Beta Radar ist unabhängig von Apple.")
            }
            .navigationTitle("Über Beta Radar")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { info = false } } }
        }
    }

    private func toggleBookmark(_ item: Invitation) {
        var updated = bookmarks
        if updated.remove(item.id) == nil { updated.insert(item.id) }
        storedBookmarks = updated.sorted().joined(separator: ",")
    }

    private func saveTopics(_ selection: Set<String>) {
        storedTopics = selection.sorted().joined(separator: ",")
    }
}

private struct SectionViewTitle: View {
    let label: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.headline)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }.padding(.vertical, 5)
    }
}

private struct IconTile: View {
    let item: Invitation
    let size: CGFloat
    private var topic: Topic { item.categories.first.flatMap(Topic.init(rawValue:)) ?? .other }

    var body: some View {
        Group {
            if let url = item.safeIconURL {
                AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.18))) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else { fallback }
                }
            } else { fallback }
        }
        .frame(width: size, height: size)
        .background(topic.tint.opacity(0.16))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.225))
        .overlay { RoundedRectangle(cornerRadius: size * 0.225).strokeBorder(.white.opacity(0.22)) }
        .accessibilityHidden(true)
    }

    private var fallback: some View {
        Image(systemName: topic.icon)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(topic.tint)
            .frame(width: size, height: size)
    }
}

private enum BetaAvailability: String, Codable {
    case available = "open", full, closed, unknown

    var recommendationWeight: Int {
        switch self {
        case .available: 12
        case .unknown: 4
        case .full: 2
        case .closed: 0
        }
    }

    static func parse(_ html: String, code: String) -> Self {
        guard code.range(of: "^[A-Za-z0-9]{8}$", options: .regularExpression) != nil,
              let header = html.range(of: #"<section class="section-header""#, options: .caseInsensitive) else { return .unknown }
        // Public page's invitation header only, never developer notes or generic Help text.
        guard let end = html.range(of: "</section>", options: .caseInsensitive, range: header.upperBound..<html.endIndex) else { return .unknown }
        let section = String(html[header.lowerBound..<end.lowerBound])
        let marker = #"<div\s+class="beta-status"[^>]*>\s*(?:<div\b[^>]*>\s*</div>\s*)?<span[^>]*>([^<]*)</span>"#
        guard let matcher = try? NSRegularExpression(pattern: marker, options: .caseInsensitive),
              let match = matcher.firstMatch(in: section, range: NSRange(section.startIndex..., in: section)),
              let statusRange = Range(match.range(at: 1), in: section) else { return .unknown }
        let status = section[statusRange].lowercased()
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "’", with: "'")
        if status.contains("this beta is full") { return .full }
        if status.contains("isn't accepting any new testers") || status.contains("is not accepting any new testers") { return .closed }
        guard status.contains("to join the "), status.contains("open the link") else { return .unknown }
        let action = #"<a\b[^>]*\bhref\s*=\s*["']itms-beta://testflight\.apple\.com/join/"# + code
            + #"["'][^>]*>\s*View in TestFlight\s*</a\s*>"#
        return section.range(of: action, options: .regularExpression) == nil ? .unknown : .available
    }
}

private actor TestFlightAvailability {
    static let shared = TestFlightAvailability()
    private struct Result {
        let value: BetaAvailability
        let date: Date
    }
    private var cache: [String: Result] = [:]
    private var active = Set<String>()
    private var retryAfter: Date?
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 10
        configuration.httpMaximumConnectionsPerHost = 3
        session = URLSession(configuration: configuration)
    }

    func status(for code: String, url: URL, refresh: Bool) async -> BetaAvailability {
        let started = Date()
        while !Task.isCancelled {
            if let cached = cache[code] {
                let age = Date().timeIntervalSince(cached.date)
                if (refresh && cached.date >= started) || (!refresh && age < (cached.value == .unknown ? 30 : 180)) {
                    return cached.value
                }
            }
            if let retryAfter, retryAfter > Date() { return .unknown }
            if !active.contains(code) && active.count < 3 { break }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return .unknown }
        }
        guard !Task.isCancelled else { return .unknown }
        active.insert(code)
        defer { active.remove(code) }

        var request = URLRequest(url: url)
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        var value: BetaAvailability = .unknown
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse {
                if http.statusCode == 429 { retryAfter = Date().addingTimeInterval(60) }
                if http.statusCode == 200, http.url?.scheme == "https",
                   http.url?.host == "testflight.apple.com", http.url?.path == url.path,
                   data.count <= 512_000, let html = String(data: data, encoding: .utf8) {
                    value = BetaAvailability.parse(html, code: code)
                }
            }
        } catch { /* Offline, cancelled, or a temporary Apple error. */ }
        if !Task.isCancelled { cache[code] = Result(value: value, date: Date()) }
        return value
    }
}

private struct TrackerEvent: Codable, Hashable {
    let status: BetaAvailability
    let observedAt: Date
}

private struct TrackerRecord: Codable {
    let status: BetaAvailability
    let checkedAt: Date
    let lastOpenAt: Date?
    let lastNotOpenAt: Date?
    let lastFullAt: Date?
    let lastClosedAt: Date?
    let history: [TrackerEvent]

    var current: BetaAvailability {
        let age = Date().timeIntervalSince(checkedAt)
        return age >= -300 && age < 7_200 ? status : .unknown
    }

    static func merge(_ first: Self?, _ second: Self?) -> Self? {
        guard let first else { return second }
        guard let second else { return first }
        let newest = second.checkedAt >= first.checkedAt ? second : first
        var history: [TrackerEvent] = []
        let ascending = (first.history + second.history).sorted { $0.observedAt < $1.observedAt }
        for event in ascending where event.status != .unknown {
            if let last = history.last, last.status == event.status || last.observedAt == event.observedAt { continue }
            history.append(event)
        }
        let open = [first.lastOpenAt, second.lastOpenAt].compactMap { $0 }.max()
        let notOpen = [first.lastNotOpenAt, second.lastNotOpenAt].compactMap { $0 }.max()
        return Self(status: newest.status, checkedAt: newest.checkedAt, lastOpenAt: open,
                    lastNotOpenAt: notOpen,
                    lastFullAt: [first.lastFullAt, second.lastFullAt].compactMap { $0 }.max(),
                    lastClosedAt: [first.lastClosedAt, second.lastClosedAt].compactMap { $0 }.max(),
                    history: Array(history.suffix(30).reversed()))
    }

    static func observation(_ status: BetaAvailability, at date: Date) -> Self {
        Self(status: status, checkedAt: date, lastOpenAt: status == .available ? date : nil,
             lastNotOpenAt: status == .available ? nil : date,
             lastFullAt: status == .full ? date : nil, lastClosedAt: status == .closed ? date : nil,
             history: [TrackerEvent(status: status, observedAt: date)])
    }
}

private struct TrackerFeed: Codable {
    let schemaVersion: Int
    let generatedAt: Date
    let entries: [String: TrackerRecord]
}

@MainActor
private final class RadarTracker: ObservableObject {
    @Published private var records: [String: TrackerRecord] = [:]
    @Published private(set) var generatedAt: Date?
    @Published private(set) var loading = false
    @Published private(set) var offline = false
    private var lastAttempt: Date?
    private static let endpoint = URL(string: "https://raw.githubusercontent.com/joe-design9/beta-apps/tracker-data/status.json")!
    private static let file = URL.cachesDirectory.appending(path: "beta-radar-tracker-v1.json")
    private static let localKey = "radar.tracker.v1"
    private var feed: TrackerFeed?
    private var local: [String: TrackerRecord] = [:]
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
        if let data = try? Data(contentsOf: Self.file) { feed = Self.decode(data) }
        if let data = UserDefaults.standard.data(forKey: Self.localKey),
           let saved = try? JSONDecoder().decode([String: TrackerRecord].self, from: data) {
            local = saved
        }
        rebuild()
    }

    func record(_ code: String) -> TrackerRecord? { records[code] }

    func observe(_ result: BetaAvailability, code: String) {
        guard result != .unknown else { return }
        let probe = TrackerRecord.observation(result, at: Date())
        local[code] = TrackerRecord.merge(local[code], probe)
        if local.count > 250 {
            let newest = local.sorted { $0.value.checkedAt > $1.value.checkedAt }.prefix(250)
            local = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        }
        if let data = try? JSONEncoder().encode(local) { UserDefaults.standard.set(data, forKey: Self.localKey) }
        rebuild()
    }

    func refresh(force: Bool = false) async {
        guard !loading, !Task.isCancelled else { return }
        if !force, let lastAttempt, Date().timeIntervalSince(lastAttempt) < 45 { return }
        loading = true
        lastAttempt = Date()
        defer { loading = false }
        do {
            let (data, response) = try await session.data(from: Self.endpoint)
            guard !Task.isCancelled else { return }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url == Self.endpoint, let incoming = Self.decode(data) else {
                offline = true
                return
            }
            offline = false
            if let feed, incoming.generatedAt < feed.generatedAt { return }
            feed = incoming
            try? data.write(to: Self.file, options: .atomic)
            rebuild()
        } catch {
            if Task.isCancelled { lastAttempt = nil } else { offline = true }
        }
    }

    private func rebuild() {
        var merged = feed?.entries ?? [:]
        for (code, record) in local { merged[code] = TrackerRecord.merge(merged[code], record) }
        records = merged
        generatedAt = feed?.generatedAt
    }

    private static func decode(_ data: Data) -> TrackerFeed? {
        guard data.count <= 8_000_000 else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(TrackerFeed.self, from: data), decoded.schemaVersion == 1 else { return nil }
        return decoded
    }
}

private struct AvailabilityBadge: View {
    let value: BetaAvailability

    private var label: (String, String, Color) {
        switch value {
        case .available: return ("Plätze frei", "checkmark.circle.fill", RadarPalette.lime)
        case .full: return ("Voll", "person.2.fill", .orange)
        case .closed: return ("Geschlossen", "lock.fill", .secondary)
        case .unknown: return ("Nicht aktuell bestätigt", "questionmark.circle", .secondary)
        }
    }

    var body: some View {
        let (title, symbol, tint) = label
        Label(title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(tint.opacity(0.13), in: Capsule())
            .accessibilityLabel("TestFlight-Platzstatus: " + title)
    }
}

private struct RadarRow: View {
    let item: Invitation
    let saved: Bool
    let record: TrackerRecord?
    let archived: Bool
    let matches: [Topic]
    let showEventDate: Bool
    let openDetail: () -> Void
    let toggleSave: () -> Void
    private var topics: [Topic] { item.categories.compactMap(Topic.init(rawValue:)) }
    private var accent: Color { topics.first?.tint ?? RadarPalette.lime }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Button(action: openDetail) {
                    HStack(alignment: .center, spacing: 12) {
                        IconTile(item: item, size: 55)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.name).font(.headline.weight(.bold)).foregroundStyle(.white)
                            Text(topics.prefix(2).map(\.name).joined(separator: "  ·  "))
                                .font(.caption.weight(.semibold)).foregroundStyle(accent)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Öffnet die Beta-Details")
                Button(action: toggleSave) {
                    Image(systemName: saved ? "bookmark.fill" : "bookmark")
                        .foregroundStyle(saved ? RadarPalette.lime : RadarPalette.soft)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(saved ? "Aus Merkliste entfernen" : "Auf Merkliste setzen")
            }
            if archived {
                Label("Archiv · nicht bestätigt", systemImage: "archivebox")
                    .font(.caption.weight(.semibold)).foregroundStyle(RadarPalette.soft)
            } else {
                AvailabilityBadge(value: record?.current ?? .unknown)
            }
            if let date = showEventDate ? record?.history.first?.observedAt : record?.checkedAt {
                Text((showEventDate ? "Wechsel erkannt: " : "Geprüft: ") + date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(RadarPalette.soft)
            }
            if !matches.isEmpty {
                Label("Passt zu: " + matches.map(\.name).joined(separator: ", "), systemImage: "sparkles")
                    .font(.caption.weight(.medium)).foregroundStyle(RadarPalette.lime)
            }
            Text(item.descriptionText)
                .font(.subheadline)
                .foregroundStyle(RadarPalette.soft)
                .lineLimit(3, reservesSpace: false)
            HStack(spacing: 8) {
                Button("Details", systemImage: "chevron.right") { openDetail() }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RadarPalette.soft)
                    .frame(minHeight: 36)
                Spacer(minLength: 0)
                JoinButton(item: item)
            }
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 24).fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 24).fill(Color(red: 0.055, green: 0.075, blue: 0.16).opacity(0.55))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24).strokeBorder(
                LinearGradient(colors: [accent.opacity(0.30), .white.opacity(0.09)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .allowsHitTesting(false)
        }
    }
}

private struct JoinButton: View {
    @Environment(\.openURL) private var openURL
    @State private var cannotOpen = false
    let item: Invitation

    private func openFallback(_ url: URL) {
        openURL(url) { accepted in
            if !accepted { cannotOpen = true }
        }
    }

    var body: some View {
        if let page = item.joinURL {
            Button {
                if let direct = URL(string: "itms-beta://testflight.apple.com/join/" + item.id) {
                    openURL(direct) { opened in if !opened { openFallback(page) } }
                } else { openFallback(page) }
            } label: {
                Label("Join", systemImage: "arrow.up.right").font(.callout.weight(.semibold))
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .accessibilityLabel("Join: \(item.name) in TestFlight öffnen")
            .alert("Einladung konnte nicht geöffnet werden", isPresented: $cannotOpen) {
                Button("OK", role: .cancel) {}
            } message: { Text("Prüfe, ob TestFlight installiert ist, oder öffne den Link in Safari.") }
        }
    }
}

private struct InvitationDetail: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("radar.bookmarks") private var storedBookmarks = ""
    @State private var checking = false
    @State private var probeFailed = false
    @State private var showAllEvents = false
    @State private var refreshCount = 0
    let item: Invitation
    @ObservedObject var tracker: RadarTracker
    private var saved: Bool { storedBookmarks.split(separator: ",").contains(Substring(item.id)) }
    let toggleSave: () -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                RadarBackdrop(artwork: "AtlasMint")
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        IconTile(item: item, size: 82)
                        Text(item.name).font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        HStack(spacing: 8) {
                            AvailabilityBadge(value: tracker.record(item.id)?.current ?? .unknown)
                            if checking {
                                ProgressView().accessibilityLabel("TestFlight wird geprüft")
                            } else {
                                Button("Jetzt bei TestFlight prüfen", systemImage: "arrow.clockwise") { refreshCount += 1 }
                                    .labelStyle(.iconOnly).buttonStyle(.glass)
                            }
                        }
                        if item.archived == true && tracker.record(item.id) == nil {
                            Text("Archivierte öffentliche Einladung. Ob sie noch funktioniert, ist nicht bestätigt.")
                                .font(.footnote).foregroundStyle(RadarPalette.soft)
                        }
                        if probeFailed {
                            Text(tracker.record(item.id) == nil ? "Noch kein Status bestätigt." : "Gerade nicht prüfbar. Die letzte bestätigte Beobachtung bleibt im Verlauf.")
                                .font(.footnote).foregroundStyle(RadarPalette.soft)
                        }
                        HStack(spacing: 10) {
                            JoinButton(item: item)
                            Button(saved ? "Gemerkt" : "Merken", systemImage: saved ? "bookmark.fill" : "bookmark", action: toggleSave)
                                .buttonStyle(.glass)
                        }
                        historyTable
                        Text("Was kann die App?").font(.title3.bold())
                        Text(item.descriptionText).font(.body).foregroundStyle(RadarPalette.soft)
                        if let notes = item.releaseNotes, !notes.isEmpty {
                            Text("Versionshinweise des Entwicklers").font(.title3.bold())
                            Text(notes).font(.body).foregroundStyle(RadarPalette.soft)
                        }
                        Text("Status laut öffentlicher TestFlight-Einladung. Plätze und Geräteanforderungen können sich bis zum Beitritt ändern.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 650, alignment: .leading)
                    .padding(22)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
                    .padding(18)
                }
            }
            .navigationTitle("Beta-Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
        .task(id: "\(scenePhase)-\(refreshCount)") {
            guard scenePhase == .active, let url = item.joinURL else { return }
            while !Task.isCancelled {
                checking = true
                let value = await TestFlightAvailability.shared.status(for: item.id, url: url, refresh: true)
                guard !Task.isCancelled else { return }
                probeFailed = value == .unknown
                tracker.observe(value, code: item.id)
                checking = false
                do { try await Task.sleep(for: .seconds(90)) } catch { break }
            }
        }
    }

    private func time(_ date: Date?) -> String {
        guard let date else { return "Noch nie beobachtet" }
        return date.formatted(date: .abbreviated, time: .standard)
    }

    private var historyTable: some View {
        let record = tracker.record(item.id)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Statusverlauf").font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            historyLine("Letzte bestätigte Prüfung", time(record?.checkedAt))
            historyLine("Zuletzt offen", time(record?.lastOpenAt))
            historyLine("Zuletzt voll", time(record?.lastFullAt))
            historyLine("Zuletzt geschlossen", time(record?.lastClosedAt))
            Divider()
            historyLine("Status", "Beobachtet am")
                .fontWeight(.bold).accessibilityAddTraits(.isHeader)
            if let record, !record.history.isEmpty {
                ForEach(Array(record.history.prefix(showAllEvents ? record.history.count : 6)), id: \.self) { event in
                    Divider()
                    switch event.status {
                    case .available: historyLine("Offen", time(event.observedAt))
                    case .full: historyLine("Voll", time(event.observedAt))
                    case .closed: historyLine("Geschlossen", time(event.observedAt))
                    case .unknown: EmptyView()
                    }
                }
                if record.history.count > 6 {
                    Button(showAllEvents ? "Weniger anzeigen" : "Alle \(record.history.count) Beobachtungen anzeigen") {
                        showAllEvents.toggle()
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }
            } else {
                Text("Für diese Einladung gibt es noch keine bestätigten Beobachtungen.")
                    .font(.footnote).foregroundStyle(RadarPalette.soft)
            }
            Text("Lokalzeit mit Sekunden. Die erste Zeile eines Status zeigt, wann er erkannt wurde. Kurze Öffnungen zwischen den Prüfungen können fehlen.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func historyLine(_ label: String, _ detail: String) -> some View {
        LabeledContent {
            Text(detail).monospacedDigit()
        } label: {
            Text(label)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

private struct InterestPicker: View {
    @State private var selected: Set<String>
    let firstRun: Bool
    let completion: (Set<String>) -> Void

    init(initial: Set<String>, firstRun: Bool, completion: @escaping (Set<String>) -> Void) {
        _selected = State(initialValue: initial)
        self.firstRun = firstRun
        self.completion = completion
    }

    var body: some View {
        ZStack {
            RadarBackdrop(artwork: "AtlasMint")
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(RadarPalette.lime)
                        .frame(width: 60, height: 60)
                        .accessibilityHidden(true)
                    Text(firstRun ? "Dein Beta Radar" : "Deine Interessen")
                        .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        .accessibilityAddTraits(.isHeader)
                    Text("Was willst du vor allen anderen testen? Wähle so viele Themen, wie du möchtest.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 9)], spacing: 9) {
                        ForEach(Topic.allCases) { topic in
                            let active = selected.contains(topic.id)
                            Button {
                                if selected.remove(topic.id) == nil { selected.insert(topic.id) }
                            } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    HStack {
                                        Image(systemName: topic.icon)
                                            .foregroundStyle(topic.tint)
                                        Spacer()
                                        Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(active ? RadarPalette.lime : Color.secondary)
                                    }
                                    Text(topic.name).font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Color.primary)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .background(active ? topic.tint.opacity(0.16) : .white.opacity(0.075),
                                        in: RoundedRectangle(cornerRadius: 16))
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 7) {
                    Button {
                        completion(selected)
                    } label: {
                        Text(firstRun ? (selected.isEmpty ? "Alle Betas ansehen" : "Radar starten") : "Speichern")
                            .font(.headline)
                            .padding(.horizontal, 5)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RadarPalette.lime)
                    if firstRun {
                        Text("Die Auswahl ist freiwillig und bleibt auf deinem iPhone.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background(.bar)
                .padding(.bottom, 6)
            }
        }
    }
}

private enum RadarPalette {
    static let lime = Color(red: 0.80, green: 0.98, blue: 0.50)
    static let soft = Color(red: 0.87, green: 0.90, blue: 0.98)
}

private struct RadarBackdrop: View {
    var artwork = "AtlasAurora"

    var body: some View {
        GeometryReader { geo in
            Image(artwork)
                .resizable()
                .scaledToFill()
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .overlay {
                    LinearGradient(colors: [.black.opacity(0.26), .clear, .black.opacity(0.43)],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
        .background(.black)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private enum RadarRelease {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.5.1"
    static let notes: [(icon: String, title: String, subtitle: String)] = [
        ("square.stack.3d.up", "Über 1.500 Einladungen", "Neu sind unter anderem PocketPal AI, Shortwave und Podwise. Deine bisherigen Betas und deine Merkliste bleiben erhalten."),
        ("sparkles", "Beste Betas für dich", "Deine Themen bestimmen, was oben landet. Bestätigte freie Plätze bringen passende Betas nach vorn."),
        ("waveform.path", "Live-Tracker und Statusverlauf", "Sieh offene Plätze, erkannte Wechsel und die letzte offene oder nicht offene Prüfung pro Einladung.")
    ]
}

private struct ReleaseView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack {
            RadarBackdrop(artwork: "AtlasEmber")
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    Label("BETA RADAR  /  VERSION \(RadarRelease.version)", systemImage: "sparkles")
                        .font(.caption2.monospaced().weight(.bold))
                        .tracking(1.4)
                        .foregroundStyle(RadarPalette.lime)
                    Text("Was ist neu?")
                        .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        .accessibilityAddTraits(.isHeader)
                    Text("Offizielle Versionshinweise zu Beta Radar.")
                        .font(.subheadline).foregroundStyle(RadarPalette.soft)
                    ForEach(Array(RadarRelease.notes.indices), id: \.self) { i in
                        let note = RadarRelease.notes[i]
                        HStack(alignment: .top, spacing: 13) {
                            Image(systemName: note.icon).font(.title3).foregroundStyle(RadarPalette.lime)
                                .frame(width: 29)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(note.title).font(.headline)
                                Text(note.subtitle).font(.subheadline).foregroundStyle(RadarPalette.soft)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(13)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                .frame(maxWidth: 610, alignment: .leading)
                .padding(23)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    dismiss()
                } label: {
                    Text("Alles klar").font(.callout.weight(.semibold))
                }
                .buttonStyle(.glassProminent)
                .tint(RadarPalette.lime)
                .padding(.horizontal, 23)
                .padding(.vertical, 12)
            }
        }
        .presentationDragIndicator(.visible)
    }
}
