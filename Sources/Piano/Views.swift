import SwiftUI

enum Palette {
    static let background = Color(red: 0.086, green: 0.075, blue: 0.063)
    static let panel = Color(red: 0.118, green: 0.104, blue: 0.090)
    static let text = Color(red: 0.93, green: 0.90, blue: 0.85)
    static let secondary = Color(red: 0.60, green: 0.56, blue: 0.52)
    static let faint = Color(red: 0.36, green: 0.33, blue: 0.30)
    static let amber = Color(red: 0.91, green: 0.64, blue: 0.24)
    static let teal = Color(red: 0.44, green: 0.70, blue: 0.66)
    static let felt = Color(red: 0.42, green: 0.08, blue: 0.09)

    static func manual(_ m: KeyMap.Manual) -> Color { m == .lower ? teal : amber }
}

struct ContentView: View {
    @ObservedObject var piano: PianoController

    var body: some View {
        VStack(spacing: 0) {
            Header(piano: piano)
                .padding(.horizontal, 28)
                .padding(.top, 20)
                .padding(.bottom, 16)
            RangeStrip(piano: piano)
                .frame(height: 30)
                .padding(.horizontal, 20)
            KeyboardView(piano: piano)
                .padding(.horizontal, 20)
                .overlay {
                    if piano.showingSongs { SongList(piano: piano).transition(.opacity) }
                }
            Footer(piano: piano)
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
        }
        .background(Palette.background)
        .overlay(alignment: .top) {
            if let error = piano.error {
                Text(error)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.text)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Palette.felt, in: RoundedRectangle(cornerRadius: 8))
                    .padding(.top, 70)
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Header

private struct Header: View {
    @ObservedObject var piano: PianoController

    var body: some View {
        HStack(alignment: .center, spacing: 28) {
            HStack(spacing: 12) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 46, height: 46)
                .padding(-4) // the icon art carries its own transparent margin
            VStack(alignment: .leading, spacing: 3) {
                Text("Grand Piano")
                    .font(.system(size: 22, weight: .semibold, design: .serif))
                    .foregroundStyle(Palette.text)
                Text(piano.loadProgress < 1
                     ? "Loading Yamaha C5 · \(Int(piano.loadProgress * 100))%"
                     : "Yamaha C5 · Salamander Grand · 16 layers")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                    .monospacedDigit()
            }
            }
            .frame(minWidth: 200, alignment: .leading)

            Spacer()
            DynamicsStrip(piano: piano)
            Spacer()

            HStack(spacing: 10) {
                Button { piano.showingSongs ? (piano.showingSongs = false) : piano.openSongs() } label: {
                    Pill(label: "Songs", hint: "return", lit: piano.nowPlaying != nil || piano.showingSongs,
                         color: Palette.amber)
                }
                .buttonStyle(.plain)
                Pill(label: "Sustain", hint: "space", lit: piano.pedal, color: Palette.amber)
                Button { piano.setReverb(piano.reverb.next) } label: {
                    Pill(label: piano.reverb.title, hint: "tab", lit: piano.reverb != .off, color: Palette.teal)
                }
                .buttonStyle(.plain)
            }
            .frame(minWidth: 300, alignment: .trailing)
        }
    }
}

private struct DynamicsStrip: View {
    @ObservedObject var piano: PianoController

    var body: some View {
        HStack(spacing: 2) {
            ForEach(PianoController.dynamics.indices, id: \.self) { i in
                let selected = i == piano.dynamic
                Button { piano.setDynamic(i) } label: {
                    Text(PianoController.dynamics[i].name)
                        .font(.system(size: 17, weight: .bold, design: .serif).italic())
                        .foregroundStyle(selected ? Palette.background : Palette.secondary)
                        .frame(width: 42, height: 30)
                        .background(selected ? Palette.amber : .clear, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
            Text(accentText)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(piano.accent == .none ? Palette.faint : Palette.amber)
                .frame(width: 64, alignment: .leading)
                .padding(.leading, 8)
        }
        .padding(4)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 9))
    }

    private var accentText: String {
        switch piano.accent {
        case .none: "↑↓"
        case .loud: "⇧ accent"
        case .soft: "⌥ soft"
        }
    }
}

private struct Pill: View {
    let label: String
    let hint: String
    let lit: Bool
    let color: Color

    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(lit ? color : Palette.faint).frame(width: 7, height: 7)
                .shadow(color: lit ? color.opacity(0.8) : .clear, radius: 4)
            Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(lit ? Palette.text : Palette.secondary)
            Text(hint).font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(Palette.faint)
        }
        .padding(.horizontal, 11).padding(.vertical, 7)
        .background(Palette.panel, in: Capsule())
    }
}

