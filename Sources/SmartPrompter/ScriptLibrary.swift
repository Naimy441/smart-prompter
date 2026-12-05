import AppKit
import Foundation

/// Saved scripts. Each script is a plain .txt file in Application Support; a small
/// index keeps names, target times and which one is open. Edits autosave.
@MainActor
final class ScriptLibrary: ObservableObject {
    static let shared = ScriptLibrary()

    struct Entry: Codable, Identifiable, Hashable {
        var id: UUID
        var name: String
        var fileName: String
        var targetSeconds: Int?
    }

    private struct Index: Codable {
        var entries: [Entry]
        var current: UUID?
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var currentID: UUID?
    @Published var text: String = "" { didSet { if text != oldValue { scheduleSave() } } }
    /// Set to show the import panel (the menu command and the header menu both use it).
    @Published var importing = false

    let folder: URL
    private var saveTask: Task<Void, Never>?

    var current: Entry? { entries.first { $0.id == currentID } }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = base.appendingPathComponent("Smart Prompter/Scripts", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        load()
    }

    private var indexURL: URL { folder.appendingPathComponent("library.json") }
    private func url(_ e: Entry) -> URL { folder.appendingPathComponent(e.fileName) }

    // MARK: Loading and saving

    private func load() {
        if let data = try? Data(contentsOf: indexURL), let index = try? JSONDecoder().decode(Index.self, from: data) {
            entries = index.entries.filter { FileManager.default.fileExists(atPath: url($0).path) }
            currentID = index.current
        }
        if entries.isEmpty { migrateOrSeed() }
        if current == nil { currentID = entries.first?.id }
        text = current.flatMap { try? String(contentsOf: url($0), encoding: .utf8) } ?? ""
        saveTask?.cancel()
    }

    /// First launch with a library: keep whatever was in the old single-script editor.
    private func migrateOrSeed() {
        let defaults = UserDefaults.standard
        let old = defaults.string(forKey: "script") ?? sampleScript
        var name = (defaults.string(forKey: "fileName") ?? "") as NSString
        name = name.deletingPathExtension as NSString
        let entry = makeEntry(name: name.length > 0 ? name as String : "My Script")
        try? old.write(to: url(entry), atomically: true, encoding: .utf8)
        entries = [entry]
        currentID = entry.id
        writeIndex()
    }

    private func writeIndex() {
        let index = Index(entries: entries, current: currentID)
        if let data = try? JSONEncoder().encode(index) { try? data.write(to: indexURL, options: .atomic) }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        guard let e = current else { return }
        try? text.write(to: url(e), atomically: true, encoding: .utf8)
        writeIndex()
    }

    // MARK: Actions

    func select(_ id: UUID) {
        guard id != currentID, let e = entries.first(where: { $0.id == id }) else { return }
        saveNow()
        currentID = id
        text = (try? String(contentsOf: url(e), encoding: .utf8)) ?? ""
        saveTask?.cancel()
        writeIndex()
    }

    func newScript(text newText: String = "", name: String? = nil) {
        saveNow()
        let e = makeEntry(name: name ?? uniqueName("Untitled"))
        try? newText.write(to: url(e), atomically: true, encoding: .utf8)
        entries.insert(e, at: 0)
        currentID = e.id
        text = newText
        saveTask?.cancel()
        writeIndex()
    }

    func duplicateCurrent() {
        guard let e = current else { return }
        newScript(text: text, name: uniqueName("\(e.name) copy"))
        if var copy = current { copy.targetSeconds = e.targetSeconds; replace(copy) }
    }

    func importFile(_ url: URL) throws {
        let loaded = try FileLoader.load(url)
        newScript(text: loaded, name: uniqueName(url.deletingPathExtension().lastPathComponent))
    }

    func rename(_ id: UUID, to rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, var e = entries.first(where: { $0.id == id }), e.name != name else { return }
        saveNow()
        let finalName = uniqueName(name, excluding: id)
        let newFile = fileName(for: finalName, excluding: id)
        try? FileManager.default.moveItem(at: url(e), to: folder.appendingPathComponent(newFile))
        e.name = finalName
        e.fileName = newFile
        replace(e)
    }

    /// Moves the script's file to the Trash, so it can be restored.
    func delete(_ id: UUID) {
        guard let e = entries.first(where: { $0.id == id }) else { return }
        try? FileManager.default.trashItem(at: url(e), resultingItemURL: nil)
        entries.removeAll { $0.id == id }
        if entries.isEmpty {
            let fresh = makeEntry(name: "Untitled")
            try? "".write(to: url(fresh), atomically: true, encoding: .utf8)
            entries = [fresh]
        }
        if currentID == id {
            currentID = entries[0].id
            text = (try? String(contentsOf: url(entries[0]), encoding: .utf8)) ?? ""
            saveTask?.cancel()
        }
        writeIndex()
    }

    func setTarget(_ seconds: Int?) {
        guard var e = current else { return }
        e.targetSeconds = seconds.flatMap { $0 > 0 ? $0 : nil }
        replace(e)
    }

    func revealInFinder() {
        saveNow()
        if let e = current { NSWorkspace.shared.activateFileViewerSelecting([url(e)]) }
    }

    // MARK: Helpers

    private func replace(_ e: Entry) {
        if let i = entries.firstIndex(where: { $0.id == e.id }) { entries[i] = e }
        writeIndex()
    }

    private func makeEntry(name: String) -> Entry {
        let id = UUID()
        return Entry(id: id, name: name, fileName: fileName(for: name, excluding: id), targetSeconds: nil)
    }

    private func uniqueName(_ base: String, excluding id: UUID? = nil) -> String {
        let taken = Set(entries.filter { $0.id != id }.map { $0.name.lowercased() })
        if !taken.contains(base.lowercased()) { return base }
        var n = 2
        while taken.contains("\(base) \(n)".lowercased()) { n += 1 }
        return "\(base) \(n)"
    }

    /// A safe, unused file name for a script name.
    private func fileName(for name: String, excluding id: UUID) -> String {
        let safe = name.replacingOccurrences(of: "[/:\\\\]", with: "-", options: .regularExpression)
        let taken = Set(entries.filter { $0.id != id }.map { $0.fileName.lowercased() })
        var candidate = "\(safe).txt", n = 2
        while taken.contains(candidate.lowercased()) || (FileManager.default.fileExists(atPath: folder.appendingPathComponent(candidate).path)
                                                         && !entries.contains { $0.id == id && $0.fileName == candidate }) {
            candidate = "\(safe) \(n).txt"
            n += 1
        }
        return candidate
    }
}
