import Foundation

public enum SongLibrary {
    private static func rep(_ c: String, _ n: Int, _ label: String = "") -> [Bar] {
        (0..<n).map { Bar("\(c)|\($0 == 0 ? label : "")|") }
    }
    private static func bars(_ s: [String]) -> [Bar] { s.map { Bar($0) } }

    /// Chord patterns come from published lessons and chord charts. No lyrics are included for songs still in copyright.
    public static let all: [Song] = popular + folk + drills

    public static let popular: [Song] = [
        Song(id: "peace", title: "Give Peace a Chance", artist: "John Lennon", kind: .popular, summary: "Long holds, the easiest popular song", bpm: 75, groove: .stomp,
             recordingNote: "The recording is tuned a half step low, so your guitar will clash with it. Play this one with the backing band.",
             bars: rep("D", 8, "Verse") + rep("A", 4, "Chorus") + rep("D", 4) + rep("A", 4) + rep("D", 4)),
        Song(id: "usa", title: "Born in the U.S.A.", artist: "Bruce Springsteen", kind: .popular, summary: "Four bars each", bpm: 90, groove: .rock, capo: 2,
             listenFor: "A starts on the first beat of the song, and again on the first title line of every chorus. D starts four bars later.",
             bars: rep("A", 4) + rep("D", 4)),
        Song(id: "jamb", title: "Jambalaya", artist: "Hank Williams", kind: .popular, summary: "Two bars of D, four of A, two of D", bpm: 75, groove: .country,
             recordingNote: "The recording is in a different key. Play this one with the backing band.",
             bars: rep("D", 2) + rep("A", 4) + rep("D", 2)),
        Song(id: "lucy", title: "You Sound Good to Me", artist: "Lucy Hale", kind: .popular, summary: "Two bars each", bpm: 75, groove: .pop, capo: 4,
             listenFor: "A starts as each chorus begins. D starts two bars later.",
             bars: rep("A", 2) + rep("D", 2)),
        Song(id: "dance", title: "Dance the Night Away", artist: "The Mavericks", kind: .popular, summary: "One bar each, all the way through", bpm: 60, groove: .latin, capo: 2,
             listenFor: "In the chorus, A lands about on the first word of the title. D comes one bar before and one bar after.",
             bars: bars(["D", "A"])),
        Song(id: "alright", title: "Feelin' Alright", artist: "Joe Cocker", kind: .popular, summary: "One bar each, all the way through", bpm: 60, groove: .funk, capo: 3,
             listenFor: "Strum A and hold it. If it clashes, you're on the D bar.",
             bars: bars(["A", "D"])),
        Song(id: "birds", title: "Three Little Birds", artist: "Bob Marley", kind: .popular, summary: "Slow and relaxed, with plenty of time on each chord", bpm: 74, groove: .reggae, capo: 0,
             listenFor: "The chorus starts on A. D arrives four bars later, for two bars.",
             bars: rep("A", 4, "Chorus") + rep("D", 2) + rep("A", 2) + rep("A", 4, "Chorus") + rep("D", 2) + rep("A", 2)
                 + rep("A", 2, "Verse") + rep("E", 2) + rep("A", 2) + rep("D", 2) + rep("A", 2) + rep("E", 2) + rep("D", 2) + rep("A", 2)),
        Song(id: "cars", title: "Chasing Cars", artist: "Snow Patrol", kind: .popular, summary: "The same eight bars all the way through", bpm: 80, groove: .pop, capo: 0,
             listenFor: "A starts with the first guitar notes of the song. Each chord lasts two bars.",
             bars: rep("A", 2) + rep("E", 2) + rep("D", 2) + rep("A", 2)),
        Song(id: "wild", title: "Wild Thing", artist: "The Troggs", kind: .popular, summary: "Quick changes, two beats each", bpm: 60, groove: .rock,
             recordingNote: "I haven't confirmed that the recording lines up with standard tuning. Play this one with the backing band.",
             bars: bars(["A/D", "E/D"])),
        Song(id: "stand", title: "Stand By Me", artist: "Ben E. King", kind: .popular, summary: "Eight bars that repeat all the way through", bpm: 75, groove: .pop, capo: 2,
             listenFor: "G starts when the bass line begins its pattern again. Em starts two bars later.",
             bars: rep("G", 2) + rep("Em", 2) + rep("C", 1) + rep("D", 1) + rep("G", 2)),
        Song(id: "heaven", title: "Knockin' on Heaven's Door", artist: "Bob Dylan", kind: .popular, summary: "Two quick chords, then a long one", bpm: 60, groove: .soft, capo: 0,
             listenFor: "G starts each line. The long chord goes Am the first time and C the second.",
             bars: bars(["G/D", "Am", "G/D", "C"])),
        Song(id: "dusty", title: "Dusty Bibles", artist: "Josiah Queen", kind: .popular, summary: "The chorus chords as a slow loop", bpm: 60, groove: .soft, capo: 2,
             recordingNote: "This loop is the chorus pattern. The verses change chords in a different rhythm, so expect to match the chorus only.",
             listenFor: "Am starts as the chorus comes in. If the chords go by at the wrong speed, use Chords twice as fast.",
             hint: "Fmaj7 is the easy version of F. It fits this song.",
             bars: bars(["Am", "Fmaj7", "C", "G"])),
    ]

