import SwiftUI
import SwitchbackCore

@main
struct SwitchbackApp: App {
    @State private var store = Store()
    @State private var nav = Nav()
    @Environment(\.scenePhase) private var scene

    private var scheme: ColorScheme? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-dark") { return .dark }
        #endif
        return nil
    }

    var body: some Scene {
        WindowGroup {
            Root().environment(store).environment(nav).preferredColorScheme(scheme)
                .onChange(of: scene) { _, s in if s != .active { store.saveNow() } }
        }
    }
}

enum AppTab: String, Hashable { case today, songs, switches, tools }

/// Lets one screen send you to another.
@MainActor @Observable
final class Nav {
    var tab: AppTab = .today
    var songs: [String] = []
    var tools: [Tool] = []
    var pair: ChordPair?

    init() {
        #if DEBUG
        let d = UserDefaults.standard
        if let t = d.string(forKey: "tab").flatMap(AppTab.init) { tab = t }
        if let s = d.string(forKey: "song") { tab = .songs; songs = [s] }
        if let t = d.string(forKey: "tool") {
            tab = .tools
            tools = t == "tuner" ? [.tuner] : t == "metronome" ? [.metronome] : t == "chords" ? [.chords] : [.chord(t)]
        }
        #endif
    }
    func open(song: String) { songs = [song]; tab = .songs }
    func open(tool: Tool) { tools = [tool]; tab = .tools }
    func test(_ p: ChordPair) { pair = p; tab = .switches }
}

struct Root: View {
    @Environment(Store.self) private var store
    @Environment(Nav.self) private var nav

    var body: some View {
        @Bindable var nav = nav
        TabView(selection: $nav.tab) {
            TodayView().tabItem { Label("Today", systemImage: "checklist") }.tag(AppTab.today)
            SongsView().tabItem { Label("Songs", systemImage: "music.note.list") }.tag(AppTab.songs)
            SwitchesView().tabItem { Label("Switches", systemImage: "arrow.left.arrow.right") }.tag(AppTab.switches)
            ToolsView().tabItem { Label("Tools", systemImage: "tuningfork") }.tag(AppTab.tools)
        }
        .tint(.primary)
        .toggleStyle(SwitchToggleStyle(tint: Color(hex: 0x1B7F46)))
        .sheet(isPresented: .init(get: { !store.log.onboarded }, set: { if !$0 { store.log.onboarded = true } })) { Welcome() }
    }
}

/// First launch: which chords do you already know?
struct Welcome: View {
    @Environment(Store.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Which chords can you play?").font(.display(30))
            Text("Switchback picks songs and drills from these. You can change them any time under Tools, then Chords.").foregroundStyle(.secondary)
            ScrollView { KnownPicker() }
            Button("Start playing") { store.log.onboarded = true }.buttonStyle(BigButton()).disabled(store.log.known.count < 2)
        }
        .padding(20).padding(.top, 12).interactiveDismissDisabled()
    }
}

struct KnownPicker: View {
    @Environment(Store.self) private var store
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 10)], spacing: 10) {
            ForEach(ChordBook.all) { c in
                let on = store.log.known.contains(c.name), k = ChordColor.of(c.name)
                Button {
                    if on { store.log.known.removeAll { $0 == c.name } } else { store.log.known.append(c.name) }
                } label: {
                    Text(c.name).font(.title3.weight(.black)).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, minHeight: 60)
                        .background(on ? k.fill : .primary.opacity(0.06), in: .rect(cornerRadius: 14)).foregroundStyle(on ? k.ink : .primary)
                        .overlay(alignment: .topTrailing) { if on { Image(systemName: "checkmark").font(.caption.weight(.black)).foregroundStyle(k.ink).padding(8) } }
                }
                .accessibilityLabel(c.say).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