// MARK: - Range strip

/// Shows which stretch of the 88 keys each hand currently reaches.
private struct RangeStrip: View {
    @ObservedObject var piano: PianoController

    var body: some View {
        GeometryReader { geo in
            let layout = KeyLayout(width: geo.size.width, height: 1)
            ZStack(alignment: .topLeading) {
                bar(layout, base: piano.lowerBase, span: 16, manual: .lower, title: "Left hand", hint: "⇧← →", y: 0)
                bar(layout, base: piano.upperBase, span: 19, manual: .upper, title: "Right hand", hint: "⌥← →", y: 15)
            }
        }
    }

    @ViewBuilder
    private func bar(_ layout: KeyLayout, base: Int, span: Int, manual: KeyMap.Manual,
                     title: String, hint: String, y: CGFloat) -> some View {
        let lo = max(Instrument.lowestNote, base), hi = min(Instrument.highestNote, base + span)
        if lo <= hi {
            let x0 = layout.rect(lo).minX, x1 = layout.rect(hi).maxX
            HStack(spacing: 6) {
                Text(title.uppercased()).font(.system(size: 9, weight: .bold)).tracking(0.8)
                Text("\(SelfTest.noteName(lo))–\(SelfTest.noteName(hi))")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                Spacer(minLength: 0)
                Text(hint).font(.system(size: 9, weight: .medium, design: .monospaced)).opacity(0.7)
            }
            .foregroundStyle(Palette.manual(manual))
            .padding(.horizontal, 6)
            .frame(width: x1 - x0, height: 13)
            .background(Palette.manual(manual).opacity(0.14), in: RoundedRectangle(cornerRadius: 3))
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.manual(manual)).frame(height: 1.5) }
            .offset(x: x0, y: y)
            .animation(.easeOut(duration: 0.18), value: base)
        }
    }
}

// MARK: - Keyboard

struct KeyLayout {
    let width: CGFloat
    let height: CGFloat
    var whiteWidth: CGFloat { width / 52 }

    static func isBlack(_ n: Int) -> Bool { [1, 3, 6, 8, 10].contains(n % 12) }

    /// Number of white keys below `n` (from A0).
    static func whiteIndex(_ n: Int) -> Int {
        (Instrument.lowestNote..<n).filter { !isBlack($0) }.count
    }

    func rect(_ n: Int) -> CGRect {
        let w = whiteWidth
        if Self.isBlack(n) {
            let bw = w * 0.58
            return CGRect(x: CGFloat(Self.whiteIndex(n)) * w - bw / 2, y: 0, width: bw, height: height * 0.63)
        }
        return CGRect(x: CGFloat(Self.whiteIndex(n)) * w, y: 0, width: w, height: height)
    }

    func note(at p: CGPoint) -> Int? {
        let notes = Instrument.lowestNote...Instrument.highestNote
        if let black = notes.first(where: { Self.isBlack($0) && rect($0).contains(p) }) { return black }
        return notes.first { !Self.isBlack($0) && rect($0).contains(p) }
    }
}

struct KeyboardView: View {
    @ObservedObject var piano: PianoController

    var body: some View {
        GeometryReader { geo in
            let layout = KeyLayout(width: geo.size.width, height: geo.size.height)
            let labels = piano.labelsByNote()
            Canvas { ctx, size in
                draw(ctx, layout: layout, labels: labels)
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { piano.mouseDown(note: layout.note(at: $0.location)) }
                .onEnded { _ in piano.mouseUp() })
        }
        .frame(minHeight: 150)
    }

