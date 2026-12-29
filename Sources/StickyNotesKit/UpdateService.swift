import AppKit
// Local build. Never let an upstream update overwrite the localized application.
@MainActor final class UpdateService: NSObject {
    init(bundle: Bundle = .main, settings: Settings) { super.init() }
    let isAvailable = false
    @objc func checkForUpdates(_ sender: Any?) {}
}
