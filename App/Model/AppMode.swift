import Foundation

/// Launch modes used by the CI screenshot run (`-PulseScreenshots YES -PulseScreen <name>`).
enum AppMode {
    /// Simulator screenshots: demo data, no Bluetooth, no permission prompts, no onboarding.
    static let screenshots = ProcessInfo.processInfo.arguments.contains("-PulseScreenshots")

    /// Store build (`APPSTORE` compilation condition, set by the CI «tienda» build): no hidden developer tools.
    #if APPSTORE
    static let storeBuild = true
    #else
    static let storeBuild = false
    #endif

    /// Trial mode: sample data in a database of its own (`Pulso-demo.sqlite`), for App Review or anyone without a
    /// strap. Set only on the main thread; the strap reads it to stay idle. Never saved: a relaunch opens the real data.
    static var demoSession = false

    /// Screen to open on launch in screenshot mode.
    static var screen: String? { UserDefaults.standard.string(forKey: "PulseScreen") }

    /// File written when the demo data is ready (the CI script waits for it).
    static var readyFlagURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("screenshots-ready")
    }
}
