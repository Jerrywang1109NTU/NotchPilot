import SwiftUI

/// Main usage surface: compact provider panels. (Session launch/resume lives in the 会话 tab.)
struct DashboardView: View {
    @EnvironmentObject var config: AppConfig

    var body: some View {
        let providers = config.enabledProviders
        if providers.isEmpty {
            emptyState
        } else {
            UsageQuotaDashboardView(providers: providers)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text(L("dashboard.no_cards"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            Text(L("dashboard.enable_hint"))
                .font(.system(size: 10))
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.surface))
    }
}
