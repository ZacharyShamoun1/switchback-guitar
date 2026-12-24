import SwiftUI
import SwitchbackCore

struct SongsView: View {
    @Environment(Store.self) private var store
    @Environment(Nav.self) private var nav
    @State private var filter: Filter = .ready
    @State private var adding = false

    enum Filter: String, CaseIterable, Identifiable {
        case ready = "Can play", popular = "Popular", folk = "Folk", all = "All"
        var id: String { rawValue }
    }

    private var songs: [Song] {
        let l = store.log
        return l.songs.filter { s in
            switch filter {
            case .ready: l.canPlay(s)
            case .popular: s.kind == .popular || s.kind == .custom
            case .folk: s.kind == .folk
            case .all: true
            }
        }
    }

    var body: some View {
        @Bindable var nav = nav
        NavigationStack(path: $nav.songs) {
            List {
                Picker("Show", selection: $filter) { ForEach(Filter.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).listRowSeparator(.hidden)
                ForEach(songs) { s in
                    NavigationLink(value: s.id) { SongRow(song: s, missing: store.log.missing(s), plays: store.log.plays[s.id] ?? 0) }
                        .swipeActions {
                            if s.kind == .custom { Button("Delete", role: .destructive) { store.log.custom.removeAll { $0.id == s.id } } }
                        }
                }
                Button { adding = true } label: { Label("Add your own song", systemImage: "plus").font(.body.weight(.semibold)).padding(.vertical, 8) }
            }
            .listStyle(.plain)
            .navigationTitle("Songs")
            .navigationDestination(for: String.self) { id in
                if let s = store.song(id) { PlayerView(song: s, store: store).id(s) } else { ContentUnavailableView("That song was deleted", systemImage: "music.note") }
            }
            .sheet(isPresented: $adding) { SongEditor(song: nil) }
        }
    }
}

private struct SongRow: View {
    let song: Song, missing: [String], plays: Int
    var body: some View {
        let t = Timeline(song)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.title3.weight(.heavy))
                    Text([song.artist, song.summary].filter { !$0.isEmpty }.joined(separator: ". ")).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(Int(t.switchesPerMinute(bpm: song.bpm).rounded()))").font(.title3.weight(.heavy)).monospacedDigit()
                    Text("switches\na minute").font(.caption).multilineTextAlignment(.trailing).foregroundStyle(.secondary)
                }.accessibilityElement(children: .ignore).accessibilityLabel("\(Int(t.switchesPerMinute(bpm: song.bpm).rounded())) switches a minute")
            }
            HStack(spacing: 5) {
                ForEach(song.chordNames, id: \.self) { ChordTag(name: $0, dim: missing.contains($0)) }
                Spacer(minLength: 0)
                if !missing.isEmpty { Text("Needs \(missing.formatted())").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                else if plays > 0 { Text("Played \(plays)").font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 6)
    }
}

/// Type in any song as a list of chords and how long each lasts.
struct SongEditor: View {
    private struct Step: Identifiable { let id = UUID(); var chord: String, beats: Int }
    let song: Song?
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var artist = ""
    @State private var capo = 0
    @State private var meter = 4
    @State private var bpm = 80
    @State private var steps: [Step] = []

    init(song: Song?) {
        self.song = song
        guard let s = song else { _steps = State(initialValue: [Step(chord: "A", beats: 4), Step(chord: "D", beats: 4)]); return }
        _title = State(initialValue: s.title); _artist = State(initialValue: s.artist); _capo = State(initialValue: s.capo ?? 0)
        _meter = State(initialValue: s.beatsPerBar); _bpm = State(initialValue: s.bpm)
        _steps = State(initialValue: Timeline(s).segments.map { Step(chord: $0.chord, beats: $0.length) })
    }

    private var total: Int { steps.reduce(0) { $0 + $1.beats } }
    private var problem: String? {
        if title.trimmingCharacters(in: .whitespaces).isEmpty { return "Give the song a name." }
        if Set(steps.map(\.chord)).count < 2 { return "Add at least two different chords." }
        if total % meter != 0 { return "The beats add up to \(total). They need to fill whole bars of \(meter)." }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Song name", text: $title)
                    TextField("Artist, to play along with the recording", text: $artist)
                    Picker("Capo", selection: $capo) { Text("None").tag(0); ForEach(1..<10) { Text("Fret \($0)").tag($0) } }
                    Picker("Beats per bar", selection: $meter) { Text("4").tag(4); Text("3").tag(3) }
                    Stepper("\(bpm) beats a minute", value: $bpm, in: 40...160, step: 5)
                }
                Section {
                    ForEach($steps) { $s in
                        HStack {
                            Picker("Chord", selection: $s.chord) { ForEach(ChordBook.all) { Text($0.name).tag($0.name) } }.labelsHidden().fixedSize()
                            Spacer()
                            Stepper("\(s.beats) \(s.beats == 1 ? "beat" : "beats")", value: $s.beats, in: 1...32).fixedSize()
                        }
                    }
                    .onDelete { steps.remove(atOffsets: $0) }
                    .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add a chord") { steps.append(Step(chord: steps.last?.chord == "A" ? "D" : "A", beats: meter)) }
                } header: { Text("Chords") } footer: { Text(problem ?? "The song repeats from the top when it reaches the end.") }
            }
            .navigationTitle(song == nil ? "New song" : "Edit song").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(problem != nil) }
            }
        }
    }

    private func save() {
        let flat = steps.flatMap { Array(repeating: $0.chord, count: $0.beats) }
        let bars = stride(from: 0, to: flat.count, by: meter).map { i -> Bar in
            let b = Array(flat[i..<min(i + meter, flat.count)])
            return Bar(chords: Set(b).count == 1 ? [b[0]] : b)
        }
        let new = Song(id: song?.id ?? "my-" + UUID().uuidString, title: title.trimmingCharacters(in: .whitespaces), artist: artist.trimmingCharacters(in: .whitespaces),
                       kind: .custom, summary: "Your song", beatsPerBar: meter, bpm: bpm, capo: capo, bars: bars)
        if let i = store.log.custom.firstIndex(where: { $0.id == new.id }) {
            if store.log.custom[i].bars != new.bars { store.log.maps[new.id] = nil }
            store.log.custom[i] = new
            store.log.tempos[new.id] = nil
        } else { store.log.custom.insert(new, at: 0) }
        dismiss()
    }
}
