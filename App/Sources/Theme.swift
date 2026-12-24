import SwiftUI
import SwitchbackCore

extension Color {
    init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

struct ChordColor {
    let fill: Color, ink: Color
    static let dark = Color(hex: 0x14151A)
    /// Each chord keeps one color everywhere in the app.
    static func of(_ name: String) -> ChordColor {
        switch name {
        case "A", "A7": .init(fill: Color(hex: 0xFFD02E), ink: dark)
        case "D", "D7": .init(fill: Color(hex: 0x1D3FC4), ink: .white)
        case "E", "E7": .init(fill: Color(hex: 0xCF3420), ink: .white)
        case "Am": .init(fill: Color(hex: 0xF7941D), ink: dark)
        case "Em": .init(fill: Color(hex: 0x0B7285), ink: .white)
        case "Dm": .init(fill: Color(hex: 0xB82B6E), ink: .white)
        case "C", "Cadd9": .init(fill: Color(hex: 0x1B7F46), ink: .white)
        case "G", "G7": .init(fill: Color(hex: 0x6A3EC2), ink: .white)
        case "Fmaj7": .init(fill: Color(hex: 0x9AD6F0), ink: dark)
        default: .init(fill: Color(hex: 0x5B4636), ink: .white)
        }
    }
}

extension Font {
    static func display(_ size: CGFloat, relativeTo s: TextStyle = .title) -> Font { .system(size: size, weight: .black).width(.expanded) }
}

struct BigButton: ButtonStyle {
    var fill: Color = .primary, ink: Color = Color(uiColor: .systemBackground)
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.title3.weight(.heavy)).multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(fill, in: .capsule).foregroundStyle(ink)
            .opacity(enabled ? (c.isPressed ? 0.75 : 1) : 0.35)
    }
}
struct SmallButton: ButtonStyle {
    var on = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 48)
            .background(on ? Color.primary : .clear, in: .rect(cornerRadius: 12))
            .foregroundStyle(on ? Color(uiColor: .systemBackground) : .primary)
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(on ? .clear : Color.primary.opacity(0.22), lineWidth: 1.5) }
            .contentShape(.rect(cornerRadius: 12))
            .opacity(enabled ? (c.isPressed ? 0.6 : 1) : 0.35)
    }
}

/// Small colored tag with a chord name.
struct ChordTag: View {
    let name: String
    var dim = false
    var body: some View {
        let c = ChordColor.of(name)
        Text(name).font(.caption.weight(.heavy)).padding(.horizontal, 8).padding(.vertical, 3)
            .background(c.fill, in: .rect(cornerRadius: 6)).foregroundStyle(c.ink).opacity(dim ? 0.45 : 1)
            .accessibilityLabel(ChordBook.chord(name)?.say ?? name)
    }
}

/// Chord box. Finger dots glide from one shape to the next.
struct ChordDiagram: View {
    let chord: Chord
    var ink: Color = .primary, paper: Color = Color(uiColor: .systemBackground)
    /// Strings that have rung clearly, during a string check.
    var ringing: Set<Int> = []
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, u = w / 142
            let x = { (s: Int) in (16 + Double(s) * 22) * u }
            let y = { (f: Double) in (34 + (f - 0.5) * 42) * u }
            ZStack(alignment: .topLeading) {
                Path { p in
                    for s in 0..<6 { p.move(to: .init(x: x(s), y: 34 * u)); p.addLine(to: .init(x: x(s), y: 160 * u)) }
                    for f in 1...3 { p.move(to: .init(x: x(0), y: (34 + Double(f) * 42) * u)); p.addLine(to: .init(x: x(5), y: (34 + Double(f) * 42) * u)) }
                }.stroke(ink, lineWidth: 1.6 * u)
                Rectangle().fill(ink).frame(width: x(5) - x(0) + 2 * u, height: 6 * u).position(x: (x(0) + x(5)) / 2, y: 33 * u)
                ForEach(0..<6, id: \.self) { s in
                    let mark = chord.frets[s] == nil ? "X" : chord.frets[s] == 0 ? "O" : ""
                    Text(ringing.contains(s) ? "✓" : mark).font(.system(size: 17 * u, weight: .bold)).foregroundStyle(ink).position(x: x(s), y: 14 * u)
                }
                ForEach(1..<5, id: \.self) { f in
                    let p = chord.position(of: f)
                    ZStack {
                        Circle().fill(ink)
                        Text("\(f)").font(.system(size: 16 * u, weight: .black)).foregroundStyle(paper)
                    }
                    .frame(width: 24 * u, height: 24 * u)
                    .position(x: x(p?.string ?? 2), y: y(Double(p?.fret ?? 2)))
                    .opacity(p == nil ? 0 : 1)
                }
            }
            .animation(calm ? nil : .easeOut(duration: 0.28), value: chord.name)
        }
        .aspectRatio(142.0 / 166, contentMode: .fit)
        .accessibilityElement().accessibilityLabel(spoken)
    }
    private var spoken: String {
        let fingers = (1...4).compactMap { f in chord.position(of: f).map { "finger \(f) on the \(Chord.stringLabels[$0.string]), fret \($0.fret)" } }
        return "\(chord.say) diagram. " + fingers.joined(separator: ", ")
    }
}

/// Message with one clear way forward, for anything that went wrong.
struct ProblemNote: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
            if text.contains("Settings") {
                Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.font(.body.weight(.semibold))
            }
        }
        .font(.subheadline).padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0xCF3420).opacity(0.14), in: .rect(cornerRadius: 12))
    }
}

extension View {
    /// Keeps the screen on while something is running.
    func keepAwake(_ on: Bool) -> some View {
        onChange(of: on, initial: true) { _, v in UIApplication.shared.isIdleTimerDisabled = v }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
