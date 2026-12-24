import SwiftUI
import SwitchbackCore

/// What to show at one moment of a song.
struct Moment {
    var now: Chord, next: Chord, moving = false
    var headline: String, tip: String

    @MainActor init(_ m: PlayerModel) {
        let t = m.timeline, p = m.position
        let book = { (n: String) in ChordBook.chord(n) ?? ChordBook.all[0] }
        let first = t.beat(0)
        if m.mode == .wait, m.playing {
            let c = book(m.wait.chord)
            now = c; next = book(m.wait.next)
            headline = "Play \(c.name)"
            if let h = m.hearing, h != c.name { tip = "Hearing \(h)" } else { tip = c.strumTip }
            return
        }
        guard let p, p >= 0 else {
            now = book(first.chord); next = book(first.next)
            tip = m.song.hint.isEmpty ? now.strumTip : m.song.hint
            if m.mode == .recording, m.playing {
                headline = m.taps.isEmpty ? "Tap the beat" : "\(m.taps.count) of 8"
            } else if let p { headline = "Get ready on \(now.name): \(Int((-p).rounded(.up)))" }
            else { headline = m.phase == .loading ? "Getting ready" : "Start on \(now.name)" }
            return
        }
        let lead = m.store.log.band.lead, b = t.beat(Int(p))
        now = book(b.chord); next = book(b.next)
        moving = t.isMoving(b, lead: lead)
        if moving {
            headline = "Move to \(next.name): \(b.toNext)"
            tip = SwitchGuide.steps(from: now, to: next).joined(separator: " ")
        } else {
            headline = b.toNext <= t.beatsPerBar + lead ? "\(next.name) in \(b.toNext)" : "Stay on \(now.name)"
            tip = now.strumTip
        }
    }
}

/// The colored top half of the player: current chord, next chord, message and scrolling lane.
struct Stage: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        TimelineView(.animation(paused: !model.playing)) { _ in
            let m = Moment(model), p = model.position
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    card(m.now, shape: m.moving ? m.next : m.now, label: "Now", big: true)
                    card(m.next, shape: m.next, label: "Next", big: false).containerRelativeFrame(.horizontal) { w, _ in w * 0.38 }
                }
                .frame(height: 188)
                Text(m.headline).font(.title2.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, 16)
                    .background(m.moving ? Color.primary : .clear)
                    .foregroundStyle(m.moving ? Color(uiColor: .systemBackground) : .primary)
                Lane(timeline: model.timeline, song: model.song, options: model.store.log.band,
                     position: calm ? p?.rounded(.down) : p, bounce: model.playing && !calm && model.mode != .wait)
                    .frame(height: 112).accessibilityHidden(true)
                Text(m.tip).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                    .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading).padding(.horizontal, 16).padding(.top, 8)
            }
        }
    }

    private func card(_ c: Chord, shape: Chord, label: String, big: Bool) -> some View {
        let k = ChordColor.of(c.name)
        return VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                Text(c.name).font(.display(big ? 84 : 34)).lineLimit(1).minimumScaleFactor(0.3).frame(maxWidth: .infinity)
                if big { ChordDiagram(chord: shape, ink: k.ink, paper: k.fill).frame(width: 118) }
            }
            .frame(maxHeight: big ? .infinity : nil)
            if !big { ChordDiagram(chord: shape, ink: k.ink, paper: k.fill).frame(maxWidth: .infinity) }
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(k.fill, ignoresSafeAreaEdges: []).foregroundStyle(k.ink)
        .accessibilityElement(children: .combine)
    }
}

/// Chord blocks scrolling toward a line, with a ball that bounces on every beat.
struct Lane: View {
    let timeline: Timeline, song: Song, options: BandOptions
    let position: Double?, bounce: Bool
    private let beatWidth = 46.0

    var body: some View {
        Canvas { g, size in
            let p = position ?? 0, hit = size.width * 0.24, top = 32.0, h = size.height - top - 6
            g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.primary.opacity(0.07)))
            let m = timeline.beatsPerBar
            var i = Int((p - hit / beatWidth).rounded(.down)) - m
            i -= ((i % m) + m) % m
            let end = p + (size.width - hit) / beatWidth + 1
            while Double(i) < end {
                let b = timeline.beat(i)
                // One block per bar, or per chord when a bar has several.
                var n = 1
                while (i + n) % m != 0, timeline.beat(i + n).chord == b.chord { n += 1 }
                defer { i += n }
                // Nothing comes before the first beat of the song.
                if i < 0, p < Double(timeline.length) { continue }
                let x = hit + (Double(i) - p) * beatWidth, c = ChordColor.of(b.chord), starts = b.sinceSwitch == 0 || i == 0
                let r = CGRect(x: x + (starts ? 2 : 0), y: top, width: Double(n) * beatWidth - (starts ? 2 : 0), height: h)
                let radii = starts ? RectangleCornerRadii(topLeading: 10, bottomLeading: 10) : RectangleCornerRadii()
                g.fill(Path(roundedRect: r, cornerRadii: radii), with: .color(c.fill))
                g.draw(Text(b.chord).font(.system(size: 21, weight: .black)).foregroundStyle(c.ink), at: .init(x: r.minX + 8, y: top + 5), anchor: .topLeading)
                let bar = song.bars[b.bar]
                if !bar.words.isEmpty {
                    let w = bar.words[min(bar.words.count - 1, b.beatInBar * bar.words.count / m)]
                    var clip = g
                    clip.clip(to: Path(r))
                    clip.draw(Text(w).font(.system(size: 13, weight: .medium)).foregroundStyle(c.ink), at: .init(x: r.minX + 8, y: top + 31), anchor: .topLeading)
                }
                for j in 0..<n {
                    let s = timeline.strums(i + j, style: options.strum, lead: options.lead), tall = s ? 18.0 : 7.0
                    let mark = CGRect(x: x + Double(j) * beatWidth + 10, y: top + h - 7 - tall, width: s ? 6 : 4, height: tall)
                    g.fill(Path(roundedRect: mark, cornerRadius: 2), with: .color(c.ink.opacity(s ? 1 : 0.45)))
                }
            }
            g.fill(Path(roundedRect: CGRect(x: hit - 2, y: 24, width: 4, height: size.height - 26), cornerRadius: 2), with: .color(.primary))
            let f = p - p.rounded(.down), lift = bounce ? 4 * f * (1 - f) * 10 : 0
            g.fill(Path(ellipseIn: CGRect(x: hit - 8, y: 12 - lift, width: 16, height: 16)), with: .color(.primary))
        }
    }
}
