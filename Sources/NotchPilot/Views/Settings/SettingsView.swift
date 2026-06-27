import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var config: AppConfig
    @EnvironmentObject var claude: ClaudeUsageStore
    @EnvironmentObject var codex: CodexUsageStore
    @EnvironmentObject var ui: UIState
    @EnvironmentObject var loc: LocalizationManager
    @State private var showRestoreConfirm = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    languageSection.id("language")
                    cardsSection.id("cards")
                    accountSection.id("account")
                    budgetSection.id("budget")
                    appearanceSection.id("appearance")
                    footer.id("footer")
                }
                .scrollTargetLayout()
                .padding(.trailing, 3)
            }
            .scrollPosition(id: $ui.settingsScrollAnchor, anchor: .top)
            .scrollIndicators(.visible)
            .onAppear {
                guard let anchor = ui.settingsScrollAnchor, anchor != "cards" else { return }
                DispatchQueue.main.async { proxy.scrollTo(anchor, anchor: .top) }
            }
        }
    }

    private var languageSection: some View {
        SettingsSection(L("settings.language"), systemImage: "globe") {
            Picker(L("settings.language"), selection: $loc.language) {
                ForEach(AppLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var cardsSection: some View {
        SettingsSection(L("settings.section_cards"), systemImage: "square.grid.2x2") {
            VStack(spacing: 7) {
                ForEach(config.data.providerOrder) { provider in
                    providerToggleRow(provider)
                }
                ThinDivider().padding(.vertical, 2)
                HStack(spacing: 8) {
                    smallToggle(L("tab.files"), isOn: $config.data.filesTabEnabled, tint: .white)
                    Spacer()
                }
            }
        }
    }

    private func providerToggleRow(_ provider: ProviderKind) -> some View {
        HStack(spacing: 8) {
            smallToggle(provider.title, isOn: providerEnabledBinding(provider), tint: config.accent(provider))
            Spacer()
            moveButton("chevron.up") { moveProvider(provider, up: true) }
                .disabled(config.data.providerOrder.first == provider)
            moveButton("chevron.down") { moveProvider(provider, up: false) }
                .disabled(config.data.providerOrder.last == provider)
        }
    }

    private var accountSection: some View {
        SettingsSection(L("settings.section_account"), systemImage: "person.badge.key") {
            VStack(spacing: 10) {
                ForEach(config.data.providerOrder) { provider in
                    accountBlock(provider)
                    if provider != config.data.providerOrder.last { ThinDivider() }
                }
            }
        }
    }

    private func accountBlock(_ provider: ProviderKind) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle().fill(config.accent(provider)).frame(width: 7, height: 7)
                Text(provider.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                accountControl(provider)
            }
            settingTextRow(L("settings.model"), text: providerModelBinding(provider), placeholder: L("settings.auto"))
            settingNumberRow(L("usage.context"), value: providerContextBinding(provider), suffix: L("settings.context_suffix_auto"))
        }
    }

    private var budgetSection: some View {
        SettingsSection(L("settings.section_budget"), systemImage: "gauge.with.needle") {
            sliderRow(title: "Claude Code 5h",
                      value: $config.data.claudeFiveHourBudget,
                      range: 1_000_000...60_000_000, step: 1_000_000,
                      caption: "\(Int(config.data.claudeFiveHourBudget / 1_000_000))M",
                      tint: config.accent(.claude))
            sliderRow(title: L("settings.claude_weekly"),
                      value: $config.data.claudeWeeklyBudget,
                      range: 20_000_000...1_000_000_000, step: 10_000_000,
                      caption: "\(Int(config.data.claudeWeeklyBudget / 1_000_000))M",
                      tint: config.accent(.claude))
            ThinDivider().padding(.vertical, 1)
            sliderRow(title: L("settings.expand_refresh"),
                      value: $config.data.openRefreshSec, range: 2...30, step: 1,
                      caption: "\(Int(config.data.openRefreshSec))s", tint: .white)
            sliderRow(title: L("settings.collapse_refresh"),
                      value: $config.data.closedRefreshSec, range: 30...600, step: 10,
                      caption: "\(Int(config.data.closedRefreshSec))s", tint: .white)
        }
    }

    private var appearanceSection: some View {
        SettingsSection(L("settings.section_appearance"), systemImage: "paintbrush") {
            HStack(spacing: 14) {
                ColorPicker("Claude Code", selection: accentBinding(\.accentClaude)).font(.system(size: 11))
                ColorPicker("Codex", selection: accentBinding(\.accentCodex)).font(.system(size: 11))
            }
            ThinDivider().padding(.vertical, 1)
            sliderRow(title: L("settings.sides"), value: $config.data.sideZone,
                      range: ConfigBounds.minSideZone...ConfigBounds.maxSideZone, step: 2,
                      caption: "\(Int(config.data.sideZone))pt", tint: .white)
            sliderRow(title: L("settings.top_corner"), value: $config.data.topCornerRadius,
                      range: 0...32, step: 1, caption: "\(Int(config.data.topCornerRadius))pt", tint: .white)
            sliderRow(title: L("settings.panel_radius"), value: $config.data.panelBottomRadius,
                      range: 8...40, step: 1, caption: "\(Int(config.data.panelBottomRadius))pt", tint: .white)
            sliderRow(title: L("settings.pill_radius"), value: $config.data.pillBottomRadius,
                      range: 2...20, step: 1, caption: "\(Int(config.data.pillBottomRadius))pt", tint: .white)
            sliderRow(title: L("settings.panel_width"), value: $config.data.openWidth,
                      range: ConfigBounds.minOpenWidth...ConfigBounds.maxOpenWidth, step: 10,
                      caption: "\(Int(config.data.openWidth))pt", tint: .white)
            sliderRow(title: L("settings.panel_height"), value: $config.data.openHeight,
                      range: ConfigBounds.minOpenHeight...ConfigBounds.maxOpenHeight, step: 10,
                      caption: "\(Int(config.data.openHeight))pt", tint: .white)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                claude.manualRefresh(); codex.manualRefresh()
            } label: {
                Label(L("settings.refresh_all"), systemImage: "arrow.clockwise")
            }
            Spacer()
            Button(role: .destructive) {
                showRestoreConfirm = true
            } label: {
                Label(L("settings.restore_defaults"), systemImage: "arrow.uturn.backward")
            }
            .confirmationDialog(L("settings.restore_defaults"), isPresented: $showRestoreConfirm, titleVisibility: .visible) {
                Button(L("settings.restore_defaults"), role: .destructive) { config.data = ConfigData() }
                Button(L("common.cancel"), role: .cancel) { }
            } message: {
                Text(L("settings.restore_confirm"))
            }
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.top, 2)
    }

    private func smallToggle(_ title: String, isOn: Binding<Bool>, tint: Color) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            HStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(isOn.wrappedValue ? tint.opacity(0.20) : Color.white.opacity(0.055))
                    if isOn.wrappedValue {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(tint == .white ? .white : tint)
                    }
                }
                .frame(width: 16, height: 16)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isOn.wrappedValue ? .white : Theme.muted)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }

    private func moveButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.plain)
    }

    private func accountControl(_ provider: ProviderKind) -> some View {
        let binding = providerAccountTypeBinding(provider)
        return HStack(spacing: 2) {
            accountButton(L("settings.subscription"), value: .subscription, binding: binding)
            accountButton("API", value: .apiKey, binding: binding)
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().stroke(Color.white.opacity(0.07), lineWidth: 0.5))
    }

    private func accountButton(_ title: String, value: AccountType, binding: Binding<AccountType>) -> some View {
        let active = binding.wrappedValue == value
        return Button { binding.wrappedValue = value } label: {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(active ? .white : Theme.muted)
                .frame(width: 42, height: 20)
                .background(Capsule().fill(active ? Color.white.opacity(0.14) : .clear))
        }
        .buttonStyle(.plain)
    }

    private func settingTextRow(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.muted)
                .frame(width: 44, alignment: .leading)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.055)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.07), lineWidth: 0.5))
        }
    }

    private func settingNumberRow(_ title: String, value: Binding<Int>, suffix: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.muted)
                .frame(width: 44, alignment: .leading)
            TextField("0", value: value, format: .number)
                .textFieldStyle(.plain)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .frame(width: 106, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.055)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.07), lineWidth: 0.5))
            Text(suffix)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Theme.quiet)
                .lineLimit(1)
        }
    }

    private func sliderRow(title: String, value: Binding<Double>,
                           range: ClosedRange<Double>, step: Double,
                           caption: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                Spacer()
                Text(caption)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(tint == .white ? Theme.muted : tint)
                    .lineLimit(1)
            }
            Slider(value: value, in: range, step: step).controlSize(.small)
        }
    }

    private func accentBinding(_ kp: WritableKeyPath<ConfigData, RGBA>) -> Binding<Color> {
        Binding(get: { config.data[keyPath: kp].color },
                set: { config.data[keyPath: kp] = RGBA($0) })
    }

    private func providerKeyPath(_ p: ProviderKind) -> WritableKeyPath<ConfigData, ProviderConfig> {
        switch p { case .claude: return \.claude; case .codex: return \.codex }
    }
    private func providerEnabledBinding(_ p: ProviderKind) -> Binding<Bool> {
        let kp = providerKeyPath(p)
        return Binding(get: { config.data[keyPath: kp].enabled },
                       set: { config.data[keyPath: kp].enabled = $0 })
    }
    private func providerAccountTypeBinding(_ p: ProviderKind) -> Binding<AccountType> {
        let kp = providerKeyPath(p)
        return Binding(get: { config.data[keyPath: kp].accountType },
                       set: { config.data[keyPath: kp].accountType = $0 })
    }
    private func providerModelBinding(_ p: ProviderKind) -> Binding<String> {
        let kp = providerKeyPath(p)
        return Binding(get: { config.data[keyPath: kp].modelOverride },
                       set: { config.data[keyPath: kp].modelOverride = $0 })
    }
    private func providerContextBinding(_ p: ProviderKind) -> Binding<Int> {
        let kp = providerKeyPath(p)
        return Binding(get: { config.data[keyPath: kp].contextWindowOverride },
                       set: { config.data[keyPath: kp].contextWindowOverride = $0 })
    }

    private func moveProvider(_ p: ProviderKind, up: Bool) {
        guard let index = config.data.providerOrder.firstIndex(of: p) else { return }
        let next = up ? index - 1 : index + 1
        guard config.data.providerOrder.indices.contains(next) else { return }
        config.data.providerOrder.swapAt(index, next)
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder var content: Content

    init(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Theme.card)
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.cardStroke, lineWidth: 1))
        )
    }
}
