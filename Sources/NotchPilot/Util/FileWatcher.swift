import Foundation

/// DispatchSource vnode watcher with delete/rename re-arm. Works on both files
/// (watch .write/.extend for content) and directories (watch for entry changes).
/// `onChange` is always delivered on the main queue, debounced by the caller's cadence.
final class FileWatcher {

    private let url: URL
    private let onChange: () -> Void
    private let queue = DispatchQueue(label: "com.personal.notchpilot.filewatcher")
    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1

    init(url: URL, onChange: @escaping () -> Void) {
        self.url = url
        self.onChange = onChange
        arm()
    }

    deinit { disarm() }

    private func arm() {
        fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .delete, .rename, .link],
            queue: queue)
        s.setEventHandler { [weak self] in
            guard let self, let src = self.source else { return }
            let flags = src.data
            if flags.contains(.delete) || flags.contains(.rename) {
                // The file was atomically replaced (common for JSON writes) — re-arm on the new inode.
                self.reArm()
            }
            DispatchQueue.main.async { self.onChange() }
        }
        s.setCancelHandler { [weak self] in
            if let fd = self?.fd, fd >= 0 { close(fd) }
            self?.fd = -1
        }
        source = s
        s.resume()
    }

    private func reArm() {
        source?.cancel()
        source = nil
        queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.arm() }
    }

    func disarm() {
        source?.cancel()
        source = nil
    }
}
