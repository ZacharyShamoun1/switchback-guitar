import SwiftUI
import SwitchbackCore

enum Tool: Hashable { case tuner, metronome, chords, chord(String) }

struct ToolsView: View {
    @Environment(Nav.self) private var nav
    var body: some View {
        @Bindable var nav = nav
        NavigationStack(path: $nav.tools) {
            List {
                row("Tuner", "Listens to one string at a time", "tuningfork", .tuner)
                row("Metronome", "With tap tempo and a gradual speed-up", "metronome", .metronome)
                row("Chords", "Shapes, sounds, and a check for buzzing strings", "guitars", .chords)
            }
            .listStyle(.plain).navigationTitle("Tools")
            .navigationDestination(for: Tool.self) { t in
                switch t {
                case .tuner: TunerView()
                case .metronome: MetronomeView()
                case .chords: ChordsView()
                case .chord(let n): ChordDetail(chord: ChordBook.chord(n) ?? ChordBook.all[0])
                }
            }
        }
    }
    private func row(_ t: String, _ d: String, _ i: String, _ v: Tool) -> some View {
        NavigationLink(value: v) {
            HStack(spacing: 16) {
                Image(systemName: i).font(.title2).frame(width: 34)
                VStack(alignment: .leading, spacing: 2) { Text(t).font(.title3.weight(.heavy)); Text(d).font(.subheadline).foregroundStyle(.secondary) }
            }.padding(.vertical, 10)
        }
    }
}

// MARK: Tuner

@MainActor @Observable
final class TunerModel {
    /// nil means pick the nearest string automatically.
    var locked: Int? { didSet { reading = nil; recent = [] } }
    private(set) var reading: Tuning.Reading?
    private(set) var done: Set<Int> = []
    private(set) var on = false
    var problem: String?
    @ObservationIgnored private let ear = PitchEar()
    @ObservationIgnored private var recent: [Double] = []
    @ObservationIgnored private var quiet = 0
    @ObservationIgnored private var steady = 0
    @ObservationIgnored private var muted = false
    @ObservationIgnored var onAllTuned: (() -> Void)?

    func start() async {
        problem = nil
        do {
            try await ear.start { [weak self] p in self?.heard(p) }
            // Left the screen while the permission question was up.
            if Task.isCancelled { ear.stop() } else { on = true }
        } catch { problem = error.localizedDescription }
    }
    func stop() { ear.stop(); on = false; reading = nil; AudioSetup.release() }

    private func heard(_ p: PitchFinder.Pitch?) {
        guard !muted else { return }
        guard let p, p.clarity > 0.85 else {
            quiet += 1
            if quiet > 25 { reading = nil; recent = []; steady = 0 }
            return
        }
        quiet = 0
        // The middle of the last few readings ignores the odd wild one.
        if let l = recent.last, abs(1200 * log2(p.frequency / l)) > 80 { recent = [] }
        recent.append(p.frequency); if recent.count > 5 { recent.removeFirst() }
        guard recent.count >= 3 else { return }
        let r = Tuning.read(recent.sorted()[recent.count / 2], string: locked)
        steady = r.inTune && r.string == reading?.string ? steady + 1 : 0
        reading = r
        if steady >= 6, !done.contains(r.string) {
            done.insert(r.string)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if done.count == 6 { onAllTuned?() }
        }
    }
    /// Plays the right note, ignoring the microphone while it sounds.
    func hear(_ s: Int) {
        muted = true
        OneShot.shared.string(Chord.openStrings[s], mode: nil)
        Task { try? await Task.sleep(for: .seconds(2.6)); OneShot.shared.stop(); muted = false; recent = [] }
    }
}

