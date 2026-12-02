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
    case gaming, ai, tools, productivity, photo, audio, social, health, travel, finance, developer, education, reading, lifestyle, other

    var id: String { rawValue }
    var name: String {
        switch self {
        case .gaming: "Games"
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
        case .ai, .audio, .reading: .purple
        case .tools, .education, .productivity: .mint
        case .photo, .health, .social: .pink
        case .finance, .lifestyle: .orange
        case .other: .indigo
        }
    }
}

struct RadarHome: View {
    private enum Section: String, CaseIterable, Identifiable {
        case matches = "Für dich", explore = "Entdecken", saved = "Merkliste"
        var id: Self { self }
        var icon: String {
            switch self {
            case .matches: "sparkles"
            case .explore: "dot.radiowaves.left.and.right"
            case .saved: "bookmark"
            }
        }
    }

    @AppStorage("radar.onboarded") private var onboarded = false
    @AppStorage("radar.topics") private var storedTopics = ""
    @AppStorage("radar.bookmarks") private var storedBookmarks = ""
    @State private var section: Section = .matches
    @State private var query = ""
    @State private var topic: Topic?
    @State private var editing = false
    @State private var info = false
    @State private var catalog: Catalog?
    @State private var loadFailed = false

    private var interests: Set<String> { Set(storedTopics.split(separator: ",").map(String.init)) }
    private var bookmarks: Set<String> { Set(storedBookmarks.split(separator: ",").map(String.init)) }
    private var entries: [Invitation] { catalog?.entries ?? [] }
    private var visible: [Invitation] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = entries.filter { item in
            if section == .saved && !bookmarks.contains(item.id) { return false }
            if let topic, !item.categories.contains(topic.rawValue) { return false }
            return q.isEmpty || item.name.localizedStandardContains(q)
                || item.categories.contains { (Topic(rawValue: $0)?.name ?? "").localizedStandardContains(q) }
        }
        if section == .matches && !interests.isEmpty {
            return result.filter { overlap($0) > 0 }.sorted {
                let left = overlap($0), right = overlap($1)
                return left == right ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : left > right
            }
        }
        return result
    }
    private func overlap(_ item: Invitation) -> Int { interests.intersection(item.categories).count }

    var body: some View {
        Group {
            if onboarded {
                dashboard
            } else {
                InterestPicker(initial: [], firstRun: true) { selection in
                    saveTopics(selection)
                    onboarded = true
                }
            }
        }
        .tint(RadarPalette.lime)
        .task {
            do {
                catalog = try Catalog.bundled()
                loadFailed = false
            } catch {
                loadFailed = true
            }
        }
    }

    private var dashboard: some View {
        NavigationStack {
            ZStack {
                RadarBackdrop()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 15) {
                        hero
                        if section == .explore { categoryRail }
                        Text("\(visible.count) \(visible.count == 1 ? "Beta" : "Betas")")
                            .font(.subheadline.monospaced().weight(.medium))
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                        if loadFailed {
                            ContentUnavailableView("Katalog nicht verfügbar", systemImage: "wifi.exclamationmark",
                                                   description: Text("Die mitgelieferte Katalogdatei konnte nicht geladen werden."))
                        } else if catalog == nil {
                            ProgressView("Katalog wird geladen")
                                .frame(maxWidth: .infinity)
                        } else if visible.isEmpty {
                            empty
                        } else {
                            ForEach(visible) { item in
                                RadarRow(item: item, saved: bookmarks.contains(item.id)) {
                                    var updated = bookmarks
                                    if updated.remove(item.id) == nil { updated.insert(item.id) }
                                    storedBookmarks = updated.sorted().joined(separator: ",")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 22)
                }
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "App oder Thema suchen")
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
            .safeAreaInset(edge: .bottom, spacing: 0) { navRail }
            .sheet(isPresented: $editing) {
                InterestPicker(initial: interests, firstRun: false) {
                    saveTopics($0)
                    editing = false
                }
            }
            .sheet(isPresented: $info) { about }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("ÖFFENTLICHE BETAS", systemImage: "antenna.radiowaves.left.and.right")
                .font(.caption.monospaced().weight(.semibold))
                .tracking(1.7)
                .foregroundStyle(RadarPalette.lime)
            Text(section.rawValue)
                .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                .accessibilityAddTraits(.isHeader)
            Text(heroSubtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(alignment: .trailing) {
            Image(systemName: "scope")
                .font(.system(size: 106, weight: .ultraLight))
                .foregroundStyle(RadarPalette.lime.opacity(0.13))
                .rotationEffect(.degrees(-13))
                .padding(.trailing, 10)
                .accessibilityHidden(true)
        }
        .glassEffect(.regular.tint(RadarPalette.lime.opacity(0.11)), in: RoundedRectangle(cornerRadius: 28))
    }

    private var heroSubtitle: String {
        switch section {
        case .matches: interests.isEmpty ? "Öffentliche Einladungen für dein iPhone." : "Betas passend zu deinen Interessen."
        case .explore: "Entdecke den ganzen Katalog oder filtere nach einem Thema."
        case .saved: "Deine gemerkten Einladungen an einem Ort."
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

    private func categoryButton(_ name: String, icon: String, value: Topic?) -> some View {
        Button {
            topic = value
        } label: {
            Label(name, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 9)
                .foregroundStyle(topic == value ? RadarPalette.lime : Color.primary)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint((topic == value ? RadarPalette.lime : Color.white).opacity(0.13)).interactive(), in: Capsule())
        .accessibilityAddTraits(topic == value ? .isSelected : [])
    }

    private var navRail: some View {
        HStack(spacing: 4) {
            ForEach(Section.allCases) { item in
                Button {
                    if section != item { topic = nil; query = ""; section = item }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.icon).font(.body.weight(.semibold))
                        Text(item.rawValue).font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(section == item ? RadarPalette.lime : Color.secondary)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(section == item ? .isSelected : [])
            }
        }
        .padding(5)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28))
        .padding(.horizontal, 19)
        .padding(.bottom, 6)
    }

    private var empty: some View {
        ContentUnavailableView {
            Label(section == .saved && bookmarks.isEmpty ? "Noch nichts gemerkt" : "Keine Treffer",
                  systemImage: section == .saved ? "bookmark" : "magnifyingglass")
        } description: {
            Text(section == .saved && bookmarks.isEmpty
                 ? "Tippe bei einer Beta auf das Lesezeichen."
                 : "Probier einen anderen Suchbegriff oder öffne den ganzen Katalog.")
        } actions: {
            Button("Alles entdecken") { query = ""; topic = nil; section = .explore }
                .buttonStyle(.glass)
        }
    }

    private var about: some View {
        NavigationStack {
            List {
                SectionViewTitle(label: "TestFlight", subtitle: "Join öffnet Apples öffentliche Einladung. Installation und Teilnahme passieren in TestFlight. Plätze, Teilnahmebedingungen und Verfügbarkeit können sich jederzeit ändern.")
                if let catalog {
                    SectionViewTitle(label: "Katalogstand", subtitle: "\(catalog.checkedAt) · \(catalog.entries.count) Einladungen. Der Katalog ist offline lesbar und wird mit neuen Builds aktualisiert.")
                }
                Link("TestFlight im App Store", destination: URL(string: "https://apps.apple.com/app/testflight/id899247664")!)
                Link("Öffentliche Katalogquelle", destination: URL(string: "https://github.com/pluwen/awesome-testflight-link")!)
                SectionViewTitle(label: "Privatsphäre", subtitle: "Interessen und Merkliste bleiben auf diesem Gerät. Beta Radar ist unabhängig von Apple.")
            }
            .navigationTitle("Über Beta Radar")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { info = false } } }
        }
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

private struct RadarRow: View {
    @Environment(\.openURL) private var openURL
    @State private var cannotOpen = false
    let item: Invitation
    let saved: Bool
    let toggleSave: () -> Void

    private var topics: [Topic] { item.categories.compactMap(Topic.init(rawValue:)) }
    private var primary: Topic { topics.first ?? .other }

    private func openInvitationPage(_ url: URL) {
        openURL(url) { accepted in
            if !accepted { cannotOpen = true }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: primary.icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(primary.tint)
                    .frame(width: 46, height: 46)
                    .background(primary.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.name).font(.headline)
                    Text(topics.prefix(2).map(\.name).joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button(action: toggleSave) {
                    Image(systemName: saved ? "bookmark.fill" : "bookmark")
                        .foregroundStyle(saved ? RadarPalette.lime : Color.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(saved ? "Aus Merkliste entfernen" : "Auf Merkliste setzen")
            }
            if let url = item.joinURL {
                Button {
                    if let direct = URL(string: "itms-beta://testflight.apple.com/join/" + item.id) {
                        openURL(direct) { opened in
                            if !opened { openInvitationPage(url) }
                        }
                    } else {
                        openInvitationPage(url)
                    }
                } label: {
                    Label("Join", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 26)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Join: \(item.name) in TestFlight öffnen")
                .alert("Einladung konnte nicht geöffnet werden", isPresented: $cannotOpen) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Prüfe, ob TestFlight installiert ist, oder öffne den Link in Safari.")
                }
            }
        }
        .padding(13)
        .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 23))
        .overlay {
            RoundedRectangle(cornerRadius: 23).strokeBorder(.white.opacity(0.10))
                .allowsHitTesting(false)
        }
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
            RadarBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(RadarPalette.lime)
                        .frame(width: 88, height: 88)
                        .glassEffect(.regular.tint(RadarPalette.lime.opacity(0.16)), in: Circle())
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
                            .glassEffect(.regular.tint((active ? topic.tint : Color.white).opacity(active ? 0.21 : 0.06)).interactive(),
                                         in: RoundedRectangle(cornerRadius: 18))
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
                            .frame(maxWidth: .infinity, minHeight: 34)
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
            }
        }
    }
}

private enum RadarPalette {
    static let lime = Color(red: 0.79, green: 0.99, blue: 0.37)
}

private struct RadarBackdrop: View {
    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.047, blue: 0.075)
            RadialGradient(colors: [Color.indigo.opacity(0.40), .clear], center: .topTrailing, startRadius: 10, endRadius: 410)
            RadialGradient(colors: [RadarPalette.lime.opacity(0.14), .clear], center: .bottomLeading, startRadius: 16, endRadius: 360)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