    public static let folk: [Song] = [
        Song(id: "valley", title: "Down in the Valley", kind: .folk, summary: "Long holds, 3 beats per bar", beatsPerBar: 3, bpm: 90,
             bars: bars(["D|Down in the|A3:1 D4:1 E4:1", "D|val-|F#4:3", "D|ley,|D4:3", "D|valley so|F#4:1 E4:1 D4:1", "A|low,|E4:3", "A||R:3", "A|hang your head|A3:1 C#4:1 E4:1", "A|o-|G4:3", "A|ver,|E4:3", "A|hear the wind|G4:1 F#4:1 E4:1", "D|blow.|D4:3", "D||R:3"])),
        Song(id: "whole", title: "He's Got the Whole World", kind: .folk, summary: "No tune here, so sing it over the strums", bpm: 76,
             hint: "Sing \"He's got the\" at the end of the count-in, so \"whole\" lands on the first strum.",
             bars: bars(["D|whole world|", "D|in His hands|", "A|whole wide world|", "A|in His hands|", "D|whole world|", "D|in His hands|", "A|whole world in His|", "D|hands|"])),
        Song(id: "skip", title: "Skip to My Lou", kind: .folk, summary: "Two bars, then switch", bpm: 88,
             bars: bars(["D|Skip, skip,|F#4:2 D4:2", "D|skip to my Lou,|F#4:1 F#4:.5 F#4:.5 A4:2", "A|skip, skip,|E4:2 C#4:2", "A|skip to my Lou,|E4:1 E4:.5 E4:.5 G4:2", "D|skip, skip,|F#4:2 D4:2", "D|skip to my Lou,|F#4:1 F#4:.5 F#4:.5 A4:2", "A|skip to my Lou, my|E4:1 F#4:.5 G4:.5 F#4:1 E4:1", "D|darling.|D4:2 D4:2"])),
        Song(id: "mary", title: "Mary Had a Little Lamb", kind: .folk, summary: "One bar of A, then straight back", bpm: 72,
             bars: bars(["D|Mary had a|F#4:1 E4:1 D4:1 E4:1", "D|little lamb,|F#4:1 F#4:1 F#4:2", "A|little lamb,|E4:1 E4:1 E4:2", "D|little lamb,|F#4:1 A4:1 A4:2", "D|Mary had a|F#4:1 E4:1 D4:1 E4:1", "D|little lamb, its|F#4:1 F#4:1 F#4:1 F#4:1", "A|fleece was white as|E4:1 E4:1 F#4:1 E4:1", "D|snow.|D4:4"])),
        Song(id: "rhody", title: "Go Tell Aunt Rhody", kind: .folk, summary: "One bar of A, then straight back", bpm: 76,
             bars: bars(["D|Go tell Aunt|F#4:2 F#4:1 E4:1", "D|Rhody,|D4:2 D4:2", "A|go tell|E4:2 E4:2", "D|Aunt Rhody,|G4:1 F#4:1 E4:1 D4:1", "D|go tell Aunt|A4:2 A4:1 G4:1", "D|Rhody|F#4:2 F#4:2", "A|old grey goose is|E4:1 D4:1 E4:1 F#4:1", "D|dead.|D4:4"])),
        Song(id: "london", title: "London Bridge", kind: .folk, summary: "One bar of A, then straight back", bpm: 80,
             bars: bars(["D|London Bridge is|A4:1.5 B4:.5 A4:1 G4:1", "D|falling down,|F#4:1 G4:1 A4:2", "A|falling down,|E4:1 F#4:1 G4:2", "D|falling down,|F#4:1 G4:1 A4:2", "D|London Bridge is|A4:1.5 B4:.5 A4:1 G4:1", "D|falling down,|F#4:1 G4:1 A4:2", "A|my fair|E4:2 A4:2", "D|lady.|F#4:1 D4:3"])),
        Song(id: "clem", title: "Clementine", kind: .folk, summary: "Quicker changes, 3 beats per bar", beatsPerBar: 3, bpm: 84,
             hint: "The words \"In a\" come at the end of the count-in.", pickup: "D4:.75 D4:.25",
             bars: bars(["D|cavern, in a|D4:1 A3:1 F#4:.75 F#4:.25", "D|canyon, exca-|F#4:1 D4:1 D4:.5 F#4:.5", "D|vating for a|A4:1 A4:1 G4:.5 F#4:.5", "A|mine, dwelt a|E4:2 E4:.5 F#4:.5", "A|miner, forty-|G4:1 G4:1 F#4:.5 E4:.5", "D|niner, and his|F#4:1 D4:1 D4:.5 F#4:.5", "A|daughter Clemen-|E4:1 A3:1 C#4:.5 E4:.5", "D|tine. (In a)|D4:2 D4:.75 D4:.25"])),
        Song(id: "joy", title: "Ode to Joy", kind: .folk, summary: "Challenge: a switch every bar", bpm: 60,
             bars: bars(["D|Joyful, joyful,|F#4:1 F#4:1 G4:1 A4:1", "A|we adore Thee,|A4:1 G4:1 F#4:1 E4:1", "D|God of glory,|D4:1 D4:1 E4:1 F#4:1", "A|Lord of love;|F#4:1.5 E4:.5 E4:2", "D|hearts unfold like|F#4:1 F#4:1 G4:1 A4:1", "A|flowers before Thee,|A4:1 G4:1 F#4:1 E4:1", "D|opening to the|D4:1 D4:1 E4:1 F#4:1", "A/D|sun a-/bove|E4:1.5 D4:.5 D4:2"])),
        Song(id: "grace", title: "Amazing Grace", kind: .folk, summary: "Slow, 3 beats per bar", beatsPerBar: 3, bpm: 76,
             hint: "The first syllable comes at the end of the count-in.", pickup: "E4:1",
             bars: bars(["A|mazing|A4:2 C#5:.5 A4:.5", "A|grace, how|C#5:2 B4:1", "D|sweet the|A4:2 F#4:1", "A|sound, that|E4:2 E4:1", "A|saved a|A4:2 C#5:.5 A4:.5", "A|wretch like|C#5:2 B4:1", "E|me.|E5:3", "E|I|R:2 C#5:1", "A|once was|E5:2 C#5:.5 A4:.5", "A|lost, but|C#5:2 B4:1", "D|now am|A4:2 F#4:1", "A|found, was|E4:2 E4:1", "A|blind, but|A4:2 C#5:.5 A4:.5", "E|now I|C#5:2 B4:1", "A|see.|A4:3", "A|(A-)|R:2 E4:1"])),
        Song(id: "saints", title: "When the Saints Go Marching In", kind: .folk, summary: "Mostly A, with quick trips to E and D", bpm: 90, groove: .country,
             hint: "The words \"Oh, when the\" come at the end of the count-in.", pickup: "A4:1 C#5:1 D5:1",
             bars: bars(["A|saints|E5:4", "A|go marching|R:1 A4:1 C#5:1 D5:1", "A|in,|E5:4", "A|oh, when the|R:1 A4:1 C#5:1 D5:1", "A|saints go|E5:2 C#5:2", "A|marching|A4:2 C#5:2", "E|in,|B4:4", "E|oh Lord, I|R:1 C#5:1 C#5:1 B4:1", "A|want to|A4:3 A4:1", "A|be in that|C#5:2 E5:1 E5:1", "D|number,|E5:1 D5:3", "D|when the|R:2 C#5:1 D5:1", "A|saints go|E5:2 C#5:2", "E|marching|A4:2 B4:2", "A|in.|A4:4", "A|(Oh, when the)|R:1 A4:1 C#5:1 D5:1"])),
        Song(id: "birthday", title: "Happy Birthday", kind: .folk, summary: "Worth knowing, 3 beats per bar", beatsPerBar: 3, bpm: 84,
             hint: "The first word comes at the end of the count-in.", pickup: "E4:.75 E4:.25",
             bars: bars(["A|birthday to|F#4:1 E4:1 A4:1", "E|you, happy|G#4:2 E4:.75 E4:.25", "E|birthday to|F#4:1 E4:1 B4:1", "A|you, happy|A4:2 E4:.75 E4:.25", "A|birthday, dear|E5:1 C#5:1 A4:1", "D|(name), happy|G#4:1 F#4:1 D5:.75 D5:.25", "A/E|birthday/to|C#5:1 A4:1 B4:1", "A|you. (Happy)|A4:2 E4:.75 E4:.25"])),
        Song(id: "sailor", title: "Drunken Sailor", kind: .folk, summary: "Two bars each, Em and D", bpm: 80, groove: .stomp,
             bars: bars(["Em|What shall we do with the|B4:1 B4:.5 B4:.5 B4:1 B4:.5 B4:.5", "Em|drunken sailor,|B4:1 E4:1 G4:1 B4:1", "D|what shall we do with the|A4:1 A4:.5 A4:.5 A4:1 A4:.5 A4:.5", "D|drunken sailor,|A4:1 D4:1 F#4:1 A4:1", "Em|what shall we do with the|B4:1 B4:.5 B4:.5 B4:1 B4:.5 B4:.5", "Em|drunken sailor,|B4:1 C#5:1 D5:1 E5:1", "D|early in the|D5:1 B4:1 A4:1 F#4:1", "Em|morning?|E4:2 E4:2"])),
    ]

    public static let drills: [Song] = [drill(["A", "D"])]

    /// A plain loop through any chords, one bar each.
    public static func drill(_ chords: [String]) -> Song {
        Song(id: "drill-" + chords.joined(separator: "-"), title: chords.joined(separator: " to ") + " drill", kind: .drill,
             summary: "No song, just a switch every 4 beats", bpm: 60, bars: chords.map { Bar(chords: [$0]) })
    }

    public static func song(_ id: String) -> Song? {
        if let s = all.first(where: { $0.id == id }) { return s }
        guard id.hasPrefix("drill-") else { return nil }
        let c = id.dropFirst(6).split(separator: "-").map(String.init)
        return c.count > 1 && c.allSatisfy { ChordBook.chord($0) != nil } ? drill(c) : nil
    }
}
