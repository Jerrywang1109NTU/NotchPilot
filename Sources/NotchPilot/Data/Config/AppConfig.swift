import SwiftUI
import Combine

// MARK: - Provider abstraction (the extension point for future platforms)

/// A usage "provider" shown as a dashboard card. Today: Claude Code + Codex.
/// To add a platform later: add a case here, a `ProviderConfig` field in `ConfigData`,
/// a data store, and a card view — the dashboard renders whatever is in `providerOrder`.
enum ProviderKind: String, Codable, CaseIterable, Identifiable {
    case claude, codex
    var id: String { rawValue }
    var title: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex:  return "Codex"
        }
    }
}

/// How a provider authenticates — a subscription (Max/Plus) or a metered API key.
/// For Claude/Codex this is mostly a display + pricing hint (the real mode is read from
/// the CLI's auth file); for future API providers it gates a key/base-URL.
enum AccountType: String, Codable, CaseIterable, Identifiable {
    case subscription, apiKey
    var id: String { rawValue }
    var label: String {
        switch self {
        case .subscription: return L("settings.subscription")
        case .apiKey:       return "API Key"
        }
    }
}

/// Per-provider, user-editable settings.
struct ProviderConfig: Codable, Equatable {
    var enabled = true
    var accountType: AccountType = .subscription
    var modelOverride = ""          // "" = auto-detect from the transcript
    var contextWindowOverride = 0   // 0 = auto (e.g. fixes Opus-4.8 1M guessing)
}

/// A Codable sRGB color so accent colors can be persisted and edited with a ColorPicker.
struct RGBA: Codable, Equatable {
    var r: Double, g: Double, b: Double, a: Double

    init(r: Double, g: Double, b: Double, a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }

    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(r: Double(ns.redComponent), g: Double(ns.greenComponent),
                  b: Double(ns.blueComponent), a: Double(ns.alphaComponent))
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }

    func isClose(to other: RGBA, tolerance: Double = 0.005) -> Bool {
        abs(r - other.r) < tolerance &&
        abs(g - other.g) < tolerance &&
        abs(b - other.b) < tolerance &&
        abs(a - other.a) < tolerance
    }
}

// MARK: - The persisted configuration

struct ConfigData: Codable, Equatable {
    static let defaultClaudeAccent = RGBA(r: 0.93, g: 0.49, b: 0.27)
    static let defaultCodexAccent = RGBA(r: 0.60, g: 0.45, b: 1.00)
    static let legacyCodexAccent = RGBA(r: 0.36, g: 0.82, b: 0.65)
    static let legacyOpenHeight: Double = 476
    static let defaultOpenHeight: Double = 420

    // Cards (providers) — order + per-provider settings.
    var providerOrder: [ProviderKind] = [.claude, .codex]
    var claude = ProviderConfig()
    var codex = ProviderConfig()

    // Feature tabs (the dashboard + settings tabs are always available).
    var filesTabEnabled = true

    // Saved one-tap automations (dashboard right column). Generated via Claude Code or Codex, frozen at save.
    var automations: [AutomationButton] = []

    // Budgets (Claude proxy ring denominators) + refresh cadence.
    var claudeFiveHourBudget: Double = 12_000_000
    var claudeWeeklyBudget: Double = 200_000_000
    var openRefreshSec: Double = 8
    var closedRefreshSec: Double = 120

    // Theme accents.
    var accentClaude = ConfigData.defaultClaudeAccent   // Anthropic clay
    var accentCodex  = ConfigData.defaultCodexAccent    // purple

    // Notch geometry + shape (NotchDrop-style: concave top flare + rounded bottom).
    var sideZone: Double = 48
    var openWidth: Double = 680
    var openHeight: Double = ConfigData.defaultOpenHeight
    var expandWidth: Double = 540        // hover HUD bar (horizontal expand)
    var expandHeight: Double = 80
    var pillBottomRadius: Double = 10    // collapsed pill, convex bottom
    var panelBottomRadius: Double = 24   // expanded panel, convex bottom
    var topCornerRadius: Double = 22     // concave top "flare" into the menu bar (open state)

    func provider(_ k: ProviderKind) -> ProviderConfig {
        switch k { case .claude: return claude; case .codex: return codex }
    }
}

