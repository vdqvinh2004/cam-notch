import CoreBluetooth
import IOBluetooth
import Observation
import CamNotchCore
import MediaBridge

@MainActor @Observable
final class ConnectivityProvider: NSObject, CBCentralManagerDelegate {
    private(set) var requested = false
    private(set) var devices: [ConnectedPeripheral] = []
    private(set) var status = tr("Monitoring is off.")
    var noticesEnabled = true
    private(set) var restoresOnLaunch: Bool
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored var changed: (([ConnectivityChange]) -> Void)?
    @ObservationIgnored var sampled: (([ConnectedPeripheral]) -> Void)?
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var connectNotification: IOBluetoothUserNotification?
    @ObservationIgnored private var disconnectNotifications: [IOBluetoothUserNotification] = []
    @ObservationIgnored private var changes = ConnectivityChanges()
    /// Connected devices already asked for their service records, so each connection is asked once.
    @ObservationIgnored private var queried: Set<String> = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        restoresOnLaunch = defaults.bool(forKey: "connectivity.monitoring.enabled")
        super.init()
    }

    /// Explicit user action; creating the manager can request Bluetooth permission.
    func start() {
        restoresOnLaunch = true
        defaults.set(true, forKey: "connectivity.monitoring.enabled")
        begin()
    }

    func restoreIfAuthorized() {
        guard restoresOnLaunch else { return }
        guard CBCentralManager.authorization == .allowedAlways else {
            status = tr("Monitoring preference saved. Enable to review Bluetooth access; no permission is requested automatically.")
            return
        }
        begin()
    }

    func disable() {
        restoresOnLaunch = false
        defaults.set(false, forKey: "connectivity.monitoring.enabled")
        stop()
    }

    private func begin() {
        guard !requested else { return }
        requested = true
        status = tr("Waiting for Bluetooth authorization and power state.")
        central = CBCentralManager(delegate: self, queue: .main,
                                  options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state.rawValue
        let identity = ObjectIdentifier(central)
        Task { @MainActor [weak self] in
            guard let self, let current = self.central, ObjectIdentifier(current) == identity else { return }
            self.update(state: state)
        }
    }

    private func update(state: Int) {
        guard requested else { return }
        polling?.cancel()
        polling = nil
        unregisterNotifications()
        devices = []
        changes.reset()
        switch CBManagerState(rawValue: state) {
        case .poweredOn:
            guard CBCentralManager.authorization == .allowedAlways else {
                status = tr("Bluetooth access is unavailable. Check System Settings → Privacy & Security → Bluetooth.")
                return
            }
            status = tr("Monitoring paired Bluetooth devices. Battery values may be cached or unavailable.")
            refresh()
            // Connections and disconnections are notified; only battery levels, which change slowly, are polled.
            connectNotification = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(bluetoothConnected(_:device:)))
            polling = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                    guard !Task.isCancelled else { return }
                    self?.refresh()
                }
            }
        case .poweredOff: status = tr("Bluetooth is off. No device state is assumed.")
        case .unauthorized: status = tr("Bluetooth access was denied. Enable it in System Settings to monitor devices.")
        case .unsupported: status = tr("Bluetooth monitoring is unsupported on this Mac.")
        default: status = tr("Bluetooth is not ready.")
        }
    }

    /// IOBluetooth calls these on the queue that saw the event: the main one for the devices already connected when
    /// registering, CoreBluetooth's own for a later connection or disconnection. Running there failed the main actor's
    /// isolation check and stopped the app (two crashes on 2026-12-14), so both hand the event to the main queue.
    @objc nonisolated private func bluetoothConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        nonisolated(unsafe) let device = device // used only on the main queue from here
        DispatchQueue.main.async { MainActor.assumeIsolated { self.connected(device) } }
    }
    @objc nonisolated private func bluetoothDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        nonisolated(unsafe) let note = note
        DispatchQueue.main.async { MainActor.assumeIsolated { self.disconnected(note) } }
    }
    private func connected(_ device: IOBluetoothDevice) {
        guard requested else { return } // monitoring stopped before this event arrived
        if let disconnect = device.register(forDisconnectNotification: self, selector: #selector(bluetoothDisconnected(_:device:))) {
            disconnectNotifications.append(disconnect)
        }
        refreshAfterChange()
    }
    private func disconnected(_ note: IOBluetoothUserNotification) {
        note.unregister()
        disconnectNotifications.removeAll { $0 === note }
        refreshAfterChange()
    }
    /// A change is announced once it has held for a second, so one sample is not enough: the next would be the minute's
    /// poll, too late to count as the same change. After 1.2 s it is announced; a device reports its battery seconds later.
    private func refreshAfterChange() {
        refresh()
        Task { [weak self] in
            for delay in [1.2, 1.8, 3.0] {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                self?.refresh()
            }
        }
    }
    private func unregisterNotifications() {
        connectNotification?.unregister(); connectNotification = nil
        disconnectNotifications.forEach { $0.unregister() }; disconnectNotifications = []
    }

    private func refresh() {
        guard requested, central?.state == .poweredOn,
              CBCentralManager.authorization == .allowedAlways else {
            devices = []
            changes.reset()
            status = tr("Bluetooth state or authorization is unavailable. No device state is assumed.")
            return
        }
        // No inquiry, scan, connection, pairing or route selection; only a connected device missing its service records is
        // asked for them. IDs/names remain memory-only.
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let connected = paired.prefix(64).compactMap { device -> ConnectedPeripheral? in
            guard device.isConnected(), let address = device.addressString else { return nil }
            let raw = CNReadBluetoothBattery(device)
            let battery = PeripheralBattery(values: raw.mapValues(\.intValue))
            return ConnectedPeripheral(id: address, name: device.name ?? tr("Bluetooth device"), battery: battery,
                                       appearance: PeripheralAppearance(majorClass: device.deviceClassMajor,
                                                                        minorClass: device.deviceClassMinor),
                                       appleProductID: appleProductID(of: device, address: address))
        }
        queried.formIntersection(connected.map(\.id)) // a reconnected device is asked again
        devices = Dictionary(connected.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest }).values
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        sampled?(devices)
        let events = changes.observe(devices, at: Date())
        if noticesEnabled && !events.isEmpty { changed?(events) }
    }

    /// Apple's product ID from the Bluetooth Device ID record (SDP service 0x1200): vendor ID source 1 is the Bluetooth SIG
    /// list, where Apple is 0x004C. A device connected without cached records is asked once; a later refresh reads them.
    private func appleProductID(of device: IOBluetoothDevice, address: String) -> Int? {
        let deviceID = IOBluetoothSDPUUID(uuid16: 0x1200)!
        guard let record = (device.services as? [IOBluetoothSDPServiceRecord])?.first(where: { $0.hasService(from: [deviceID]) }) else {
            if queried.insert(address).inserted { device.performSDPQuery(nil) }
            return nil
        }
        func value(_ attribute: BluetoothSDPServiceAttributeID) -> Int? { record.getAttributeDataElement(attribute)?.getNumberValue()?.intValue }
        guard value(0x0205) == 1, value(0x0201) == 0x004C else { return nil }
        return value(0x0202)
    }

    /// The connected device behind a Core Audio output, if monitoring sees it.
    func device(behind output: String) -> ConnectedPeripheral? { devices.first { $0.carries(outputUID: output) } }

    /// Whether a connection notice is still to come for this Bluetooth output: the device has just connected, or monitoring
    /// has not seen it yet (AirPods take the output a moment before IOBluetooth reports them connected).
    func announcesSoon(_ output: AudioOutput) -> Bool {
        guard output.bluetooth, requested, central?.state == .poweredOn, CBCentralManager.authorization == .allowedAlways else { return false }
        // CoreAudio's UID for a Bluetooth output starts with the device address; the name is the fallback.
        guard let device = device(behind: output.uid) ?? devices.first(where: { $0.name == output.name }) else { return true }
        return changes.arriving(device.id)
    }

    func stop() {
        requested = false
        polling?.cancel()
        polling = nil
        unregisterNotifications()
        central?.delegate = nil
        central = nil
        devices = []
        changes.reset()
        queried = []
        status = tr("Monitoring is off.")
        sampled?([])
    }

#if CAMNOTCH_QA
    /// QA builds only: shows these devices as if monitoring reported them, without Bluetooth access.
    func qaShow(_ devices: [ConnectedPeripheral]) {
        requested = true
        self.devices = devices
        status = tr("Monitoring paired Bluetooth devices. Battery values may be cached or unavailable.")
    }
#endif
}
