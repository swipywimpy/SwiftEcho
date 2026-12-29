import AppKit

/// Tells people when GitHub has a newer release. They download it themselves. Releases go by the commit they were made
/// from, as in "swiftecho-4c95512b".
@MainActor
final class UpdateChecker {
    private static let api = "https://api.github.com/repos/\(repository)"
    private static let repository = "swipywimpy/SwiftEcho"
    private static let tagPrefix = "swiftecho-"
    private static let lastCheck = "lastUpdateCheck"
    private static let announced = "announcedVersion"

    /// Without the "+" of a build with changes of its own.
    private let current = AppBuild.commit?.prefix { $0 != "+" }.description ?? ""

    private struct Release: Decodable { let tag_name: String }
    private struct Comparison: Decodable { let status: String }

    /// Stays quiet unless there is a version it has not mentioned before.
    func checkDaily() async {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: AppPreference.checksForUpdates),
              Date.now.timeIntervalSince1970 - defaults.double(forKey: Self.lastCheck) > 86_400 else { return }
        let newer: String?
        do { newer = try await newerVersion() } catch { return }
        defaults.set(Date.now.timeIntervalSince1970, forKey: Self.lastCheck)
        guard let newer, defaults.string(forKey: Self.announced) != newer else { return }
        defaults.set(newer, forKey: Self.announced)
        announce(newer)
    }

    /// Always answers.
    func check() async {
        do {
            if let newer = try await newerVersion() {
                announce(newer)
            } else {
                show("SwiftEcho is up to date.", "You have version \(current).")
            }
        } catch {
            show("SwiftEcho could not check for updates.", error.localizedDescription)
        }
    }

    /// Nil when this is the newest version, or when nothing has been released.
    private func newerVersion() async throws -> String? {
        guard let release: Release = try await get("releases/latest") else { return nil }
        let latest = release.tag_name.replacing(Self.tagPrefix, with: "", maxReplacements: 1)
        if latest == current { return nil }
        // Commits have no order of their own, so GitHub has to say which came first. It does not know the commits of
        // someone who builds SwiftEcho from changes of their own.
        let comparison: Comparison? = try await get("compare/\(current)...\(release.tag_name)")
        return comparison?.status == "ahead" || comparison?.status == "diverged" ? latest : nil
    }

    /// Nil when GitHub has no such thing.
    private func get<Answer: Decodable>(_ path: String) async throws -> Answer? {
        guard let url = URL(string: "\(Self.api)/\(path)") else { return nil }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return try JSONDecoder().decode(Answer.self, from: data)
        case 404: return nil
        default: throw URLError(.badServerResponse)
        }
    }

    private func announce(_ version: String) {
        show("SwiftEcho \(version) is available.", "You have version \(current).", offersDownload: true)
    }

    private func show(_ title: String, _ text: String, offersDownload: Bool = false) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        if offersDownload {
            alert.addButton(withTitle: "Download")
            alert.addButton(withTitle: "Later")
        }
        let answer: (NSApplication.ModalResponse) -> Void = {
            if offersDownload, $0 == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(string: "https://github.com/\(Self.repository)/releases/latest")!)
            }
        }
        alert.window.preventsApplicationTerminationWhenModal = false
        // Right after launch, no window counts as the main one yet.
        if let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) {
            alert.beginSheetModal(for: window, completionHandler: answer)
        } else {
            answer(alert.runModal())
        }
    }
}
