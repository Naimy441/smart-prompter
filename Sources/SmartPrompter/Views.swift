import SwiftUI

struct EditorView: View {
    @Binding var script: String
    var onStart: () -> Void

    @AppStorage("fileName") private var fileName = ""
    @ObservedObject private var updater = Updater.shared
    @State private var importing = false
    @State private var importError: String?

    private var wordCount: Int { Cues.spokenWordCount(script) }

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

    private func open(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            script = try FileLoader.load(url)
            fileName = url.lastPathComponent
        } catch let error as CocoaError where error.code == .userCancelled {
        } catch {
            importError = error.localizedDescription
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Text(fileName.isEmpty ? "Smart Prompter" : fileName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                updateControl
                Text("\(wordCount) words · ~\(max(1, Int((Double(wordCount) / 150).rounded()))) min")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .layoutPriority(-1)
                Button { NotificationCenter.default.post(name: .wrapCue, object: nil) } label: {
                    Label("Cue", systemImage: "flag")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(.glass)
                .controlSize(.regular)
                .keyboardShortcut("k", modifiers: .command)
                .help("Turn the selection into a cue: shown in the prompter, never tracked (⌘K)")
                Button { importing = true } label: {
                    Label("Open", systemImage: "doc.text")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(.glass)
                .controlSize(.regular)
                .keyboardShortcut("o", modifiers: .command)
                .help("Open a text, Markdown, Word, RTF or PDF file (⌘O)")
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
                ScriptEditor(text: $script)
                    .padding(4)
                if script.isEmpty {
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
        .fileImporter(isPresented: $importing, allowedContentTypes: FileLoader.contentTypes, onCompletion: open)
        .alert("Couldn't open file", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }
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

                // While the bar is hidden, a small dot keeps the status visible without covering text.
                StatusDot(status: controller.status)
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .opacity(showBar ? 0 : 1)
                    .animation(.smooth(duration: 0.3), value: showBar)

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
            Button("") { controller.jump(to: 0) }.keyboardShortcut("r", modifiers: .command)
            Button("") { fontSize = min(96, fontSize + 3) }.keyboardShortcut("=", modifiers: .command)
            Button("") { fontSize = max(16, fontSize - 3) }.keyboardShortcut("-", modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
    }
}

struct StatusDot: View {
    let status: PrompterController.Status
    var body: some View {
        Circle()
            .fill(StatusPill.color(for: status))
            .frame(width: 8, height: 8)
            .shadow(color: StatusPill.color(for: status).opacity(0.8), radius: 4)
            .padding(7)
            .glassEffect(.regular, in: .circle)
            .help(StatusPill.label(for: status, wpm: 0))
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
