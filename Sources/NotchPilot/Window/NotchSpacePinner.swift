import AppKit

/// Pins the notch panel across ALL Spaces so it does NOT slide during a Mission Control
/// three-finger Space swipe. The public API (`.canJoinAllSpaces` + a high window level) is
/// insufficient on macOS 26 — the window still composites inside the moving Space. The fix used by
/// shipping notch apps (TheBoredTeam/boring.notch) is a PRIVATE CoreGraphics/SkyLight technique:
/// create our own Space at the maximum absolute level and add the window to it. The WindowServer
/// renders that Space above and independently of the user's switchable Spaces, so the swipe can't
/// drag it.
///
/// Private symbols are bound via dlopen/dlsym and the calls are all-or-nothing: if anything is
/// unavailable it silently no-ops (the window just isn't pinned) instead of crashing. Symbols +
/// signatures were runtime-verified on macOS 26 (both connection fns return the same clean id;
/// CGSSpaceCreate/SetAbsoluteLevel/ShowSpaces/AddWindowsToSpaces all succeed).
enum NotchSpacePinner {

    private typealias CGSConnectionID = UInt
    private typealias CGSSpaceID = UInt64

    private typealias FConnection = @convention(c) () -> CGSConnectionID
    private typealias FSpaceCreate = @convention(c) (CGSConnectionID, Int, NSDictionary?) -> CGSSpaceID
    private typealias FSetLevel = @convention(c) (CGSConnectionID, CGSSpaceID, Int) -> Void
    private typealias FShow = @convention(c) (CGSConnectionID, NSArray) -> Void
    private typealias FAddWindows = @convention(c) (CGSConnectionID, NSArray, NSArray) -> Void

    private static let api: (conn: FConnection, create: FSpaceCreate, setLevel: FSetLevel,
                             show: FShow, add: FAddWindows)? = {
        // CGS* symbols are re-exported from the SkyLight private framework.
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW)
        else { return nil }
        func sym<T>(_ name: String, _ t: T.Type) -> T? {
            guard let p = dlsym(h, name) else { return nil }
            return unsafeBitCast(p, to: T.self)
        }
        guard let conn = sym("_CGSDefaultConnection", FConnection.self),
              let create = sym("CGSSpaceCreate", FSpaceCreate.self),
              let setLevel = sym("CGSSpaceSetAbsoluteLevel", FSetLevel.self),
              let show = sym("CGSShowSpaces", FShow.self),
              let add = sym("CGSAddWindowsToSpaces", FAddWindows.self)
        else { return nil }
        return (conn, create, setLevel, show, add)
    }()

    /// Our private floating Space — created once for the whole process.
    private static let spaceID: CGSSpaceID? = {
        guard let api else { return nil }
        let cid = api.conn()
        // 2nd arg MUST be 1, else Finder draws desktop icons into our Space (boring.notch).
        let sid = api.create(cid, 0x1, nil)
        api.setLevel(cid, sid, Int(Int32.max))   // float above everything
        api.show(cid, [sid] as NSArray)
        return sid
    }()

    /// Add `window` to the floating Space. Call AFTER the window is on screen (windowNumber valid).
    /// Idempotent — re-adding the same window is harmless.
    static func pin(_ window: NSWindow) {
        if ProcessInfo.processInfo.environment["NOTCHPILOT_NOPIN"] == "1" { return }   // diagnostic kill-switch
        guard let api, let sid = spaceID, window.windowNumber != 0 else { return }
        api.add(api.conn(), [window.windowNumber] as NSArray, [sid] as NSArray)
    }
}