struct TunerView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scene
    @State private var model = TunerModel()

    var body: some View {
        let r = model.reading, good = r?.inTune == true
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 4) {
                    Text(r.map { Chord.stringNames[$0.string] } ?? model.locked.map { Chord.stringNames[$0] } ?? "–").font(.display(120))
                    Text(r.map { Chord.stringLabels[$0.string] } ?? model.locked.map { Chord.stringLabels[$0] } ?? "Pluck one string").font(.headline)
                    Gauge(cents: r?.cents).frame(height: 64).padding(.horizontal, 24).padding(.top, 10)
                    Text(r.map(Tuning.advice) ?? "Let it ring").font(.title3.weight(.heavy)).multilineTextAlignment(.center).frame(minHeight: 56)
                }
                .padding(.vertical, 18).padding(.horizontal, 16).frame(maxWidth: .infinity)
                .background(good ? Color(hex: 0x1B7F46) : .primary.opacity(0.07)).foregroundStyle(good ? .white : .primary)
                .accessibilityElement(children: .combine)

                VStack(alignment: .leading, spacing: 14) {
                    if let p = model.problem { ProblemNote(text: p); Button("Try again") { Task { await model.start() } }.buttonStyle(SmallButton()) }
                    HStack(spacing: 6) {
                        ForEach(0..<6, id: \.self) { s in
                            Button { model.locked = model.locked == s ? nil : s } label: {
                                VStack(spacing: 0) { Text(Chord.stringNames[s]).font(.title3.weight(.black)); Image(systemName: model.done.contains(s) ? "checkmark" : "minus").font(.caption2.weight(.black)).opacity(model.done.contains(s) ? 1 : 0.2) }
                            }
                            .buttonStyle(SmallButton(on: model.locked == s)).accessibilityLabel(Chord.stringLabels[s] + (model.done.contains(s) ? ", in tune" : ""))
                        }
                    }
                    Text(model.locked == nil ? "Thickest string on the left. Tap a string to lock onto it, which helps when it's far out of tune or newly replaced."
                         : "Locked to the \(Chord.stringLabels[model.locked!]). Tap it again to go back to automatic.").font(.subheadline).foregroundStyle(.secondary)
                    if let s = model.locked { Button("Hear the right note") { model.hear(s) }.buttonStyle(SmallButton()) }
                }.padding(.horizontal, 16)
            }
        }
        .navigationTitle("Tuner").navigationBarTitleDisplayMode(.inline)
        .keepAwake(model.on)
        .task { model.onAllTuned = { store.log.tunedOn = store.today }; await model.start() }
        .onDisappear { model.stop() }
        .onChange(of: scene) { old, s in
            if s == .background { model.stop() } else if s == .active, old != .active, !model.on, model.problem == nil { Task { await model.start() } }
        }
    }
}

private struct Gauge: View {
    let cents: Double?
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, x = w / 2 + min(50, max(-50, cents ?? 0)) / 50 * (w / 2 - 6)
            ZStack(alignment: .topLeading) {
                ForEach(-5...5, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1).frame(width: i == 0 ? 4 : 2, height: i == 0 ? 40 : 18).opacity(i == 0 ? 1 : 0.35)
                        .position(x: w / 2 + Double(i) / 5 * (w / 2 - 6), y: 32)
                }
                Capsule().frame(width: 10, height: 60).position(x: x, y: 32).opacity(cents == nil ? 0.15 : 1).animation(.easeOut(duration: 0.12), value: x)
            }
        }
    }
}

// MARK: Metronome

@MainActor @Observable
final class MetronomeModel {
    var bpm = 60 { didSet { if bpm != oldValue, !stepping { restart() } } }
    var beats = 4 { didSet { restart() } }
    var clicks = 1 { didSet { restart() } }
    /// Bars between speed-ups. 0 means off.
    var climb = 0 { didSet { restart() } }
    private(set) var on = false
    @ObservationIgnored private let speaker = Speaker()
    @ObservationIgnored private var bars: [(start: Double, bpm: Int)] = []
    @ObservationIgnored private var end = 0.0
    @ObservationIgnored private var count = 0
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var taps: [Double] = []
    @ObservationIgnored private var stepping = false
    @ObservationIgnored private var since: Date?
    @ObservationIgnored var onPractice: ((Date?) -> Void)?

    init() { speaker.onInterrupt = { [weak self] in self?.stop() } }

