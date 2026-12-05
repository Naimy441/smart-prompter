import AppKit
import SwiftUI

@main
struct SmartPrompterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Smart Prompter", id: "main") {
            RootView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 760, height: 460)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Script") { ScriptLibrary.shared.newScript() }
                    .keyboardShortcut("n", modifiers: .command)
                Button("Import File…") { ScriptLibrary.shared.importing = true }
                    .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    Task { await Updater.shared.check(userInitiated: true) }
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { ScriptLibrary.shared.saveNow() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Frosted, desktop-blurring window background.
struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Applies window-level behavior: always-on-top and hiding from screen capture.
struct WindowConfigurator: NSViewRepresentable {
    var floating: Bool
    var hidden: Bool

    func makeNSView(context: Context) -> ConfigView { ConfigView() }
    func updateNSView(_ v: ConfigView, context: Context) {
        v.floating = floating
        v.hideFromCapture = hidden
        v.apply()
    }

    final class ConfigView: NSView {
        var floating = true
        var hideFromCapture = true
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }
        func apply() {
            guard let w = window else { return }
            w.sharingType = hideFromCapture ? .none : .readOnly
            w.level = floating ? .floating : .normal
            // When pinned, follow the user to every Space, including full-screen apps.
            w.collectionBehavior.insert(.fullScreenAuxiliary)
            if floating { w.collectionBehavior.insert(.canJoinAllSpaces) } else { w.collectionBehavior.remove(.canJoinAllSpaces) }
            w.isMovableByWindowBackground = true
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
        }
    }
}

struct RootView: View {
    @StateObject private var controller = PrompterController()
    @ObservedObject private var library = ScriptLibrary.shared
    @AppStorage("fontSize") private var fontSize = 34.0
    @AppStorage("floating") private var floating = true
    @AppStorage("hideFromCapture") private var hidden = true
    @State private var editing = true
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        ZStack {
            if editing {
                EditorView(library: library) {
                    library.saveNow()
                    controller.load(library.text)
                    controller.targetSeconds = library.current?.targetSeconds
                    withAnimation(.smooth(duration: 0.35)) { editing = false }
                    controller.start()
                }
                .transition(.opacity)
            } else {
                PrompterView(controller: controller, fontSize: $fontSize, floating: $floating, hidden: $hidden) {
                    controller.stop()
                    withAnimation(.smooth(duration: 0.35)) { editing = true }
                }
                .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .frame(minWidth: 300, minHeight: 170)
        .background(GlassBackground().ignoresSafeArea())
        .background(WindowConfigurator(floating: floating, hidden: hidden))
        .preferredColorScheme(.dark)
        .task { await updater.check() }
        .alert(item: $updater.prompt) { prompt in
            switch prompt {
            case .upToDate:
                Alert(title: Text("You're up to date"),
                      message: Text("Smart Prompter \(Updater.currentVersion) is the latest version."))
            case .available(let version):
                Alert(title: Text("Smart Prompter \(version) is available"),
                      message: Text("You have \(Updater.currentVersion). Install now? The app will restart."),
                      primaryButton: .default(Text("Install")) { Task { await updater.install() } },
                      secondaryButton: .cancel(Text("Later")))
            case .failed(let message):
                Alert(title: Text("Update failed"), message: Text(message))
            }
        }
    }
}

let sampleScript = """
Welcome to Smart Prompter. Paste your script here, then press Start.

As you read out loud, the text follows your voice and scrolls at your pace. If you skip ahead, it finds you. If you go off on a tangent, it waits, and picks up again the moment you return to the script.

Make the window bigger to see more of your script, or smaller to see less. Click any word to jump there.
"""
