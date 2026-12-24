import SwiftUI
import SwitchbackCore

struct TodayView: View {
    @Environment(Store.self) private var store
    @Environment(Nav.self) private var nav

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    VStack(spacing: 0) {
                        tuneStep
                        if let p = pair { Divider(); testStep(p) }
                        if let s = song { Divider(); songStep(s) }
                    }
                    if let c = store.log.nextChord { nextChord(c) }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .navigationTitle("Today")
        }
    }

    /// Stays on the pair and song already done today, so finishing one doesn't swap it out.
    private var pair: ChordPair? {
        store.log.scores.last { PracticeLog.day($0.date) == store.today }?.pair ?? store.log.weakestPair
    }
    private var song: Song? {
        store.log.playedOn.filter { $0.value == store.today }.keys.sorted().first.flatMap(store.song) ?? store.log.suggestedSong
    }

    private var header: some View {
        let mins = Int((store.log.seconds[store.today] ?? 0) / 60), streak = store.log.streak()
        return HStack(alignment: .firstTextBaseline, spacing: 28) {
            stat("\(mins)", mins == 1 ? "minute today" : "minutes today")
            stat("\(streak)", streak == 1 ? "day in a row" : "days in a row")
        }
    }
    private func stat(_ n: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 0) { Text(n).font(.display(46)); Text(l).font(.subheadline).foregroundStyle(.secondary) }
            .accessibilityElement(children: .combine)
    }

    private var tuneStep: some View {
        step(done: store.log.tunedOn == store.today, "Tune up", "An out-of-tune guitar sounds wrong even when you play it right.") { nav.open(tool: .tuner) }
    }
    private func testStep(_ p: ChordPair) -> some View {
        let done = store.log.scores.contains { PracticeLog.day($0.date) == store.today }
        let best = store.log.best(p)
        return step(done: done, "Switch \(p.first) and \(p.second) for a minute", best.map { "Your best is \($0)." } ?? "You haven't tested these two yet.", tags: [p.first, p.second]) { nav.test(p) }
    }
    private func songStep(_ s: Song) -> some View {
        step(done: store.log.playedOn.values.contains(store.today), "Play \(s.title)", s.summary + ".", tags: s.chordNames) { nav.open(song: s.id) }
    }

    private func step(done: Bool, _ title: String, _ detail: String, tags: [String] = [], _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(done ? Color(hex: 0x1B7F46) : .secondary)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.title3.weight(.heavy)).multilineTextAlignment(.leading)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    if !tags.isEmpty { HStack(spacing: 5) { ForEach(tags, id: \.self) { ChordTag(name: $0) } } }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary).padding(.top, 4)
            }
            .padding(.vertical, 16).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityValue(done ? "Done" : "Not done")
    }

    private func nextChord(_ c: Chord) -> some View {
        let k = ChordColor.of(c.name), n = store.log.unlocks(c.name).count
        return Button { nav.open(tool: .chord(c.name)) } label: {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ready for \(c.name)").font(.title2.weight(.black))
                    Text(n > 0 ? "Your switches are quick enough to add a chord. This one opens up \(n) more \(n == 1 ? "song" : "songs")." : "Your switches are quick enough to add a chord.")
                        .font(.subheadline).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                ChordDiagram(chord: c, ink: k.ink, paper: k.fill).frame(width: 92)
            }
            .padding(16).background(k.fill, in: .rect(cornerRadius: 18)).foregroundStyle(k.ink)
        }.buttonStyle(.plain)
    }
}