    func start() {
        guard !on else { return }
        do { try AudioSetup.activate(.play); try speaker.start() } catch { return }
        on = true; since = since ?? Date(); run += 1; bars = []; end = 0; count = 0
        let r = run, first = bpm
        Task {
            var next = first
            while r == run, on {
                // Stay a couple of seconds ahead, no further, so changes are heard quickly.
                while r == run, on, end < (speaker.heardFrames ?? 0) + 2 * Studio.rate {
                    if climb > 0, count > 0, count % climb == 0 { next = min(220, next + 2) }
                    let x = await Studio.shared.bar(bpm: Double(next), beats: beats, clicks: clicks)
                    guard r == run, on else { return }
                    speaker.queue(x); bars.append((end, next)); end += Double(x.count); count += 1
                    if count == 1 { speaker.play() }
                    if bars.count > 40 { bars.removeFirst(20) }
                }
                if let b = bar, b.bpm != bpm { stepping = true; bpm = b.bpm; stepping = false }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }
    func stop() { guard on else { return }; pending?.cancel(); on = false; run += 1; speaker.stop(); onPractice?(since); since = nil }
    @ObservationIgnored private var pending: Task<Void, Never>?
    /// Waits for a moment so dragging the slider doesn't stutter.
    private func restart() {
        guard on else { return }
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled, on else { return }
            on = false; run += 1; speaker.stop(); start()
        }
    }
    private var bar: (start: Double, bpm: Int)? { speaker.heardFrames.flatMap { f in bars.last { $0.start <= f } } }
    var beat: Int? {
        guard on, let f = speaker.heardFrames, let b = bar else { return nil }
        return min(beats - 1, Int((f - b.start) / (Studio.rate * 60 / Double(b.bpm))))
    }
    func tap() {
        let t = ProcessInfo.processInfo.systemUptime
        if let l = taps.last, t - l > 2.5 { taps = [] }
        taps.append(t); taps = taps.suffix(6)
        if taps.count > 2 { bpm = min(220, max(30, Int((60 * Double(taps.count - 1) / (t - taps[0])).rounded()))) }
    }
}

struct MetronomeView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scene
    @State private var m = MetronomeModel()
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 14) {
                    Text("\(m.bpm)").font(.display(120)).monospacedDigit()
                    Text("beats a minute").font(.headline)
                    TimelineView(.animation(paused: !m.on)) { _ in
                        let now = m.beat
                        HStack(spacing: 8) {
                            ForEach(0..<m.beats, id: \.self) { i in
                                RoundedRectangle(cornerRadius: 8).fill(now == i ? Color(hex: 0xFFD02E) : .white.opacity(0.22)).frame(height: 44)
                                    .overlay { if i == 0 { RoundedRectangle(cornerRadius: 8).strokeBorder(.white, lineWidth: 3) } }
                            }
                        }
                    }.accessibilityHidden(true)
                }
                .padding(20).frame(maxWidth: .infinity).background(Color(hex: 0x1D3FC4)).foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        Button(m.on ? "Stop" : "Start") { m.on ? m.stop() : m.start() }.buttonStyle(BigButton())
                        Text("Tap tempo").font(.title3.weight(.heavy)).frame(maxWidth: .infinity, minHeight: 58)
                            .overlay { Capsule().strokeBorder(.primary, lineWidth: 2) }
                            .modifier(TouchDown { m.tap() }).accessibilityAddTraits(.isButton).accessibilityAction { m.tap() }
                    }
                    HStack {
                        Slider(value: .init(get: { Double(m.bpm) }, set: { m.bpm = Int($0) }), in: 30...220).accessibilityLabel("Tempo")
                        Stepper("Tempo", value: $m.bpm, in: 30...220).labelsHidden()
                    }
                    Picker("Beats per bar", selection: $m.beats) { ForEach([2, 3, 4, 6], id: \.self) { Text("\($0) beats").tag($0) } }.pickerStyle(.segmented)
                    Picker("Clicks per beat", selection: $m.clicks) { Text("1 click").tag(1); Text("2 clicks").tag(2); Text("3 clicks").tag(3) }.pickerStyle(.segmented)
                    Picker("Speed up", selection: $m.climb) { Text("Steady").tag(0); Text("+2 every 8 bars").tag(8); Text("+2 every 4").tag(4) }.pickerStyle(.segmented)
                    Text("For chord changes, strum on beat 1 and use the other beats to move. If you miss two in a row, slow down.").font(.subheadline).foregroundStyle(.secondary)
                }.padding(.horizontal, 16)
            }
        }
        .navigationTitle("Metronome").navigationBarTitleDisplayMode(.inline).keepAwake(m.on)
        .onAppear { m.onPractice = { store.practiced(since: $0) } }
        .onDisappear { m.stop() }
        .onChange(of: scene) { _, s in if s == .background { m.stop() } }
    }
}

// MARK: Chords

struct ChordsView: View {
    @Environment(Store.self) private var store
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(ChordBook.all) { c in
                    let k = ChordColor.of(c.name), known = store.log.known.contains(c.name)
                    NavigationLink(value: Tool.chord(c.name)) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { Text(c.name).font(.title3.weight(.black)).lineLimit(1).minimumScaleFactor(0.5); Spacer(minLength: 0); if known { Image(systemName: "checkmark").font(.caption.weight(.black)) } }
                            ChordDiagram(chord: c, ink: k.ink, paper: k.fill)
                        }.padding(10).background(k.fill, in: .rect(cornerRadius: 14)).foregroundStyle(k.ink)
                    }.accessibilityLabel(c.say + (known ? ", you know this" : ""))
                }
            }.padding(16)
        }.navigationTitle("Chords")
    }
}

