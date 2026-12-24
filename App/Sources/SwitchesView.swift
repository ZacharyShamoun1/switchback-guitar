import Charts
import SwiftUI
import SwitchbackCore

@MainActor @Observable
final class SwitchTest {
    enum Phase: Equatable { case ready, countdown(Int), running, done }
    private(set) var phase: Phase = .ready
    private(set) var left = 60
    private(set) var count = 0
    private(set) var hearing: String?
    var problem: String?
    @ObservationIgnored private let ear = ChordEar()
    @ObservationIgnored private var counter = SwitchCounter()
    @ObservationIgnored private var task: Task<Void, Never>?
    var byMic = true

    var busy: Bool { switch phase { case .countdown, .running: true; default: false } }

    /// The guess is where the number wheel starts when counting by hand.
    func start(_ p: ChordPair, guess: Int) {
        problem = nil; count = 0; hearing = nil; left = 60; counter = SwitchCounter()
        phase = .countdown(3)
        let mic = byMic
        task = Task {
            do {
                if mic {
                    try await ear.start([p.first, p.second]) { [weak self] r in
                        guard let self else { return }
                        self.hearing = r.chord ?? (r.level < 0.001 ? nil : self.hearing)
                        if self.phase == .running { self.counter.add(r); self.count = self.counter.count }
                    }
                } else { try AudioSetup.activate(.play) }
            } catch { if !Task.isCancelled { phase = .ready; problem = error.localizedDescription }; return }
            // Cancelled while the permission question was up.
            if Task.isCancelled { ear.stop(); return }
            for n in [3, 2, 1] {
                phase = .countdown(n); OneShot.shared.beep(high: false)
                try? await Task.sleep(for: .seconds(1)); if Task.isCancelled { return }
            }
            OneShot.shared.beep(high: true)
            phase = .running
            let end = ContinuousClock.now + .seconds(60)
            while ContinuousClock.now < end {
                let s = (end - ContinuousClock.now).components
                left = Int(s.seconds) + (s.attoseconds > 0 ? 1 : 0)
                try? await Task.sleep(for: .milliseconds(100)); if Task.isCancelled { return }
            }
            ear.stop(); left = 0; if !mic { count = min(120, guess) }; phase = .done
            OneShot.shared.beep(high: true)
        }
    }
    func cancel() {
        task?.cancel(); task = nil; ear.stop(); hearing = nil
        if phase != .ready { phase = .ready; OneShot.shared.stop(); AudioSetup.release() }
    }
    func setCount(_ n: Int) { count = n }
}

struct SwitchesView: View {
    @Environment(Store.self) private var store
    @Environment(Nav.self) private var nav
    @Environment(\.scenePhase) private var scene
    @State private var test = SwitchTest()
    @State private var chosen: ChordPair?
    @State private var adding = false

