import Foundation

struct CaptureGuidancePreference {
    static let storageKey = "captureGuidanceHidden"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var shouldShowGuidance: Bool {
        !defaults.bool(forKey: Self.storageKey)
    }

    func hideGuidance() {
        defaults.set(true, forKey: Self.storageKey)
    }
}
