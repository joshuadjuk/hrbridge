import SwiftUI
import UIKit

@main
struct HRBridgeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let appState: String
        switch application.applicationState {
        case .active: appState = "active"
        case .inactive: appState = "inactive"
        case .background: appState = "background"
        @unknown default: appState = "unknown"
        }
        AppLog.shared.log("=== App start v\(version) (\(build)), state \(appState) ===")
        if let ids = launchOptions?[.bluetoothCentrals] as? [String] {
            AppLog.shared.log("Dihidupkan ulang oleh iOS untuk BLE: \(ids)")
        }
        if !Self.isRunningTests {
            // Harus dibuat di sini agar state restoration CoreBluetooth bekerja.
            HRBridgeManager.shared.start()
        }
        return true
    }

    func applicationWillTerminate(_ application: UIApplication) {
        AppLog.shared.log("App akan berhenti (willTerminate)")
        SampleStore.shared.flush()
    }
}
