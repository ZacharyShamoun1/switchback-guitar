import AVFAudio
import SwiftUI
import SwitchbackCore

struct PlayerView: View {
    @State private var model: PlayerModel
    @State private var picking = false
    @State private var editing = false
    @Environment(\.scenePhase) private var scene
    @Environment(\.dismiss) private var dismiss

    init(song: Song, store: Store) { _model = State(initialValue: PlayerModel(song: song, store: store)) }

    private var modes: [PlayerModel.Mode] { model.song.matchesRecording ? PlayerModel.Mode.allCases : [.band, .wait] }

    var body: some View {
        VStack(spacing: 0) {
            Stage(model: model)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Play with", selection: $model.mode) { ForEach(modes) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                    if let p = model.problem { ProblemNote(text: p) }
                    switch model.mode {
                    case .band: BandControls(model: model)
                    case .wait: waitControls
                    case .recording: RecordingControls(model: model, picking: $picking)
                    }
                    if let g = model.grades, model.phase == .idle { GradeCard(grades: g) }
                    if !model.song.matchesRecording, !model.song.recordingNote.isEmpty {
                        Text(model.song.recordingNote).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(model.song.title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.song.kind == .custom { Button("Edit") { model.stop(); editing = true } }
        }
        .toolbar(.hidden, for: .tabBar)
        .keepAwake(model.playing)
        .onDisappear { model.stop() }
        .onChange(of: scene) { _, s in if s == .background { model.stop() } }
        .sheet(isPresented: $picking) { TrackPicker(model: model) }
        .sheet(isPresented: $editing, onDismiss: { dismiss() }) { SongEditor(song: model.song) }
    }

    private var waitControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.playing ? "\(model.wait.hits) played" : "The song waits until it hears the right chord. There's no beat to keep up with.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button(model.phase == .idle ? "Start" : "Stop") { model.toggle() }.buttonStyle(BigButton())
            if model.playing { Button("Skip this chord") { model.skip() }.buttonStyle(SmallButton()) }
        }
    }
}

private struct BandControls: View {
    @Bindable var model: PlayerModel
    @State private var headphones = AudioSetup.headphones
    private let speeds = [("Slow", 60), ("Easy", 75), ("Medium", 90), ("Fast", 120)]

