import SwiftUI

/// Dashboard right-column **快捷动作 / Automations**. A grid of one-tap automation buttons; "＋ 新建"
/// opens a glass chat where you describe an automation to Claude or Codex CLI, refine the generated script
/// over multiple turns, and save it as a button. All conversation/composing state lives in the
/// injected `AutomationCenter`, so switching tabs or collapsing the panel never loses your chat.
struct AutomationsView: View {
    @EnvironmentObject var config: AppConfig
    @EnvironmentObject var center: AutomationCenter

    @State private var saveError: String?
    @State private var toast: (ok: Bool, text: String)?
    @State private var toastSeq = 0
    @State private var runningID: UUID?

    private var automations: [AutomationButton] { config.data.automations }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Theme.surface.opacity(0.92))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.white.opacity(0.09), lineWidth: 1))

            if center.composing { chatView } else { gridView }

            if let toast { toastView(toast).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.snappy(duration: 0.26), value: center.composing)
    }

    // MARK: Grid

    private var gridView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(L("auto.title"), systemImage: "bolt.fill")
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(.white.opacity(0.9))
                Spacer()
                if !automations.isEmpty {
                    Text("\(automations.count)").font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.quiet)
                }
            }
            if !center.hasAvailableGenerator { cliMissingBanner }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                    ForEach(automations) { cell($0) }
                    newCell
                }
            }
            .scrollIndicators(.never)
        }
        .padding(12)
    }

    private func cell(_ a: AutomationButton) -> some View {
        Button { run(a) } label: {
            VStack(spacing: 8) {
                ZStack {
                    if runningID == a.id { ProgressView().controlSize(.small) }
                    else {
                        Image(systemName: a.icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.claude)
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.claude.opacity(0.14)))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.claude.opacity(0.22), lineWidth: 1))
                    }
                }.frame(height: 30)
                Text(a.name).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity).frame(height: 72)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.surfaceRaised))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain).help(a.summary)
        .contextMenu { Button(L("common.delete"), systemImage: "trash", role: .destructive) { config.data.automations.removeAll { $0.id == a.id } } }
    }

    private var newCell: some View {
        let ready = center.hasAvailableGenerator
        return Button {
            if ready { center.startNew(); saveError = nil }
            else { flash(ok: false, text: L("auto.cli_needed")) }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: ready ? "plus" : "exclamationmark.triangle")
                    .font(.system(size: 16, weight: .bold)).foregroundStyle(.white.opacity(ready ? 0.6 : 0.35))
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.05)))
                Text(ready ? L("auto.new") : L("auto.cli_badge")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(ready ? 0.7 : 0.4))
            }
            .frame(maxWidth: .infinity).frame(height: 72)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(Color.white.opacity(0.22)))
        }.buttonStyle(.plain)
    }

    private var cliMissingBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(.orange)
            Text(L("auto.cli_banner"))
                .font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.orange.opacity(0.12)))
    }

    // MARK: Chat

    private var chatView: some View {
        VStack(spacing: 8) {
            HStack {
                Button { center.closeChat() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.65))
                }.buttonStyle(.plain)
                Label(L("auto.new_title"), systemImage: "sparkles").font(.system(size: 12, weight: .bold)).foregroundStyle(.white.opacity(0.9))
                Spacer()
                generatorPicker
                if !center.messages.isEmpty {
                    Button { center.startNew() } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                    }.buttonStyle(.plain).help(L("auto.restart_help"))
                }
            }

            transcript
            if let se = saveError {
                Text("⛔️ \(se)").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            inputBar
        }
        .padding(12)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if center.messages.isEmpty {
                        Text(L("auto.intro", center.generator.title))
                            .font(.system(size: 10)).foregroundStyle(Theme.quiet)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(center.messages) { bubble($0) }
                    Color.clear.frame(height: 1).id("bottom")
                }
            }
            .scrollIndicators(.never)
            .onChange(of: center.messages.last?.text) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: center.messages.count) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var generatorPicker: some View {
        HStack(spacing: 2) {
            ForEach(AutomationCenter.Generator.allCases, id: \.self) { generator in
                let selected = center.generator == generator
                let tint = generatorTint(generator)
                Button { center.selectGenerator(generator) } label: {
                    HStack(spacing: 4) {
                        Circle().fill(tint).frame(width: 5, height: 5)
                        Text(generator.title)
                            .font(.system(size: 9, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selected ? Color.white : Theme.muted)
                    .padding(.horizontal, 6)
                    .frame(height: 19)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(selected ? tint.opacity(0.18) : .clear))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(selected ? tint.opacity(0.34) : .clear, lineWidth: 0.5))
                    .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!generator.isInstalled || center.phase == .generating)
                .opacity(generator.isInstalled ? 1 : 0.32)
                .help("\(generator.title) CLI")
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .stroke(Color.white.opacity(0.08), lineWidth: 0.5))
    }

    private func generatorTint(_ generator: AutomationCenter.Generator) -> Color {
        generator == .claude ? Theme.claude : Theme.codex
    }

    private var generatorAccent: Color { generatorTint(center.generator) }

    @ViewBuilder private func bubble(_ m: AutomationCenter.Message) -> some View {
        if m.role == .user {
            HStack {
                Spacer(minLength: 28)
                Text(m.text).font(.system(size: 10.5)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 9).fill(generatorAccent.opacity(0.85)))
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if m.generating && m.text.isEmpty {
                    TypingDots()
                } else {
                    Text(m.text).font(.system(size: 10.5))
                        .foregroundStyle(m.failed ? .orange : .white.opacity(0.9))
                        .textSelection(.enabled)
                }
                if let d = m.draft { draftCard(d) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 9).fill(Theme.surfaceRaised.opacity(0.8)))
        }
    }

    private func draftCard(_ d: AutomationDraft) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: d.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(generatorAccent)
                Text(d.name).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                Text(d.runner.rawValue).font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(Capsule().fill(Color.white.opacity(0.12))).foregroundStyle(.white.opacity(0.7))
                Spacer()
            }
            ScrollView {
                Text(d.script).font(.system(size: 9, design: .monospaced)).foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
            .frame(maxHeight: 84).padding(7)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.4)))
            Button { save(d) } label: {
                Label(L("auto.save_button"), systemImage: "tray.and.arrow.down.fill").font(.system(size: 10, weight: .semibold))
            }.buttonStyle(.borderedProminent).controlSize(.small).tint(generatorAccent)
        }
        .padding(8).background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.25)))
    }

    private var inputBar: some View {
        HStack(spacing: 6) {
            TextField(center.messages.isEmpty ? L("auto.input_placeholder") : L("auto.input_refine"), text: $center.intent, axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 11)).lineLimit(1...3)
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                .onSubmit { center.send() }
                .disabled(center.phase == .generating)
            Button { center.phase == .generating ? center.cancel() : center.send() } label: {
                Image(systemName: center.phase == .generating ? "stop.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 19)).foregroundStyle(center.phase == .generating ? .orange : generatorAccent)
            }
            .buttonStyle(.plain)
            .disabled(center.phase != .generating && center.intent.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    // MARK: Actions

    private func save(_ d: AutomationDraft) {
        if NotchAutomation.isDangerous(d.script) {
            saveError = L("auto.dangerous")
            return
        }
        config.data.automations.append(d.asButton())
        saveError = nil
        center.clearAfterSave()
        flash(ok: true, text: L("auto.saved", d.name))
    }

    private func run(_ a: AutomationButton) {
        guard runningID == nil else { return }
        runningID = a.id
        AutomationRunner.run(a) { result in
            runningID = nil
            if result.exitCode == 0 { flash(ok: true, text: L("auto.ran", a.name)) }
            else { flash(ok: false, text: "✗ " + (result.output.split(separator: "\n").last.map(String.init) ?? L("auto.exit_code", Int(result.exitCode)))) }
        }
    }

    private func flash(ok: Bool, text: String) {
        toastSeq += 1; let seq = toastSeq
        withAnimation { toast = (ok, text) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { withAnimation { if toastSeq == seq { toast = nil } } }
    }

    private func toastView(_ t: (ok: Bool, text: String)) -> some View {
        VStack {
            Spacer()
            Text(t.text).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(t.ok ? Color.green.opacity(0.85) : Color.red.opacity(0.85)))
                .padding(.bottom, 10)
        }
    }
}

/// Animated "…" while the assistant is thinking before any text streams in.
private struct TypingDots: View {
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 0.22)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(Color.white.opacity(Self.dot(t, i))).frame(width: 4, height: 4)
                }
                Text(L("auto.thinking")).font(.system(size: 9)).foregroundStyle(Theme.quiet).padding(.leading, 2)
            }
        }
    }
    private static func dot(_ t: Double, _ i: Int) -> Double {
        let s = sin(t * 4 + Double(i) * 0.9)
        return 0.4 + 0.4 * (0.5 + 0.5 * s)
    }
}
