import SwiftUI

/// Expanded-panel content. Flanking the physical notch: time/weather on one side, the tab switcher
/// on the other. The active page sits directly below the notch, padded.
struct OpenPanelView: View {
    @EnvironmentObject var config: AppConfig
    @EnvironmentObject var metrics: NotchMetrics
    @AppStorage("panelTab") private var tabRaw = PanelTab.dashboard.rawValue

    private var tabs: [PanelTab] { config.enabledTabs }
    private var tab: PanelTab {
        let t = PanelTab(rawValue: tabRaw) ?? .dashboard
        return tabs.contains(t) ? t : .dashboard
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Beside the physical notch: time/weather (left) · notch gap · tab switcher (right).
            HStack(alignment: .top, spacing: 0) {
                ClockHeaderView(alignment: .leading)
                    .offset(x: 30, y: 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: metrics.notchWidth + 22)
                SegmentedTabs(selection: Binding(get: { tab.rawValue }, set: { tabRaw = $0 }), tabs: tabs)
                    // Enlarge anchored bottom-right (right & bottom edges fixed): grows ~+12pt left, +5pt up.
                    .scaleEffect(x: 0.64, y: 0.71, anchor: .bottomTrailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .offset(x: -20, y: -10)   // nudge left, and up 10pt
            }
            .padding(.horizontal, 22)
            .padding(.top, 6)

            // Active page — directly below the physical notch.
            Group {
                switch tab {
                case .dashboard: DashboardView()
                case .sessions:  SessionControlCenter()
                case .files:     FileShelfView()
                case .settings:  SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, metrics.notchHeight + 16)
            .padding(.horizontal, 30)
            .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