extension ConfigData {
    /// Tolerant decoding: every field falls back to its default if missing or mis-typed, so adding
    /// or renaming a setting never wipes the rest of the user's config (forward/backward compatible).
    init(from decoder: Decoder) throws {
        let c = try? decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T {
            (try? c?.decode(T.self, forKey: k)) ?? fallback
        }
        let d = ConfigData()
        providerOrder        = v(.providerOrder, d.providerOrder)
        claude               = v(.claude, d.claude)
        codex                = v(.codex, d.codex)
        filesTabEnabled      = v(.filesTabEnabled, d.filesTabEnabled)
        automations          = v(.automations, d.automations)
        claudeFiveHourBudget = v(.claudeFiveHourBudget, d.claudeFiveHourBudget)
        claudeWeeklyBudget   = v(.claudeWeeklyBudget, d.claudeWeeklyBudget)
        openRefreshSec       = v(.openRefreshSec, d.openRefreshSec)
        closedRefreshSec     = v(.closedRefreshSec, d.closedRefreshSec)
        accentClaude         = v(.accentClaude, d.accentClaude)
        accentCodex          = v(.accentCodex, d.accentCodex)
        sideZone             = v(.sideZone, d.sideZone)
        openWidth            = v(.openWidth, d.openWidth)
        openHeight           = v(.openHeight, d.openHeight)
        expandWidth          = v(.expandWidth, d.expandWidth)
        expandHeight         = v(.expandHeight, d.expandHeight)
        pillBottomRadius     = v(.pillBottomRadius, d.pillBottomRadius)
        panelBottomRadius    = v(.panelBottomRadius, d.panelBottomRadius)
        topCornerRadius      = v(.topCornerRadius, d.topCornerRadius)
    }
}

/// Allowed ranges for the user-tunable 刘海 geometry (the settings sliders). The panel window
/// always tracks `openWidth × openHeight`; the open/close animation is pure SwiftUI (no
/// window-frame animation), so resizing the window only happens when these change.
enum ConfigBounds {
    static let minOpenWidth: Double = 380, maxOpenWidth: Double = 860
    static let minOpenHeight: Double = 300, maxOpenHeight: Double = 600
    static let minSideZone: Double = 24, maxSideZone: Double = 120
}

/// Central app configuration: the single source of truth the user edits in the 设置 tab.
/// Persists to UserDefaults as JSON and mirrors budgets/overrides into the flat keys that
/// the background scanners read (they can't touch this @MainActor object off-thread).
@MainActor
final class AppConfig: ObservableObject {

    @Published var data: ConfigData { didSet { if data != oldValue { persist() } } }

    private let storeKey = "notchpilot.config.v1"

    init() {
        var migrated = false
        if let raw = UserDefaults.standard.data(forKey: storeKey),
           let decoded = try? JSONDecoder().decode(ConfigData.self, from: raw) {
            var loaded = decoded
            // Carry users on the old default palette/height to the compact four-ring design.
            // Custom color/height choices are preserved.
            if loaded.accentCodex.isClose(to: ConfigData.legacyCodexAccent) {
                loaded.accentCodex = ConfigData.defaultCodexAccent
                migrated = true
            }
            if abs(loaded.openHeight - ConfigData.legacyOpenHeight) < 0.5 {
                loaded.openHeight = ConfigData.defaultOpenHeight
                migrated = true
            }
            data = loaded
        } else {
            data = ConfigData()
        }
        if migrated {
            persist()
        } else {
            syncFlatKeys()   // didSet doesn't fire from init; mirror once on load
        }
    }

    private func persist() {
        if let raw = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(raw, forKey: storeKey)
        }
        syncFlatKeys()
    }

    /// Mirror values that off-main code reads via thread-safe UserDefaults.
    private func syncFlatKeys() {
        let d = UserDefaults.standard
        d.set(data.claudeFiveHourBudget, forKey: "claudeFiveHourWeighted")
        d.set(data.claudeWeeklyBudget, forKey: "claudeWeeklyWeighted")
        d.set(data.claude.contextWindowOverride, forKey: "claudeContextWindowOverride")
    }

    // MARK: Derived convenience

    var sideZone: CGFloat { CGFloat(data.sideZone) }
    var openSize: CGSize { CGSize(width: data.openWidth, height: data.openHeight) }
    var expandSize: CGSize { CGSize(width: data.expandWidth, height: data.expandHeight) }

    var enabledProviders: [ProviderKind] {
        data.providerOrder.filter { data.provider($0).enabled }
    }

    var enabledTabs: [PanelTab] {
        var tabs: [PanelTab] = [.dashboard, .sessions]
        if data.filesTabEnabled { tabs.append(.files) }
        tabs.append(.settings)
        return tabs
    }

    func accent(_ k: ProviderKind) -> Color {
        switch k { case .claude: return data.accentClaude.color; case .codex: return data.accentCodex.color }
    }

    // NotchDrop-style shapes for each state (concave top flare + convex rounded bottom).
    // The collapsed pill uses a small fixed top flare; the open panel uses the configurable one.
    var closedShape: NotchShape {
        NotchShape(topCornerRadius: 8, bottomCornerRadius: CGFloat(data.pillBottomRadius))
    }
    var expandShape: NotchShape {
        NotchShape(topCornerRadius: 14, bottomCornerRadius: 18)
    }
    var openShape: NotchShape {
        NotchShape(topCornerRadius: CGFloat(data.topCornerRadius), bottomCornerRadius: CGFloat(data.panelBottomRadius))
    }
}
