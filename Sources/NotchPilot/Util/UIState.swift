import SwiftUI

/// Ephemeral UI state that must survive the panel view being torn down/rebuilt as it collapses
/// and re-opens (so it is NOT persisted to disk, unlike AppConfig). Owned by AppDelegate.
@MainActor
final class UIState: ObservableObject {
    /// The settings section last scrolled to, so reopening 设置 restores roughly where you were.
    @Published var settingsScrollAnchor: String?
}
