import SwiftUI

enum PanelTab: String, CaseIterable {
    case dashboard, sessions, files, settings
    var title: String {
        switch self {
        case .dashboard: return L("tab.dashboard")
        case .sessions: return L("tab.sessions")
        case .files: return L("tab.files")
        case .settings: return L("tab.settings")
        }
    }
    var icon: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.50percent"
        case .sessions: return "bubble.left.and.bubble.right.fill"
        case .files: return "tray.full"
        case .settings: return "slider.horizontal.3"
        }
    }
}

/// Dark pill segmented control bound to the AppStorage raw value. Only renders the tabs
/// passed in `tabs` (the user can hide 文件 in settings).
struct SegmentedTabs: View {
    @Binding var selection: String
    var tabs: [PanelTab] = PanelTab.allCases

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.self) { tab in
                let active = selection == tab.rawValue
                let lead: CGFloat = (active ? 10 : 6) + 4   // +4pt on the left only
                let trail: CGFloat = active ? 10 : 6
                let minW: CGFloat = active ? 60 : 40
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = tab.rawValue }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tab.icon).font(.system(size: 11, weight: .semibold))
                        if active {
                            Text(tab.title).font(.system(size: 11, weight: .medium)).lineLimit(1).fixedSize()
                        }
                    }
                    .frame(minWidth: minW, minHeight: 26)
                    // Grow each button 4pt to the LEFT only — right & bottom edges stay put
                    // (the control is anchored bottom-trailing in OpenPanelView).
                    .padding(.leading, lead)
                    .padding(.trailing, trail)
                    .padding(.vertical, 6)
                    .foregroundStyle(active ? .white : Theme.muted)
                    .background(
                        Capsule().fill(active ? Color.white.opacity(0.12) : .clear)
                    )
                    .contentShape(Capsule())   // whole padded area is tappable, not just the glyph
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.045)))
        .overlay(Capsule().stroke(Color.white.opacity(0.07), lineWidth: 0.5))
    }
}