    private func draw(_ ctx: GraphicsContext, layout: KeyLayout, labels: [Int: [(String, KeyMap.Manual)]]) {
        let notes = Instrument.lowestNote...Instrument.highestNote
        let w = layout.whiteWidth

        // White keys
        for n in notes where !KeyLayout.isBlack(n) {
            let r = layout.rect(n).insetBy(dx: 0.5, dy: 0)
            let path = Path(roundedRect: r, cornerRadii: .init(bottomLeading: 4, bottomTrailing: 4))
            let down = piano.pressed.contains(n), ring = piano.ringing.contains(n)
            let top = down ? Color(red: 0.96, green: 0.80, blue: 0.55) : ring ? Color(red: 0.97, green: 0.91, blue: 0.80) : Color(red: 0.98, green: 0.97, blue: 0.94)
            let bottom = down ? Color(red: 0.91, green: 0.66, blue: 0.32) : ring ? Color(red: 0.93, green: 0.85, blue: 0.72) : Color(red: 0.90, green: 0.87, blue: 0.81)
            ctx.fill(path, with: .linearGradient(Gradient(colors: [top, bottom]),
                                                 startPoint: CGPoint(x: r.midX, y: r.minY),
                                                 endPoint: CGPoint(x: r.midX, y: r.maxY)))
            ctx.stroke(path, with: .color(Color(red: 0.55, green: 0.51, blue: 0.46)), lineWidth: 0.8)
            if !down {
                // key lip
                ctx.fill(Path(CGRect(x: r.minX, y: r.maxY - 6, width: r.width, height: 6)),
                         with: .color(.black.opacity(0.06)))
            }
            if n % 12 == 0 {
                ctx.draw(Text("C\(n / 12 - 1)").font(.system(size: max(7, w * 0.30), weight: .medium))
                    .foregroundColor(n == 60 ? Palette.felt : Color(red: 0.62, green: 0.58, blue: 0.53)),
                         at: CGPoint(x: r.midX, y: r.maxY - 12))
            }
            drawLabels(ctx, labels[n], center: CGPoint(x: r.midX, y: r.maxY - (n % 12 == 0 ? 30 : 20)),
                       width: w, onBlack: false)
        }

        // Black keys
        for n in notes where KeyLayout.isBlack(n) {
            let r = layout.rect(n)
            let path = Path(roundedRect: r, cornerRadii: .init(bottomLeading: 3, bottomTrailing: 3))
            let down = piano.pressed.contains(n), ring = piano.ringing.contains(n)
            let top = down ? Color(red: 0.78, green: 0.50, blue: 0.18) : ring ? Color(red: 0.36, green: 0.28, blue: 0.20) : Color(red: 0.20, green: 0.18, blue: 0.17)
            let bottom = down ? Color(red: 0.55, green: 0.33, blue: 0.10) : ring ? Color(red: 0.20, green: 0.15, blue: 0.10) : Color(red: 0.05, green: 0.045, blue: 0.04)
            ctx.drawLayer { layer in
                layer.addFilter(.shadow(color: .black.opacity(0.45), radius: 2, x: 1, y: 2))
                layer.fill(path, with: .linearGradient(Gradient(colors: [top, bottom]),
                                                       startPoint: CGPoint(x: r.midX, y: r.minY),
                                                       endPoint: CGPoint(x: r.midX, y: r.maxY)))
            }
            if !down {
                let cap = CGRect(x: r.minX + r.width * 0.16, y: r.maxY - r.height * 0.13,
                                 width: r.width * 0.68, height: r.height * 0.10)
                ctx.fill(Path(roundedRect: cap, cornerRadius: 1.5), with: .color(.white.opacity(0.07)))
            }
            drawLabels(ctx, labels[n], center: CGPoint(x: r.midX, y: r.maxY - r.height * 0.28),
                       width: r.width, onBlack: true)
        }

        // Felt strip along the back of the keys
        ctx.fill(Path(CGRect(x: 0, y: 0, width: layout.width, height: 3)), with: .color(Palette.felt))
        ctx.fill(Path(CGRect(x: 0, y: 3, width: layout.width, height: 4)),
                 with: .linearGradient(Gradient(colors: [.black.opacity(0.35), .clear]),
                                       startPoint: CGPoint(x: 0, y: 3), endPoint: CGPoint(x: 0, y: 7)))
    }

    private func drawLabels(_ ctx: GraphicsContext, _ labels: [(String, KeyMap.Manual)]?, center: CGPoint,
                            width: CGFloat, onBlack: Bool) {
        guard let labels, !labels.isEmpty else { return }
        let size = max(7, min(12, width * 0.42))
        let spacing = size + 3
        for (i, (label, manual)) in labels.enumerated() {
            let y = center.y - CGFloat(labels.count - 1 - i) * spacing
            let color: Color = onBlack ? Palette.manual(manual)
                : (manual == .lower ? Color(red: 0.16, green: 0.45, blue: 0.41) : Color(red: 0.62, green: 0.38, blue: 0.06))
            ctx.draw(Text(label).font(.system(size: size, weight: .bold, design: .rounded)).foregroundColor(color),
                     at: CGPoint(x: center.x, y: y))
        }
    }
}

// MARK: - Footer

