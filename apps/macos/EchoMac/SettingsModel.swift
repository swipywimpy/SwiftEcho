import AppKit
import EchoKit
import Observation
import SwiftUI

/// Mirrors the engine's playback settings.
@MainActor
@Observable
final class SettingsModel {
    /// Nil until the engine has read them.
    private(set) var state: EchoSettingsState?
    @ObservationIgnored let engine: EchoSettings
    @ObservationIgnored private var subscription: EchoSubscription?

    init(_ engine: EchoSettings) {
        self.engine = engine
        subscription = engine.observe { [weak self] state in
            MainActor.assumeIsolated { self?.state = state }
        }
    }

    func close() { subscription?.cancel() }
}

/// Settings only this app has, kept in its defaults.
enum AppPreference {
    static let appearance = "appearance"
    static let showsMenuBarPlayer = "showsMenuBarPlayer"

    @MainActor static func registerDefaults() {
        UserDefaults.standard.register(defaults: [showsMenuBarPlayer: true])
    }
}

enum Appearance: String, CaseIterable {
    case system, light, dark

    var title: LocalizedStringKey {
        switch self {
        case .system: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// Covers every window, open panels included.
    @MainActor func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    static var saved: Self {
        UserDefaults.standard.string(forKey: AppPreference.appearance).flatMap(Self.init) ?? .system
    }
}
