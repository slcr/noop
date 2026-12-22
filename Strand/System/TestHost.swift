import CoreBluetooth
import Foundation

/// Whether this process only hosts the unit tests. Tests must not open a window, ask for Bluetooth or start the
/// app's own background work.
enum TestHost {
    static let isActive = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// The app's Bluetooth central, or nil under tests: creating one makes macOS ask for permission.
    static func central(delegate: CBCentralManagerDelegate, queue: DispatchQueue?,
                        options: [String: Any]? = nil) -> CBCentralManager? {
        isActive ? nil : CBCentralManager(delegate: delegate, queue: queue, options: options)
    }
}