/// Listens for each string of a chord, to find the ones that buzz or don't ring.
@MainActor @Observable
final class StringCheck {
    private(set) var on = false
    private(set) var ringing: Set<Int> = []
    var problem: String?
    @ObservationIgnored private let ear = PitchEar()
    @ObservationIgnored private var last: Int?
    @ObservationIgnored private var streak = 0
    let chord: Chord
    init(_ c: Chord) { chord = c }
    var remaining: [Int] { chord.notes.map(\.string).filter { !ringing.contains($0) } }

    func start() async {
        ringing = []; problem = nil; last = nil; streak = 0
        do { try await ear.start { [weak self] p in self?.heard(p) }; on = true } catch { problem = error.localizedDescription }
    }
    func stop() { if on { on = false; ear.stop(); AudioSetup.release() } }
    private func heard(_ p: PitchFinder.Pitch?) {
        // A dead or buzzing string either has no clear pitch or dies before this many readings.
        guard on, let p, p.clarity > 0.9, let n = chord.notes.first(where: { abs(Tuning.cents(p.frequency, to: $0.midi)) < 45 }) else { last = nil; streak = 0; return }
        streak = n.string == last ? streak + 1 : 1; last = n.string
        if streak >= 7, !ringing.contains(n.string) {
            ringing.insert(n.string); UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            if remaining.isEmpty { stop() }
        }
    }
}

struct ChordDetail: View {
    let chord: Chord
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scene
    @State private var check: StringCheck
    init(chord: Chord) { self.chord = chord; _check = State(initialValue: StringCheck(chord)) }

    var body: some View {
        let k = ChordColor.of(chord.name), others = store.log.knownInOrder.filter { $0 != chord.name }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Text(chord.name).font(.display(80)).lineLimit(1).minimumScaleFactor(0.3).frame(maxWidth: .infinity)
                    ChordDiagram(chord: chord, ink: k.ink, paper: k.fill, ringing: check.ringing).frame(width: 170)
                }.padding(16).background(k.fill).foregroundStyle(k.ink)
                VStack(alignment: .leading, spacing: 16) {
                    Text(chord.strumTip)
                    if !check.on { Button("Hear it") { OneShot.shared.chord(chord) }.buttonStyle(BigButton()) }
                    checking
                    Toggle("I know this chord", isOn: .init(get: { store.log.known.contains(chord.name) }, set: { on in
                        store.log.known.removeAll { $0 == chord.name }; if on { store.log.known.append(chord.name) }
                    }))
                    if !others.isEmpty {
                        Divider()
                        Text("Getting here from").font(.title3.weight(.heavy))
                        ForEach(others, id: \.self) { n in
                            HStack(alignment: .top, spacing: 12) {
                                ChordTag(name: n)
                                Text(SwitchGuide.steps(from: ChordBook.chord(n)!, to: chord).joined(separator: " ")).font(.subheadline)
                            }
                        }
                    }
                    Text("Finger 1 is your index, 2 middle, 3 ring, 4 pinky. X means don't play that string. O means play it open.").font(.footnote).foregroundStyle(.secondary)
                }.padding(.horizontal, 16)
            }.padding(.bottom, 24)
        }
        .navigationTitle(chord.say).navigationBarTitleDisplayMode(.inline).keepAwake(check.on)
        .onDisappear { check.stop(); OneShot.shared.stop() }
        .onChange(of: scene) { _, s in if s == .background { check.stop() } }
    }

    @ViewBuilder private var checking: some View {
        if let p = check.problem { ProblemNote(text: p) }
        if check.on {
            VStack(alignment: .leading, spacing: 10) {
                Text("Hold the chord and pluck one string at a time.").font(.body.weight(.semibold))
                if let s = check.remaining.first {
                    Text("Still waiting for a clear note from the \(Chord.stringLabels[s]). If it buzzes, press closer to the fret or check that another finger isn't touching it.").font(.subheadline).foregroundStyle(.secondary)
                }
                Button("Stop checking") { check.stop() }.buttonStyle(SmallButton())
            }
        } else {
            if !check.ringing.isEmpty, check.remaining.isEmpty { Label("Every string rings", systemImage: "checkmark.circle.fill").font(.body.weight(.bold)) }
            Button("Check my strings") { OneShot.shared.stop(); Task { await check.start() } }.buttonStyle(SmallButton())
        }
    }
}