private struct Footer: View {
    @ObservedObject var piano: PianoController
    private let items: [(String, String)] = [
        ("← →", "octave"), ("⇧← →", "left hand"), ("⌥← →", "right hand"), ("↑ ↓", "dynamics"),
        ("⇧", "accent"), ("⌥", "soft"), ("space", "sustain"), ("tab", "reverb"), ("esc", "silence"),
    ]

    var body: some View {
        HStack(spacing: 18) {
            ForEach(items, id: \.1) { key, label in
                HStack(spacing: 6) {
                    Text(key)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Palette.text)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.faint.opacity(0.6), lineWidth: 0.5))
                    Text(label).font(.system(size: 11)).foregroundStyle(Palette.secondary)
                }
            }
            Spacer(minLength: 0)
            if let song = piano.nowPlaying {
                NowPlaying(song: song, elapsed: piano.songElapsed) { piano.stopSong() }
            }
        }
    }
}

private func clock(_ seconds: Double) -> String {
    let s = Int(seconds.rounded(.down))
    return String(format: "%d:%02d", s / 60, s % 60)
}

private struct NowPlaying: View {
    let song: Song
    let elapsed: Double
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "music.note")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.amber)
            Text(song.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text).lineLimit(1)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.faint.opacity(0.5))
                    Capsule().fill(Palette.amber)
                        .frame(width: geo.size.width * min(1, max(0, elapsed / song.duration)))
                }
            }
            .frame(width: 110, height: 4)
            Text("\(clock(elapsed)) / \(clock(song.duration))")
                .font(.system(size: 11, weight: .medium)).monospacedDigit()
                .foregroundStyle(Palette.secondary)
            Button(action: stop) {
                Text("esc").font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Palette.text)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Palette.panel, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.faint.opacity(0.6), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .help("Stop")
        }
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 5)
        .background(Palette.panel, in: Capsule())
    }
}

// MARK: - Song list

private struct SongList: View {
    @ObservedObject var piano: PianoController
    /// Rows shown at once; the arrow keys move this window through the list.
    private let visible = 7
    @State private var top = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Songs").font(.system(size: 15, weight: .semibold, design: .serif)).foregroundStyle(Palette.text)
                Spacer()
                Text("↑↓ choose   return play   esc close")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.faint)
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 6)

            rows
            if piano.songs.count > visible {
                Text("\(top + 1)–\(min(piano.songs.count, top + visible)) of \(piano.songs.count)   ↑↓ for more")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.faint)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }

            HStack(spacing: 6) {
                Text("Add your own .mid files to the Songs folder")
                    .font(.system(size: 10)).foregroundStyle(Palette.faint)
                Button("Open folder") {
                    if let folder = MIDISongs.folder {
                        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(folder)
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.teal)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .frame(width: 520)
        .onAppear { scroll(to: piano.selectedSong) }
        .onChange(of: piano.selectedSong) { _, i in scroll(to: i) }
        .background(Palette.background.opacity(0.97), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.faint.opacity(0.5), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.5), radius: 24, y: 10)
    }

    private var rows: some View {
        let shown = Array(piano.songs.enumerated()).dropFirst(top).prefix(visible)
        return VStack(spacing: 2) {
            ForEach(Array(shown), id: \.element.id) { i, song in
                if i > 0, i > top, song.source == .file, piano.songs[i - 1].source == .builtIn {
                    Text("YOUR MIDI FILES").font(.system(size: 9, weight: .bold)).tracking(0.8)
                        .foregroundStyle(Palette.faint)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 2)
                }
                row(song, index: i).id(i)
            }
        }
        .padding(.horizontal, 8)
    }

    private func scroll(to i: Int) {
        if i < top { top = i } else if i >= top + visible { top = i - visible + 1 }
        top = max(0, min(top, piano.songs.count - visible))
    }

    private func row(_ song: Song, index: Int) -> some View {
        let selected = index == piano.selectedSong
        let playing = piano.nowPlaying?.id == song.id
        return Button { piano.play(song) } label: {
            HStack(spacing: 12) {
                Image(systemName: playing ? "speaker.wave.2.fill" : "play.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(selected ? Palette.background : Palette.amber)
                    .frame(width: 14)
                Text(song.title).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selected ? Palette.background : Palette.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(song.composer).font(.system(size: 11))
                    .foregroundStyle(selected ? Palette.background.opacity(0.75) : Palette.secondary)
                    .lineLimit(1)
                Text(clock(song.duration)).font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .foregroundStyle(selected ? Palette.background.opacity(0.75) : Palette.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(selected ? Palette.amber : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { piano.selectedSong = index } }
    }
}
