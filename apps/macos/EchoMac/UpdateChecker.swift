import AppKit

/// Tells people when GitHub has a newer release. They download it themselves.
@MainActor
final class UpdateChecker {
    private static let repository = "swipywimpy/SwiftEcho"
    private static let lastCheck = "lastUpdateCheck"
    private static let announced = "announcedVersion"

    private struct Release: Decodable { let tag_name: String }

    /// Stays quiet unless there is a version it has not mentioned before.
    func checkDaily() async {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: AppPreference.checksForUpdates),
              Date.now.timeIntervalSince1970 - defaults.double(forKey: Self.lastCheck) > 86_400,
              let latest = try? await latestVersion() else { return }
        defaults.set(Date.now.timeIntervalSince1970, forKey: Self.lastCheck)
        guard isNewer(latest), defaults.string(forKey: Self.announced) != latest else { return }
        defaults.set(latest, forKey: Self.announced)
        announce(latest)
    }

    /// Always answers.
    func check() async {
        do {
            let latest = try await latestVersion()
            if isNewer(latest) {
                announce(latest)
            } else {
                show("SwiftEcho is up to date.", "Version \(AppBuild.number) is the newest one.")
            }
        } catch {
            show("SwiftEcho could not check for updates.", error.localizedDescription)
        }
    }

    /// Tags may put words before the number, as in "swiftecho-0.2.0".
    private func latestVersion() async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return String(try JSONDecoder().decode(Release.self, from: data).tag_name.drop { !$0.isNumber })
        case 404: return AppBuild.number // Nothing has been released yet.
        default: throw URLError(.badServerResponse)
        }
    }

    private func isNewer(_ version: String) -> Bool {
        version.compare(AppBuild.number, options: .numeric) == .orderedDescending
    }

    private func announce(_ version: String) {
        show("SwiftEcho \(version) is available.", "You have version \(AppBuild.number).", offersDownload: true)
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