    private var pair: ChordPair { chosen ?? store.log.weakestPair ?? ChordPair("A", "D") }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    board
                    VStack(alignment: .leading, spacing: 18) {
                        controls
                        if !test.busy { Divider(); history }
                    }.padding(.horizontal, 16)
                }.padding(.bottom, 24)
            }
            .navigationTitle("Switches").navigationBarTitleDisplayMode(.inline)
            .keepAwake(test.busy)
            .onChange(of: nav.pair, initial: true) { _, p in if let p { test.cancel(); chosen = p; nav.pair = nil } }
            .onChange(of: nav.tab) { _, t in if t != .switches { test.cancel() } }
            .onChange(of: scene) { _, s in if s == .background { test.cancel() } }
            .sheet(isPresented: $adding) { AddScore(pair: pair).presentationDetents([.medium]) }
        }
    }

    private var board: some View {
        HStack(spacing: 0) {
            ForEach([pair.first, pair.second], id: \.self) { n in
                let k = ChordColor.of(n), c = ChordBook.chord(n) ?? ChordBook.all[0]
                VStack(spacing: 8) {
                    Text(n).font(.display(46)).lineLimit(1).minimumScaleFactor(0.4)
                    ChordDiagram(chord: c, ink: k.ink, paper: k.fill).frame(maxWidth: 124)
                }
                .padding(14).frame(maxWidth: .infinity).background(k.fill).foregroundStyle(k.ink)
                .overlay { if test.busy, test.hearing == n { Rectangle().strokeBorder(k.ink, lineWidth: 6) } }
            }
        }
    }

    @ViewBuilder private var controls: some View {
        if let p = test.problem {
            ProblemNote(text: p)
            Button("Count it myself instead") { test.byMic = false; test.problem = nil }.buttonStyle(SmallButton())
        }
        switch test.phase {
        case .ready:
            if store.log.pairs.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.log.pairs) { p in Button("\(p.first) \(p.second)") { chosen = p }.buttonStyle(SmallButton(on: p == pair)).fixedSize() }
                    }
                }
            }
            Text("Strum one chord, switch, strum the other, and keep going for a minute. Every switch counts as one.").foregroundStyle(.secondary)
            Button("Start the minute") { test.start(pair, guess: store.log.history(pair).last?.count ?? 20) }.buttonStyle(BigButton())
            Toggle(isOn: Bindable(test).byMic) {
                VStack(alignment: .leading) {
                    Text("Count for me")
                    Text("Uses the microphone. Nothing is recorded or sent anywhere.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        case .countdown(let n):
            big("\(n)", "Get your \(pair.first) ready")
            Button("Cancel") { test.cancel() }.buttonStyle(SmallButton())
        case .running:
            big(test.byMic ? "\(test.count)" : "\(test.left)", test.byMic ? "\(test.left) seconds left" : "Count each clean switch")
            Button("Stop") { test.cancel() }.buttonStyle(SmallButton())
        case .done:
            if test.byMic {
                big("\(test.count)", verdict)
                Stepper("Fix the count if it's off", value: counted, in: 0...200)
            } else {
                Text("How many did you count?").font(.title2.weight(.heavy))
                Picker("Switches", selection: counted) { ForEach(0...120, id: \.self) { Text("\($0)").tag($0) } }.pickerStyle(.wheel).frame(height: 170)
            }
            Button("Save") {
                store.log.scores.append(Score(date: Date(), pair: pair, count: test.count, heardByMic: test.byMic))
                store.log.addPractice(60); let p = pair; test.cancel(); chosen = p
            }.buttonStyle(BigButton())
            Button("Don't save") { test.cancel() }.buttonStyle(SmallButton())
        }
    }

    private var counted: Binding<Int> { .init(get: { test.count }, set: { test.setCount($0) }) }
    private var verdict: String {
        let b = store.log.best(pair) ?? 0, n = test.count
        if n > b, b > 0 { return "New best, up from \(b)" }
        if n >= PracticeLog.target { return "You passed \(PracticeLog.target)" }
        return "\(PracticeLog.target - n) more to reach \(PracticeLog.target)"
    }
    private func big(_ n: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(n).font(.display(120)).monospacedDigit().contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.5)
            Text(l).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }

    @ViewBuilder private var history: some View {
        let h = store.log.history(pair)
        HStack {
            Text("\(pair.label) scores").font(.title3.weight(.heavy))
            Spacer()
            Button("Add a score") { adding = true }
        }
        if h.isEmpty {
            Text("No scores yet. The usual target is \(PracticeLog.target) clean switches, and \(PracticeLog.moveOn) is enough to start another chord.").foregroundStyle(.secondary)
        } else {
            let c = ChordColor.of("D").fill
            Chart {
                RuleMark(y: .value("Target", PracticeLog.target)).lineStyle(.init(lineWidth: 1.5, dash: [5, 4])).foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .leading) { Text("Target \(PracticeLog.target)").font(.caption).foregroundStyle(.secondary) }
                ForEach(Array(h.suffix(20).enumerated()), id: \.element.id) { i, s in
                    BarMark(x: .value("Test", "\(i)"), y: .value("Switches", s.count)).foregroundStyle(c).cornerRadius(4)
                        .annotation(position: .top) { if h.count <= 10 { Text("\(s.count)").font(.caption.weight(.bold)) } }
                }
            }
            .chartXAxis(.hidden).chartYScale(domain: 0...max(36, (h.map(\.count).max() ?? 0) + 6)).frame(height: 180)
            ForEach(h.reversed().prefix(10)) { s in
                HStack {
                    Text(s.date.formatted(date: .abbreviated, time: .omitted)); Spacer()
                    Text("\(s.count)").font(.body.weight(.bold)).monospacedDigit()
                    Button { store.log.scores.removeAll { $0.id == s.id } } label: { Image(systemName: "xmark").font(.footnote).frame(width: 44, height: 36) }
                        .foregroundStyle(.secondary).accessibilityLabel("Delete score of \(s.count)")
                }
            }
        }
    }
}

private struct AddScore: View {
    let pair: ChordPair
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var n = 20
    @State private var date = Date()
    var body: some View {
        NavigationStack {
            Form {
                Stepper("\(n) switches", value: $n, in: 0...200)
                DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
            }
            .navigationTitle(pair.label).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { store.log.scores.append(Score(date: date, pair: pair, count: n, heardByMic: false)); dismiss() } }
            }
        }
    }
}
