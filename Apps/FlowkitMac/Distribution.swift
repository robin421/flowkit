import Foundation

/// Which build this is. The Mac App Store build runs in the App Sandbox, so it cannot change the
/// system proxy, run `security`/`networksetup`, or host the MCP helper; those features fall back to
/// guided manual steps there. The DMG build keeps every feature.
enum Distribution {
    #if APP_STORE
    static let isAppStore = true
    #else
    static let isAppStore = false
    #endif

    /// System Settings → Network (macOS 13+).
    static let networkSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension")!
}
