import AppKit
import Foundation
import Security

/// Checks GitHub Releases for a newer version and installs it in place.
/// A download is only installed if it is signed by our Developer ID team and notarized.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    enum State: Equatable { case idle, checking, available(String), downloading, installing }
    enum Prompt: Identifiable, Equatable {
        case upToDate, available(String), failed(String)
        var id: String { "\(self)" }
    }

    @Published private(set) var state: State = .idle
    @Published var prompt: Prompt?
    private var dmgURL: URL?

    nonisolated static let repo = "Naimy441/smart-prompter"
    nonisolated static let bundleID = "app.smartprompter.SmartPrompter"
    nonisolated static let teamID = "357LV459V2"
    nonisolated static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    func check(userInitiated: Bool = false) async {
        guard state == .idle || state == .checking || isAvailable else { return }
        state = .checking
        do {
            let latest = try await Self.fetchLatest()
            if Self.isNewer(latest.version, than: Self.currentVersion) {
                dmgURL = latest.dmg
                state = .available(latest.version)
                if userInitiated { prompt = .available(latest.version) }
            } else {
                state = .idle
                if userInitiated { prompt = .upToDate }
            }
        } catch {
            state = .idle
            if userInitiated { prompt = .failed("Couldn't check for updates: \(error.localizedDescription)") }
        }
    }

    private var isAvailable: Bool { if case .available = state { true } else { false } }

    func install() async {
        guard let dmgURL, case .available(let version) = state else { return }
        state = .downloading
        do {
            let staged = try await Self.downloadAndVerify(dmgURL)
            state = .installing
            let target = Bundle.main.bundleURL
            do {
                try Self.replace(target, with: staged)
            } catch {
                // No permission to write here: hand the user the verified download instead.
                NSWorkspace.shared.activateFileViewerSelecting([staged])
                throw UpdateError("Couldn't replace the app in \(target.deletingLastPathComponent().path). The verified update is open in Finder: drag it into Applications.")
            }
            Self.relaunch(target)
        } catch {
            state = .available(version)
            prompt = .failed(error.localizedDescription)
        }
    }

    // MARK: - Steps (nonisolated so they can be tested on their own)

    struct Latest { let version: String; let dmg: URL }

    nonisolated static func fetchLatest() async throws -> Latest {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("SmartPrompter-Updater", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError("GitHub didn't return release information.") }
        struct Release: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: URL }
            let tag_name: String
            let assets: [Asset]
        }
        let r = try JSONDecoder().decode(Release.self, from: data)
        guard let dmg = r.assets.first(where: { $0.name.hasSuffix(".dmg") })?.browser_download_url,
              dmg.host == "github.com" else { throw UpdateError("The latest release has no disk image.") }
        return Latest(version: r.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV")), dmg: dmg)
    }

    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }, pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Downloads the disk image, copies the app out of it, and verifies it. Returns the staged app.
    nonisolated static func downloadAndVerify(_ url: URL) async throws -> URL {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("SmartPrompterUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)

        let (tmp, resp) = try await URLSession.shared.download(from: url)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError("The download failed.") }
        let dmg = work.appendingPathComponent("update.dmg")
        try fm.moveItem(at: tmp, to: dmg)

        let mount = work.appendingPathComponent("mnt")
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        try run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path])
        defer { _ = try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }

        guard let name = try fm.contentsOfDirectory(atPath: mount.path).first(where: { $0.hasSuffix(".app") }) else {
            throw UpdateError("The disk image doesn't contain the app.")
        }
        let staged = work.appendingPathComponent(name)
        try run("/usr/bin/ditto", [mount.appendingPathComponent(name).path, staged.path])
        try verify(staged)
        return staged
    }

    /// The app must be ours (bundle ID + Developer ID team), intact, and accepted by Gatekeeper (notarized).
    nonisolated static func verify(_ app: URL) throws {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else {
            throw UpdateError("The update isn't a valid app.")
        }
        let reqText = "anchor apple generic and identifier \"\(bundleID)\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"\(teamID)\""
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(reqText as CFString, [], &requirement) == errSecSuccess, let requirement else {
            throw UpdateError("Couldn't build the signature check.")
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw UpdateError("The update isn't signed by the Smart Prompter developer, so it wasn't installed.")
        }
        guard (try? run("/usr/sbin/spctl", ["--assess", "--type", "execute", app.path])) != nil else {
            throw UpdateError("macOS couldn't confirm the update is notarized, so it wasn't installed.")
        }
    }

    nonisolated static func replace(_ target: URL, with staged: URL) throws {
        _ = try FileManager.default.replaceItemAt(target, withItemAt: staged)
    }

    /// Waits for this process to quit, then opens the (new) app.
    static func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"",
                       "sh", "\(ProcessInfo.processInfo.processIdentifier)", app.path]
        try? p.run()
        NSApp.terminate(nil)
    }

    @discardableResult
    nonisolated static func run(_ exe: String, _ args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        guard p.terminationStatus == 0 else { throw UpdateError("\((exe as NSString).lastPathComponent) failed: \(text)") }
        return text
    }
}

struct UpdateError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
