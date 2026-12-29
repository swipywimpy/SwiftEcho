import EchoKit
import Observation
import SwiftUI

/// Mirrors the installed extensions. The engine delivers every callback on the main thread.
@MainActor
@Observable
final class ExtensionsModel {
    private(set) var installed: [EchoExtensionInfo] = []
    private(set) var available: [EchoAvailableExtension] = []
    private(set) var stores: [EchoStore] = []
    private(set) var isCheckingUpdates = false
    private(set) var message: EchoExtensionMessage?
    /// The extension the Extensions page shows.
    var selection: String?
    /// What is being changed right now.
    private(set) var busy: Set<String> = []
    var error: String?
    /// The sheet for adding an extension without its file, if it is open.
    var lookup: Lookup?

    struct Lookup: Identifiable, Equatable {
        enum Kind { case link, shortcode }
        let kind: Kind
        /// The window that shows it. Otherwise both the main window and Settings would.
        let isInSettings: Bool
        var id: Kind { kind }
    }
    /// A login chosen in a menu, for the Extensions page to start.
    var requestedLogin: RequestedLogin?

    struct RequestedLogin: Equatable {
        let extensionId: String
        let methodId: String
    }

    @ObservationIgnored let engine: EchoExtensions
    @ObservationIgnored private let web = WebSessions()
    @ObservationIgnored private var subscriptions: [EchoSubscription] = []
    @ObservationIgnored private var messageTimeout: Task<Void, Never>?

    init(_ engine: EchoExtensions) {
        self.engine = engine
        subscriptions = [
            engine.observe { [weak self] state in
                MainActor.assumeIsolated {
                    self?.installed = state.installed
                    self?.available = state.available
                    self?.stores = state.stores
                    self?.isCheckingUpdates = state.isCheckingUpdates
                }
            },
            engine.observeMessages { [weak self] message in
                MainActor.assumeIsolated { self?.show(message) }
            },
            engine.observeWebRequests { [weak self] requests in
                MainActor.assumeIsolated { self?.web.update(requests) }
            },
        ]
    }

    func close() {
        subscriptions.forEach { $0.cancel() }
        web.update([])
    }

    /// Runs one engine call at a time for each `key`, and shows what goes wrong.
    func perform(
        _ key: String, onSuccess: (() -> Void)? = nil, onFailure: (() -> Void)? = nil,
        _ action: (@escaping (String?) -> Void) -> Void
    ) {
        guard busy.insert(key).inserted else { return }
        action { [weak self] error in
            MainActor.assumeIsolated {
                self?.busy.remove(key)
                if let error {
                    self?.error = error
                    onFailure?()
                } else {
                    onSuccess?()
                }
            }
        }
    }

    func remove(_ item: EchoExtensionInfo) {
        let ids = installed.filter { $0.packageId == item.packageId }.map(\.id)
        perform(item.id) { [web] in
            ids.forEach(web.forget)
        } _: {
            engine.remove(packageId: item.packageId, onFinished: $0)
        }
    }

    // MARK: Messages

    private func show(_ message: EchoExtensionMessage?) {
        messageTimeout?.cancel()
        withAnimation(.smooth) { self.message = message }
        guard message != nil else { return }
        messageTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self?.dismissMessage(usedAction: false) }
        }
    }

    /// The extension waits for this.
    func dismissMessage(usedAction: Bool) {
        guard let message else { return }
        engine.dismissMessage(id: message.id, usedAction: usedAction)
    }
}

extension View {
    /// Notices extensions send.
    func showsExtensionMessages(at edge: VerticalEdge) -> some View { modifier(ExtensionMessages(edge: edge)) }
}

private struct ExtensionMessages: ViewModifier {
    @Environment(PlayerModel.self) private var player
    let edge: VerticalEdge

    func body(content: Content) -> some View {
        content.overlay(alignment: edge == .top ? .top : .bottom) {
            if let message = player.extensions.message {
                HStack(spacing: 12) {
                    Text(message.text).lineLimit(3)
                    if let action = message.actionTitle {
                        Button(action) { player.extensions.dismissMessage(usedAction: true) }.buttonStyle(.borderless)
                    }
                    Button("Dismiss", systemImage: "xmark") { player.extensions.dismissMessage(usedAction: false) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glass(in: .rect(cornerRadius: 16))
                .frame(maxWidth: 460)
                .padding(14)
                .transition(.move(edge: edge == .top ? .top : .bottom).combined(with: .opacity))
            }
        }
    }
}
