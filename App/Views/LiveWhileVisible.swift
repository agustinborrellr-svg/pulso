import SwiftUI

/// Turns the strap's live pulse on while this screen is on view and off when it goes (the stream costs the strap a
/// notification a second, so only the screens that show the pulse ask for it). The clients are screen-only in
/// `AppModel`, so with the app in the background they don't count even if the screen never disappeared.
private struct LiveWhileVisible: ViewModifier {
    @EnvironmentObject var model: AppModel
    let client: String

    func body(content: Content) -> some View {
        content
            .onAppear { if model.hasOnboarded && !AppMode.screenshots { model.setLive(true, client: client) } }
            .onDisappear { model.setLive(false, client: client) }
    }
}

extension View {
    func liveWhileVisible(_ client: String) -> some View { modifier(LiveWhileVisible(client: client)) }
}
