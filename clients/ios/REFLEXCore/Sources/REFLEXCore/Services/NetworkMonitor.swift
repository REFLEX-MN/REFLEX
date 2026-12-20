import Foundation
import Network

@Observable
public class NetworkMonitor {
    public static let shared = NetworkMonitor()

    public var isConnected = true
    public var connectionType: NWInterface.InterfaceType?
    private var hasReceivedInitialStatus = false

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.reflex.networkmonitor")

    private init() {
        startMonitoring()
    }

    public func startMonitoring() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                // Only update isConnected after first real status check
                // This prevents brief false "offline" states during initialization
                self?.hasReceivedInitialStatus = true
                self?.isConnected = path.status == .satisfied
                self?.connectionType = self?.getConnectionType(path)
            }
        }
        monitor.start(queue: queue)
    }

    public func stopMonitoring() {
        monitor.cancel()
    }

    private func getConnectionType(_ path: NWPath) -> NWInterface.InterfaceType? {
        if path.usesInterfaceType(.wifi) {
            return .wifi
        } else if path.usesInterfaceType(.cellular) {
            return .cellular
        } else if path.usesInterfaceType(.wiredEthernet) {
            return .wiredEthernet
        }
        return nil
    }

    public var connectionDescription: String {
        guard isConnected else { return "Офлайн" }
        switch connectionType {
        case .wifi:
            return "Wi-Fi"
        case .cellular:
            return "Мобайл дата"
        case .wiredEthernet:
            return "Ethernet"
        default:
            return "Холбогдсон"
        }
    }
}
