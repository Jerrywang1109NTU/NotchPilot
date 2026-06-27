import Foundation
import Combine

/// Paid-tier gate. The full (Developer-ID web) build is always Pro; the future Mac App Store build
/// will flip `isPro` from a StoreKit unlock. Kept as an injected `ObservableObject` (like `UIState`)
/// so views react when the unlock state changes.
///
/// Preview the FREE tier on a normal build with either:
///   defaults write com.personal.notchpilot forceFree -bool true   # then relaunch
///   NOTCHPILOT_FREE=1 ...NotchPilot                                # env override
@MainActor
final class Entitlements: ObservableObject {

    /// True = paid features (the collapsed-pill quota glance, …) are unlocked.
    @Published private(set) var isPro: Bool

    init() {
        let forced = UserDefaults.standard.bool(forKey: "forceFree")
            || ProcessInfo.processInfo.environment["NOTCHPILOT_FREE"] == "1"
        #if MAS
        // Mac App Store build: locked until a StoreKit non-consumable unlock restores it.
        isPro = false
        #else
        isPro = !forced
        #endif
    }

    /// Called once a purchase/restore (StoreKit, MAS build) or a valid license (web build) is verified.
    func unlock() { isPro = true }
    func lock() { isPro = false }
}