    var body: some View {
        @Bindable var store = model.store
        VStack(alignment: .leading, spacing: 14) {
            Button { model.toggle() } label: {
                if model.phase == .loading { ProgressView().tint(Color(uiColor: .systemBackground)) } else { Text(model.playing ? "Stop" : "Play") }
            }.buttonStyle(BigButton())
            if model.playing, let g = model.grades {
                Text("\(g.count(.onTime)) on time, \(g.count(.late)) late, \(g.count(.missed)) missed").font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            Group {
                HStack(spacing: 6) {
                    ForEach(speeds, id: \.1) { n, v in
                        Button { model.bpm = v } label: { VStack(spacing: 0) { Text(n); Text("\(v)").font(.caption) } }.buttonStyle(SmallButton(on: model.bpm == v))
                    }
                }
                Stepper(value: $model.bpm, in: 40...160, step: 5) {
                    VStack(alignment: .leading) {
                        Text("\(model.bpm) beats a minute").font(.body.weight(.semibold)).monospacedDigit()
                        Text("\(Int(model.timeline.switchesPerMinute(bpm: model.bpm).rounded())) switches a minute").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Divider()
                Toggle(isOn: $model.scoring) {
                    VStack(alignment: .leading) {
                        Text("Score my switches")
                        Text(headphones ? "Listens while you play and tells you which switches were late." : "Needs headphones, so it hears you and not the band.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }.disabled(!headphones)
                Toggle("Drums", isOn: $store.log.band.drums)
                Toggle("Bass", isOn: $store.log.band.bass)
                Toggle("Guitar strums", isOn: $store.log.band.guitar)
                if model.song.hasMelody { Toggle("Tune", isOn: $store.log.band.melody) }
                Toggle("Click", isOn: $store.log.band.click)
                Toggle("Double tap when it's time to move", isOn: $store.log.band.cue)
                LabeledContent("Strum") { Picker("Strum", selection: $store.log.band.strum) { ForEach(Timeline.Strum.allCases, id: \.self) { Text($0.label).tag($0) } } }
                LabeledContent("Start moving") {
                    Picker("Start moving", selection: $store.log.band.lead) { Text("1 beat early").tag(1); Text("2 beats early").tag(2); Text("3 beats early").tag(3) }
                }
            }
            .disabled(model.phase != .idle)
        }
        .task {
            // Notices headphones being plugged in or out.
            headphones = AudioSetup.headphones
            for await _ in NotificationCenter.default.notifications(named: AVAudioSession.routeChangeNotification) { headphones = AudioSetup.headphones }
        }
    }
}

private struct GradeCard: View {
    let grades: SongGrader
    var body: some View {
        let total = grades.marks.count
        VStack(alignment: .leading, spacing: 8) {
            Text(total == 0 ? "Nothing to score yet" : "\(grades.count(.onTime)) of \(total) on time").font(.title3.weight(.heavy))
            if total > 0 { Text("\(grades.count(.late)) late, \(grades.count(.missed)) not heard") }
            if let t = grades.trouble { Text("\(t) gave you the most trouble. Try a slower speed, or the one-minute test with \(t).") }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.07), in: .rect(cornerRadius: 14))
    }
}

private struct RecordingControls: View {
    @Bindable var model: PlayerModel
    @Binding var picking: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Source", selection: $model.source) { ForEach(PlayerModel.Source.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
            if let c = model.song.capo {
                Label(c == 0 ? "No capo needed" : "Put your capo on fret \(c)", systemImage: "guitars").font(.body.weight(.semibold))
            }
            if model.source == .appleMusic { appleMusic } else { other }
            if model.playing { model.map == nil ? AnyView(tapping) : AnyView(adjusting) }
            if !model.song.recordingNote.isEmpty { Text(model.song.recordingNote).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private var appleMusic: some View {
        if let t = model.track {
            HStack {
                VStack(alignment: .leading) { Text(t.title).font(.body.weight(.semibold)); Text(t.artist).font(.footnote).foregroundStyle(.secondary) }
                Spacer()
                Button("Change") { picking = true }.disabled(model.phase != .idle)
            }
            Button(model.phase == .idle ? "Play the song" : model.phase == .loading ? "Loading" : "Stop") { model.toggle() }
                .buttonStyle(BigButton()).disabled(model.phase == .loading)
            if model.phase == .idle {
                if model.savedMap != nil {
                    Text("This song is lined up, so the chords will follow it.").font(.subheadline).foregroundStyle(.secondary)
                    Button("Line it up again") { model.forgetSync() }.buttonStyle(SmallButton())
                } else {
                    Text("The first time, you tap along so the app can learn the beat. After that it remembers.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        } else {
            Text("Pick the song once and Switchback plays it with your chords scrolling along. This needs an Apple Music subscription.").font(.subheadline).foregroundStyle(.secondary)
            Button("Find the song") { picking = true }.buttonStyle(BigButton())
        }
    }

    @ViewBuilder private var other: some View {
        if model.phase == .idle {
            Text("Start the song in another app or on a speaker, then come back here.").font(.subheadline).foregroundStyle(.secondary)
            Button("I'm ready to tap") { model.start() }.buttonStyle(BigButton())
        } else { Button("Stop") { model.stop() }.buttonStyle(SmallButton()) }
    }

    private var tapping: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Taps count the moment a finger lands, not when it lifts.
            Text(model.source == .other && model.savedMap != nil ? "Tap once on a strong beat" : "Tap on every beat")
                .font(.title2.weight(.heavy)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 96)
                .background(Color(hex: 0x1D3FC4), in: .rect(cornerRadius: 20))
                .modifier(TouchDown { model.tap() })
                .accessibilityAddTraits(.isButton).accessibilityAction { model.tap() }
            if model.source == .other, model.savedMap != nil {
                Button("Learn the speed again") { model.forgetSync(); model.start() }.buttonStyle(SmallButton())
            }
        }
    }

    private var adjusting: some View {
        let first = model.timeline.segments[0].chord
        return VStack(alignment: .leading, spacing: 8) {
            Text(model.song.listenFor.isEmpty ? "To check by ear, strum \(first) and let it ring. If it clashes with the song, press Next chord." : model.song.listenFor)
                .font(.subheadline).foregroundStyle(.secondary)
            Text(model.firstChordOnce ? "Press when \(first) starts" : "Press when the pattern restarts on \(first)")
                .font(.title3.weight(.heavy)).foregroundStyle(ChordColor.of(first).ink).frame(maxWidth: .infinity, minHeight: 64)
                .background(ChordColor.of(first).fill, in: .rect(cornerRadius: 16))
                .modifier(TouchDown { model.markStart() })
                .accessibilityAddTraits(.isButton).accessibilityAction { model.markStart() }
            HStack(spacing: 6) {
                Button("1 beat sooner") { model.shift(beats: 1) }.buttonStyle(SmallButton())
                Button("Next chord") { model.nextChord() }.buttonStyle(SmallButton())
                Button("1 beat later") { model.shift(beats: -1) }.buttonStyle(SmallButton())
            }
            HStack(spacing: 6) {
                Button("A bit sooner") { model.shift(seconds: -0.05) }.buttonStyle(SmallButton())
                Button("A bit later") { model.shift(seconds: 0.05) }.buttonStyle(SmallButton())
            }
            HStack(spacing: 6) {
                Button("Chords half as fast") { model.scale(0.5) }.buttonStyle(SmallButton())
                Button("Chords twice as fast") { model.scale(2) }.buttonStyle(SmallButton())
            }
        }
    }
}

/// Fires as soon as a finger touches down.
struct TouchDown: ViewModifier {
    let action: () -> Void
    @State private var down = false
    func body(content: Content) -> some View {
        content.opacity(down ? 0.75 : 1).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !down { down = true; action() } }
                .onEnded { _ in down = false })
    }
}

struct TrackPicker: View {
    let model: PlayerModel
    @State private var words = ""
    @State private var results: [PracticeLog.Track] = []
    @State private var state = "Searching"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if results.isEmpty { Text(state).foregroundStyle(.secondary) }
                ForEach(results) { t in
                    Button { model.track = t; dismiss() } label: {
                        HStack(spacing: 12) {
                            AsyncImage(url: t.artwork.flatMap(URL.init(string:))) { $0.resizable() } placeholder: { Color.primary.opacity(0.1) }
                                .frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 6))
                            VStack(alignment: .leading) { Text(t.title).font(.body.weight(.semibold)); Text(t.artist).font(.footnote).foregroundStyle(.secondary) }
                        }
                    }.foregroundStyle(.primary)
                }
            }
            .searchable(text: $words, placement: .navigationBarDrawer(displayMode: .always), prompt: "Song and artist")
            .onSubmit(of: .search) { Task { await search() } }
            .navigationTitle("Pick the recording").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task { words = model.song.title + " " + model.song.artist; await search() }
        }
    }
    private func search() async {
        state = "Searching"; results = []
        do { results = try await MusicSearch.find(words); if results.isEmpty { state = "No songs found. Try fewer words." } }
        catch { state = "Couldn't search. Check your connection and try again." }
    }
}
