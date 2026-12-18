import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let piano = PianoController()
    var window: NSWindow!
    private var monitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1340, height: 430),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Grand Piano"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = NSColor(Palette.background)
        window.minSize = NSSize(width: 960, height: 360)
        window.contentView = NSHostingView(rootView: ContentView(piano: piano).padding(.top, 8))
        window.setFrameAutosaveName("PianoWindow")
        if !window.setFrameUsingName("PianoWindow") { window.center() }
        window.makeKeyAndOrderFront(nil)

        // Every key goes to the piano before anything else sees it.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            return self.piano.handle(event) ? nil : event
        }
        piano.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Hide Grand Piano", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Grand Piano", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let windowItem = NSMenuItem()
        main.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        windowMenu.items.last?.keyEquivalentModifierMask = [.command, .control]
        windowItem.submenu = windowMenu
        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }
}

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--self-test") {
    let dir = i + 1 < args.count ? args[i + 1] : FileManager.default.currentDirectoryPath
    exit(SelfTest.run(outputDir: URL(fileURLWithPath: dir)))
}
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    exit(MainActor.assumeIsolated { Snapshot.write(to: URL(fileURLWithPath: args[i + 1])) })
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
