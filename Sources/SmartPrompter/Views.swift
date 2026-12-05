import SwiftUI

struct EditorView: View {
    @ObservedObject var library: ScriptLibrary
    var onStart: () -> Void

    @ObservedObject private var updater = Updater.shared
    @State private var importError: String?
    @State private var renaming = false
    @State private var renameText = ""
    @State private var confirmingDelete = false

    private var wordCount: Int { Cues.spokenWordCount(library.text) }

    @ViewBuilder private var updateControl: some View {
        switch updater.state {
        case .available(let version):
            Button { Task { await updater.install() } } label: {
                Label("Update to \(version)", systemImage: "arrow.down.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.glassProminent)
            .tint(.green)
            .help("Download, install and restart")
        case .downloading, .installing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(updater.state == .downloading ? "Downloading…" : "Installing…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .glassEffect(.regular, in: .capsule)
        default:
            EmptyView()
        }
    }

    private func importResult(_ result: Result<URL, Error>) {
        do {
            try library.importFile(try result.get())
        } catch let error as CocoaError where error.code == .userCancelled {
        } catch {
            importError = error.localizedDescription
        }
    }

    /// The script name doubles as the library menu.
    private var libraryMenu: some View {
        Menu {
            Section("Scripts") {
                ForEach(library.entries) { entry in
                    Toggle(entry.name, isOn: Binding(get: { entry.id == library.currentID },
                                                     set: { if $0 { library.select(entry.id) } }))
                }
            }
            Divider()
            Button("New Script", systemImage: "plus") { library.newScript() }
            Button("Import File…", systemImage: "square.and.arrow.down") { library.importing = true }
            Button("Duplicate", systemImage: "plus.square.on.square") { library.duplicateCurrent() }
            Button("Rename…", systemImage: "pencil") {
                renameText = library.current?.name ?? ""
                renaming = true
            }
            Button("Show in Finder", systemImage: "folder") { library.revealInFinder() }
            Divider()
            Button("Delete…", systemImage: "trash", role: .destructive) { confirmingDelete = true }
        } label: {
            HStack(spacing: 5) {
                Text(library.current?.name ?? "Smart Prompter")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Your saved scripts")
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                libraryMenu
                Spacer(minLength: 8)
                updateControl
                Text("\(wordCount) words · ~\(max(1, Int((Double(wordCount) / 150).rounded()))) min")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .layoutPriority(-1)
                TargetTimeButton(library: library, wordCount: wordCount)
                Button { NotificationCenter.default.post(name: .wrapCue, object: nil) } label: {
                    Label("Cue", systemImage: "flag")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(.glass)
                .controlSize(.regular)
                .keyboardShortcut("k", modifiers: .command)
                .help("Turn the selection into a cue: shown in the prompter, never tracked (⌘K)")
                Button(action: onStart) {
                    Label("Start", systemImage: "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.regular)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(wordCount == 0)
                .help("Start prompting (⌘↩)")
            }
            // Same height as the title bar, so this row is centered on the window buttons.
            .frame(height: 32)
            .padding(.leading, 78)
            .padding(.trailing, 8)
            .padding(.top, 1)

            ZStack(alignment: .topLeading) {
                ScriptEditor(text: $library.text)
                    .padding(4)
                if library.text.isEmpty {
                    Text("Paste or type your script…\nWrap presenter notes in $[ ] to make them cues.")
                        .font(.system(size: 17))
                        .lineSpacing(4)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 21)
                        .padding(.top, 16)
                        .allowsHitTesting(false)
                }
            }
            .glassEffect(.regular.tint(.white.opacity(0.02)), in: .rect(cornerRadius: 18))
            .padding([.horizontal, .bottom], 12)
        }
        .fileImporter(isPresented: $library.importing, allowedContentTypes: FileLoader.contentTypes, onCompletion: importResult)
        .alert("Couldn't open file", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
        .alert("Rename Script", isPresented: $renaming) {
            TextField("Name", text: $renameText)
            Button("Rename") { if let id = library.currentID { library.rename(id, to: renameText) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete “\(library.current?.name ?? "")”?", isPresented: $confirmingDelete) {
            Button("Move to Trash", role: .destructive) { if let id = library.currentID { library.delete(id) } }
        } message: {
            Text("The script file moves to the Trash, so you can restore it from there.")
        }
    }
}

/// Sets how long the script should take. Shown as a compact glass button in the editor.
struct TargetTimeButton: View {
    @ObservedObject var library: ScriptLibrary
    let wordCount: Int
    @State private var open = false

    private var target: Int? { library.current?.targetSeconds }

    var body: some View {
        Button { open = true } label: {
            Label(target.map(formatClock) ?? "Time", systemImage: "timer")
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
        }
        .buttonStyle(.glass)
        .controlSize(.regular)
        .help(target == nil ? "Set a target length for this script" : "Target length for this script")
        .popover(isPresented: $open, arrowEdge: .bottom) { editor }
    }

    private var editor: some View {
        let value = target ?? 0
        let minutes = Binding(get: { value / 60 }, set: { library.setTarget($0 * 60 + value % 60) })
        let seconds = Binding(get: { value % 60 }, set: { library.setTarget((value / 60) * 60 + $0) })
        let estimate = Int((Double(wordCount) / 150 * 60).rounded())
        return VStack(alignment: .leading, spacing: 12) {
            Text("Target length").font(.headline)
            HStack(spacing: 14) {
                Stepper(value: minutes, in: 0...180) { Text("\(minutes.wrappedValue) min").monospacedDigit().frame(width: 56, alignment: .leading) }
                Stepper(value: seconds, in: 0...45, step: 15) { Text("\(seconds.wrappedValue) sec").monospacedDigit().frame(width: 52, alignment: .leading) }
            }
            HStack(spacing: 6) {
                ForEach([1, 3, 5, 10], id: \.self) { m in
                    Button("\(m) min") { library.setTarget(m * 60) }
                }
            }
            .controlSize(.small)
            Divider()
            HStack {
                Button("Use estimate (\(formatClock(estimate)))") { library.setTarget(estimate) }
                    .disabled(estimate == 0)
                Spacer()
                Button("No target") { library.setTarget(nil) }
                    .disabled(target == nil)
            }
            .controlSize(.small)
            Text("The estimate assumes 150 words per minute.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 300)
    }
}

/// 75 → "1:15", 3725 → "1:02:05".
func formatClock(_ seconds: Int) -> String {
    let s = max(0, seconds)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

struct PrompterView: View {
    @ObservedObject var controller: PrompterController
    @Binding var fontSize: Double
    @Binding var floating: Bool
    @Binding var hidden: Bool
    var onEdit: () -> Void

    @State private var hovering = true

    private var showBar: Bool { hovering || !controller.isRunning }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                PrompterTextView(controller: controller, fontSize: fontSize)
                    .mask(LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.09),
                        .init(color: .black, location: 0.91),
                        .init(color: .clear, location: 1),
                    ], startPoint: .top, endPoint: .bottom))

                // Time and pace, small and out of the way in the corner.
                TimerReadout(controller: controller)
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)

                controlBar(compact: geo.size.width < 480)
                    .padding(12)
                    .opacity(showBar ? 1 : 0)
                    .offset(y: showBar ? 0 : 12)
                    .animation(.smooth(duration: 0.3), value: showBar)
            }
        }
        .onHover { hovering = $0 }
        .background(shortcuts)
    }

    private func controlBar(compact: Bool) -> some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button(action: onEdit) { Image(systemName: "square.and.pencil") }
                    .help("Edit script (Esc)")
                Button(action: controller.toggle) {
                    Image(systemName: controller.isRunning ? "pause.fill" : "mic.fill")
                }
                .help(controller.isRunning ? "Stop listening (Space)" : "Start listening (Space)")

                StatusPill(status: controller.status, wpm: controller.wpm)

                Spacer(minLength: 0)

                if !compact {
                    Button { fontSize = max(16, fontSize - 3) } label: { Image(systemName: "textformat.size.smaller") }
                        .help("Smaller text (⌘−)")
                    Button { fontSize = min(96, fontSize + 3) } label: { Image(systemName: "textformat.size.larger") }
                        .help("Larger text (⌘=)")
                    Button { floating.toggle() } label: { Image(systemName: floating ? "pin.fill" : "pin.slash") }
                        .help(floating ? "Always on top: on" : "Always on top: off")
                    Button { hidden.toggle() } label: { Image(systemName: hidden ? "eye.slash.fill" : "eye") }
                        .help(hidden ? "Hidden from screen sharing" : "Visible to screen sharing")
                }
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
        }
    }

    private var shortcuts: some View {
        Group {
            Button("") { controller.toggle() }.keyboardShortcut(.space, modifiers: [])
            Button("") { onEdit() }.keyboardShortcut(.escape, modifiers: [])
            Button("") { controller.nudge(-8) }.keyboardShortcut(.upArrow, modifiers: [])
            Button("") { controller.nudge(8) }.keyboardShortcut(.downArrow, modifiers: [])
            Button("") { controller.jump(to: 0); controller.resetTimer() }.keyboardShortcut("r", modifiers: .command)
            Button("") { fontSize = min(96, fontSize + 3) }.keyboardShortcut("=", modifiers: .command)
            Button("") { fontSize = max(16, fontSize - 3) }.keyboardShortcut("-", modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
    }
}

/// Two numbers in the corner. With a target: time left, and how far ahead/behind you'll
/// finish at your current pace. Without one: time elapsed, and estimated time left.
struct TimerReadout: View {
    @ObservedObject var controller: PrompterController

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in content }
    }

    private var content: some View {
        let status = controller.status
        let elapsed = Int(controller.elapsed)
        let remaining = controller.remainingWords
        let measured = controller.wpm > 0
        let pace = measured ? Double(controller.wpm) : 150
        let estLeft = Int((Double(remaining) / pace * 60).rounded())
        let done = status == .finished || remaining == 0

        var primary = formatClock(elapsed), primaryColor = Color.white
        var secondary: String?, secondaryColor = Color.secondary
        var tip = StatusPill.label(for: status, wpm: controller.wpm)

        if let target = controller.targetSeconds {
            let left = target - elapsed
            primary = left >= 0 ? formatClock(left) : "+" + formatClock(-left)
            primaryColor = left >= 0 ? .white : .red
            tip += "\n\(left >= 0 ? "\(formatClock(left)) left of" : "\(formatClock(-left)) over") your \(formatClock(target)) target."
            if measured && !done {
                let delta = estLeft - left   // > 0: on course to run over
                if abs(delta) < 5 {
                    secondary = "on pace"; secondaryColor = .green
                } else {
                    secondary = (delta > 0 ? "+" : "−") + formatClock(abs(delta))
                    secondaryColor = delta > 0 ? .orange : .green
                }
                tip += "\nAt \(controller.wpm) wpm you'll finish " + (abs(delta) < 5 ? "right on time." : "about \(formatClock(abs(delta))) \(delta > 0 ? "late" : "early").")
                if left > 0 && delta >= 5 { tip += " Read at \(Int(Double(remaining) / (Double(left) / 60))) wpm to finish on time." }
            }
        } else {
            tip += "\nElapsed reading time."
            if !done {
                secondary = "≈" + formatClock(estLeft) + " left"
                secondaryColor = .secondary
                tip += "\nAbout \(formatClock(estLeft)) to go at \(measured ? "your current \(controller.wpm)" : "150") wpm."
            }
        }

        return HStack(spacing: 7) {
            Circle()
                .fill(StatusPill.color(for: status))
                .frame(width: 7, height: 7)
                .shadow(color: StatusPill.color(for: status).opacity(0.8), radius: 4)
            Text(primary)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(primaryColor)
            if let secondary {
                Text(secondary)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(secondaryColor)
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
        .help(tip)
        .contextMenu { Button("Reset Timer") { controller.resetTimer() } }
    }
}

struct StatusPill: View {
    let status: PrompterController.Status
    let wpm: Int

    static func color(for status: PrompterController.Status) -> Color { StatusPill(status: status, wpm: 0).info.1 }
    static func label(for status: PrompterController.Status, wpm: Int) -> String { StatusPill(status: status, wpm: wpm).info.0 }

    fileprivate var info: (String, Color) {
        switch status {
        case .idle: ("Ready", .gray)
        case .starting: ("Starting…", .yellow)
        case .listening: ("Listening — start reading", .cyan)
        case .following: (wpm > 0 ? "Following · \(wpm) wpm" : "Following", .green)
        case .paused: ("Paused", .yellow)
        case .offScript: ("Off script — waiting", .orange)
        case .finished: ("End of script", .mint)
        case .error(let message): (message, .red)
        }
    }

    var body: some View {
        let (label, color) = info
        HStack(spacing: 7) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
                .shadow(color: color.opacity(0.8), radius: 4)
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.tail)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .glassEffect(.regular, in: .capsule)
        .animation(.smooth, value: label)
    }
}
