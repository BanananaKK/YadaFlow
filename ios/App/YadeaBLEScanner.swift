import CoreBluetooth
import Foundation

/// Remembers one user-selected BLE peripheral for the instrument startup experiment.
final class YadeaBLEScanner: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    struct Device {
        let id: UUID
        let name: String
    }

    private static let deviceKey = "yadeaExperimentalBLEDevice"
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var target: Device?
    private var timeout: Timer?
    private var tryingCachedDevice = false
    private var scanOnly = false
    private(set) var devices: [Device] = []
    private(set) var scanning = false
    private(set) var status: String?
    var onChange: (() -> Void)?
    var onLog: ((String) -> Void)?
    var onConnect: (() -> Void)?

    var savedDevice: Device? {
        guard let saved = UserDefaults.standard.dictionary(forKey: Self.deviceKey),
              let idText = saved["id"] as? String, let id = UUID(uuidString: idText),
              let name = saved["name"] as? String else { return nil }
        return Device(id: id, name: name)
    }

    func scan() {
        resetConnection()
        devices.removeAll()
        scanning = true
        begin(CWL("正在扫描附近的低功耗蓝牙设备…"), seconds: 12)
    }

    func choose(_ device: Device) {
        resetConnection()
        devices.removeAll()
        target = device
        begin(CWL("正在连接 {1}…", [device.name]), seconds: 15)
    }

    func reconnect() {
        guard central == nil, let device = savedDevice else { return }
        choose(device)
    }

    func stopScan() {
        guard scanning else { return }
        stop()
    }

    func stop() {
        let wasActive = central != nil || !devices.isEmpty
        resetConnection()
        devices.removeAll()
        status = nil
        if wasActive { onChange?() }
    }

    func forget() {
        UserDefaults.standard.removeObject(forKey: Self.deviceKey)
        stop()
        onChange?()
    }

    private func begin(_ message: String, seconds: TimeInterval) {
        report(message)
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
        timeout = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self else { return }
            if self.scanAfterCachedConnectionFailure() { return }
            let message = self.scanning
                ? CWL("扫描结束。请选择仪表设备，或重新扫描。")
                : CWL("蓝牙连接超时。请确认所选仪表已通电并在附近。")
            self.resetConnection()
            self.report(message)
        }
    }

    private func resetConnection() {
        timeout?.invalidate()
        timeout = nil
        central?.stopScan()
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        central = nil
        peripheral = nil
        target = nil
        tryingCachedDevice = false
        scanOnly = false
        scanning = false
    }

    private func scanAfterCachedConnectionFailure() -> Bool {
        guard tryingCachedDevice, let device = target else { return false }
        resetConnection()
        target = device
        scanOnly = true
        begin("雅迪蓝牙直连未完成，正在扫描已保存的仪表", seconds: 15)
        return true
    }

    private func report(_ message: String) {
        status = message
        onLog?(message)
        onChange?()
    }

    private func connect(_ peripheral: CBPeripheral, with manager: CBCentralManager) {
        manager.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        manager.connect(peripheral, options: nil)
    }

    func centralManagerDidUpdateState(_ manager: CBCentralManager) {
        guard central === manager else { return }
        switch manager.state {
        case .poweredOn:
            if !scanOnly, let target, let known = manager.retrievePeripherals(withIdentifiers: [target.id]).first {
                tryingCachedDevice = true
                onLog?("雅迪蓝牙：尝试连接系统缓存的仪表")
                connect(known, with: manager)
            } else {
                manager.scanForPeripherals(withServices: nil, options: nil)
            }
        case .poweredOff, .unauthorized, .unsupported:
            resetConnection()
            report(CWL("蓝牙不可用。请确认系统蓝牙已开启，并允许本 App 使用蓝牙。"))
        default:
            break
        }
    }

    func centralManager(_ manager: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard central === manager, self.peripheral == nil else { return }
        if let target {
            if peripheral.identifier == target.id { connect(peripheral, with: manager) }
            return
        }
        guard scanning, (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue != false,
              let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name,
              !name.isEmpty, !devices.contains(where: { $0.id == peripheral.identifier }) else { return }
        devices.append(Device(id: peripheral.identifier, name: name))
        onChange?()
    }

    func centralManager(_ manager: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === manager, self.peripheral === peripheral, let device = target else { return }
        tryingCachedDevice = false
        timeout?.invalidate()
        timeout = nil
        UserDefaults.standard.set(["id": device.id.uuidString, "name": device.name], forKey: Self.deviceKey)
        report(CWL("已连接 {1} 的蓝牙。仪表 Wi-Fi 就绪后可继续投屏。", [device.name]))
        peripheral.discoverServices(nil)
        onConnect?()
    }

    func centralManager(_ manager: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard central === manager, self.peripheral === peripheral else { return }
        if let error { onLog?("雅迪蓝牙连接错误：\(error.localizedDescription)") }
        if scanAfterCachedConnectionFailure() { return }
        resetConnection()
        report(CWL("雅迪蓝牙连接失败。下次打开 App 时可重试。"))
    }

    func centralManager(_ manager: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard central === manager, self.peripheral === peripheral else { return }
        resetConnection()
        report(CWL("雅迪蓝牙已断开。"))
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard self.peripheral === peripheral, let services = peripheral.services, !services.isEmpty else { return }
        let identifiers = services.map { $0.uuid.uuidString }.joined(separator: ", ")
        onLog?(CWL("雅迪蓝牙服务：{1}", [identifiers]))
    }
}
