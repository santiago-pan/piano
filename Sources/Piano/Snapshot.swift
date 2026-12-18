import AppKit
import SwiftUI

/// `Piano --snapshot out.png` renders the UI with a sample chord held, without audio.
enum Snapshot {
    @MainActor
    static func write(to url: URL) -> Int32 {
        if let icon = NSImage(contentsOfFile: "Resources/AppIcon-1024.png") {
            NSApplication.shared.applicationIconImage = icon
        }
        let piano = PianoController()
        let songs = CommandLine.arguments.contains("--songs")
        piano.preview(pressed: [48, 52, 55, 64, 67, 72], ringing: [36, 43], pedal: true, progress: 1,
                      songList: songs, playing: songs ? DemoSongs.furElise() : nil, elapsed: 14)
        let view = ContentView(piano: piano).frame(width: 1340, height: 430)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:])
        else { print("snapshot failed"); return 1 }
        do { try png.write(to: url); print("wrote \(url.path)"); return 0 } catch { print(error); return 1 }
    }
}
