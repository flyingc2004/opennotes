import AppKit
import Sparkle

/// OpenNotes has its own key, bundle ID and stable release channel. Do not
/// contact the network in tests or unbundled SwiftPM executables.
@MainActor final class UpdateService: NSObject, NSMenuItemValidation, SPUUpdaterDelegate {
    nonisolated static let feed = "https://github.com/flyingc2004/opennotes/releases/latest/download/appcast.xml"
    nonisolated static func configured(_ info: [String: Any]) -> Bool {
        guard info["CFBundleIdentifier"] as? String == "local.stickynotescn.desktop",
              info["SUFeedURL"] as? String == feed,
              let key = info["SUPublicEDKey"] as? String, Data(base64Encoded: key)?.count == 32,
              info["SURequireSignedFeed"] as? Bool == true,
              info["SURequireFeedBundleIdentifier"] as? Bool == true,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true else { return false }
        return true
    }

    nonisolated static func trustedAsset(_ url: URL?, version: String) -> Bool {
        guard version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil else { return false }
        let base = "https://github.com/flyingc2004/opennotes/releases/download/v" + version
        return url?.absoluteString == base + "/OpenNotes-" + version + ".zip"
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem, updateCheck: SPUUpdateCheck) throws {
        guard item.signingValidationStatus == .succeeded,
              Self.trustedAsset(item.fileURL, version: item.displayVersionString) else {
            throw NSError(domain: "OpenNotes", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "更新来源或签名不匹配，已停止更新。"])
        }
    }

    private var controller: SPUStandardUpdaterController?
    private var windows: UpdateWindowRaiser?
    var isAvailable: Bool { controller != nil }
    var automatic: Bool { controller?.updater.automaticallyChecksForUpdates == true }

    func start() {
        guard controller == nil, Self.configured(Bundle.main.infoDictionary ?? [:]) else { return }
        let candidate = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        do {
            try candidate.updater.start()
            controller = candidate
            windows = UpdateWindowRaiser()
        } catch {
            NSLog("无法启动便签更新服务 %@", error.localizedDescription)
        }
    }

    @objc func checkForUpdates(_ sender: Any?) {
        guard let controller, controller.updater.canCheckForUpdates else { return }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(sender)
        windows?.adoptOpenWindows()
    }

    @objc func toggleAutomatic(_ sender: Any?) {
        controller?.updater.automaticallyChecksForUpdates = !automatic
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleAutomatic(_:)) {
            item.state = automatic ? .on : .off
            return isAvailable
        }
        return controller?.updater.canCheckForUpdates == true
    }
}

/// Check only the signed appcast. No editor, permissions or installation.
@MainActor public final class UpdateFeedCheck: NSObject, SPUUpdaterDelegate {
    private var controller: SPUStandardUpdaterController?
    public func run() -> Never {
        guard UpdateService.configured(Bundle.main.infoDictionary ?? [:]) else { exit(2) }
        let candidate = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        controller = candidate
        do {
            try candidate.updater.start()
            candidate.updater.checkForUpdateInformation()
        } catch {
            print("Sparkle:", error.localizedDescription)
            exit(3)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { print("Sparkle timeout"); exit(4) }
        NSApp.run()
        exit(5)
    }

    public func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        guard appcast.signingValidationStatus == .succeeded,
              let first = appcast.items.first, first.signingValidationStatus == .succeeded,
              UpdateService.trustedAsset(first.fileURL, version: first.displayVersionString) else { exit(6) }
        print("Sparkle verified:", first.displayVersionString, first.versionString)
        exit(0)
    }

    public func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        print("Sparkle:", error.localizedDescription)
        exit(7)
    }
}
