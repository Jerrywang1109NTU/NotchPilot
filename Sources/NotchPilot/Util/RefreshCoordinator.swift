import Foundation
import Combine

/// Shared refresh timer. Ticks fast while the panel is open (snappy quota %) and slow
/// while closed (battery-friendly). Intervals come from `AppConfig`; file watchers still
/// deliver instant updates on writes.
@MainActor
final class RefreshCoordinator {

    private weak var claude: ClaudeUsageStore?
    private weak var codex: CodexUsageStore?
    private weak var media: MediaStore?
    private let config: AppConfig
    private var timer: Timer?
    private var isOpen = false
    private var cancellables = Set<AnyCancellable>()

    init(claude: ClaudeUsageStore, codex: CodexUsageStore, media: MediaStore, config: AppConfig) {
        self.claude = claude
        self.codex = codex
        self.media = media
        self.config = config
    }

    func start() {
        claude?.start()
        codex?.start()
        schedule()
        // Reschedule if the user changes refresh cadence in 设置. Use the values the publisher
        // emits (config.data isn't assigned yet when @Published fires, so re-reading would be stale).
        config.$data
            .map { (open: $0.openRefreshSec, closed: $0.closedRefreshSec) }
            .removeDuplicates { $0 == $1 }
            .dropFirst()
            .sink { [weak self] pair in
                guard let self else { return }
                self.reschedule(interval: self.isOpen ? pair.open : pair.closed)
            }
            .store(in: &cancellables)
    }

    func setOpen(_ open: Bool) {
        guard open != isOpen else { return }
        isOpen = open
        schedule()
        if open { tick() }   // immediate freshen when the user opens the panel
    }

    private func schedule() {
        reschedule(interval: isOpen ? config.data.openRefreshSec : config.data.closedRefreshSec)
    }

    private func reschedule(interval: Double) {
        timer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: max(1, interval), repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        claude?.refresh()
        codex?.refresh()
        media?.poll()
    }
}
