import Intents

/// macOS Focus (Concentration) status, for "Silent during a Focus". macOS only tells an app once you allowed it
/// (Settings › Privacy & Security › Focus): Bip asks only when you turn the option on, never by himself.
enum Focus {
    static var allowed: Bool { INFocusStatusCenter.default.authorizationStatus == .authorized }

    /// A Focus is on right now (false when Bip may not know).
    static var on: Bool { allowed && INFocusStatusCenter.default.focusStatus.isFocused == true }

    /// Asks macOS (its dialog, the first time); `done(true)` once allowed, on the main thread.
    static func ask(_ done: @escaping (Bool) -> Void) {
        let c = INFocusStatusCenter.default
        switch c.authorizationStatus {
        case .authorized: done(true)
        case .notDetermined:
            c.requestAuthorization { s in DispatchQueue.main.async { done(s == .authorized) } }
        default: done(false)
        }
    }
}
