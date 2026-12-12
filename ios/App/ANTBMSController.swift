import UIKit
import CoreGraphics

/// Owns read-only battery telemetry and settings independently of CarPlay.
/// CoreBluetooth callbacks and all UI work stay on the main queue.
final class ANTBMSController: NSObject {
    var onImage: ((CGImage?, ANTBMSCardConfiguration) -> Void)?
    var onLog: ((String) -> Void)?
    var freshReading: ANTBMSReading? { bmsClient.isConfirmingSelection ? nil : bmsClient.freshReading }
    var aspectRatio: CGFloat = 848 / 480 { didSet { if aspectRatio != oldValue { refreshBMS() } } }
    private weak var rootPage: SettingsPageController?
    private var lastSelectedID: UUID?
    private var wasConfirmingSelection = false
    private var couldConfirmSelection = false
    private let bmsClient = ANTBMSClient()
    private let bmsOverlay = BMSOverlayPresenter()
    private let bmsEnabledSwitch = UISwitch()
    private let bmsPosition = ChoiceMenu(items: ANTBMSCardConfiguration.Position.allCases.map(\.title))
    private let bmsCardSize = ChoiceMenu(items: ANTBMSCardConfiguration.Size.allCases.map(\.title))
    private let bmsCardBackground = ChoiceMenu(items: ANTBMSCardConfiguration.Background.allCases.map(\.title))
    private var bmsCardConfiguration = ANTBMSCardConfiguration()
    private var bmsFieldSwitches: [ANTBMSCardConfiguration.Field: UISwitch] = [:]
    private let bmsCardPreview = BMSCardPreviewView()
    private let bmsCardPreviewStatus = StatusLabel()
    private let bmsStatus = StatusLabel()
    private let bmsDetails = StatusLabel()
    private let bmsLiveSummary = BMSLiveSummaryView()
    private var bmsDeviceList: [BMSScanResults.Device] = []

    override init() {
        super.init()
        configureBMS()
    }

    func attach(to surface: UIView) {
        bmsOverlay.attach(to: surface)
        refreshBMS()
    }

    private func page(_ title: String, _ build: @escaping () -> [SettingsSection]) -> SettingsPageController {
        SettingsPageController(title: title, build: build)
    }
    private func reloadVisibleSettings() {
        (rootPage?.navigationController?.topViewController as? SettingsPageController)?.reload()
    }
    private func alert(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        let presenter: UIViewController? = rootPage?.navigationController ?? rootPage
        presenter?.present(alert, animated: true)
    }

    private func configureBMS() {
        bmsEnabledSwitch.isOn = UserDefaults.standard.bool(forKey: "antBMSEnabled")
        bmsEnabledSwitch.addTarget(self, action: #selector(bmsSettingsChanged), for: .valueChanged)
        bmsPosition.addTarget(self, action: #selector(bmsCardAppearanceChanged), for: .valueChanged)
        bmsCardBackground.addTarget(self, action: #selector(bmsCardAppearanceChanged), for: .valueChanged)
        bmsCardConfiguration = ANTBMSCardConfiguration(
            savedFields: UserDefaults.standard.stringArray(forKey: "antBMSCardFields"),
            sizeRawValue: UserDefaults.standard.object(forKey: "antBMSCardSize") as? Int,
            positionRawValue: UserDefaults.standard.object(forKey: "antBMSPosition") as? Int,
            backgroundRawValue: UserDefaults.standard.object(forKey: "antBMSCardBackground") as? Int)
        bmsCardSize.selectedSegmentIndex = bmsCardConfiguration.size.rawValue
        bmsPosition.selectedSegmentIndex = bmsCardConfiguration.position.rawValue
        bmsCardBackground.selectedSegmentIndex = bmsCardConfiguration.background.rawValue
        bmsCardSize.addTarget(self, action: #selector(bmsCardSizeChanged), for: .valueChanged)
        for field in ANTBMSCardConfiguration.Field.allCases {
            let control = UISwitch()
            control.isOn = bmsCardConfiguration.fields.contains(field)
            control.addAction(UIAction { [weak self, weak control] _ in
                guard let self, let control else { return }
                guard self.bmsCardConfiguration.set(field, visible: control.isOn) else {
                    control.setOn(true, animated: true)
                    self.alert("至少显示一项", "如需隐藏整张卡片，请关闭「读取并显示 BMS」。")
                    return
                }
                self.saveBMSCardConfiguration()
            }, for: .valueChanged)
            bmsFieldSwitches[field] = control
        }
        bmsDetails.numberOfLines = 0
        bmsDetails.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        bmsOverlay.onImage = { [weak self] image, configuration in
            self?.onImage?(image, configuration)
        }
        bmsClient.onLog = { [weak self] message in self?.onLog?("BMS：" + message) }
        bmsClient.onChange = { [weak self] in self?.refreshBMS() }
        if bmsEnabledSwitch.isOn { bmsClient.start() }
        refreshBMS()
    }

    @objc private func bmsSettingsChanged() {
        UserDefaults.standard.set(bmsEnabledSwitch.isOn, forKey: "antBMSEnabled")
        if bmsEnabledSwitch.isOn { bmsClient.start() } else { bmsClient.stop() }
        refreshBMS()
        reloadVisibleSettings()
    }

    @objc private func bmsCardSizeChanged() {
        bmsCardConfiguration.size = ANTBMSCardConfiguration.Size(rawValue: bmsCardSize.selectedSegmentIndex) ?? .medium
        saveBMSCardConfiguration()
    }

    @objc private func bmsCardAppearanceChanged() {
        bmsCardConfiguration.position = ANTBMSCardConfiguration.Position(rawValue: bmsPosition.selectedSegmentIndex) ?? .topRight
        bmsCardConfiguration.background = ANTBMSCardConfiguration.Background(rawValue: bmsCardBackground.selectedSegmentIndex) ?? .standard
        saveBMSCardConfiguration()
    }

    private func saveBMSCardConfiguration() {
        UserDefaults.standard.set(bmsCardConfiguration.fields.map(\.rawValue), forKey: "antBMSCardFields")
        UserDefaults.standard.set(bmsCardConfiguration.size.rawValue, forKey: "antBMSCardSize")
        UserDefaults.standard.set(bmsCardConfiguration.position.rawValue, forKey: "antBMSPosition")
        UserDefaults.standard.set(bmsCardConfiguration.background.rawValue, forKey: "antBMSCardBackground")
        refreshBMS()
        reloadVisibleSettings()
    }

    private func applyBMSCardPreset(_ fields: [ANTBMSCardConfiguration.Field]) {
        bmsCardConfiguration = ANTBMSCardConfiguration(savedFields: fields.map(\.rawValue),
            sizeRawValue: bmsCardConfiguration.size.rawValue,
            positionRawValue: bmsCardConfiguration.position.rawValue,
            backgroundRawValue: bmsCardConfiguration.background.rawValue)
        for (field, control) in bmsFieldSwitches { control.isOn = bmsCardConfiguration.fields.contains(field) }
        saveBMSCardConfiguration()
    }

    private func refreshBMS() {
        let reading = bmsClient.freshReading
        bmsStatus.text = bmsEnabledSwitch.isOn ? bmsClient.status : "BMS 显示已关闭"
        bmsLiveSummary.update(reading)
        if let reading {
            typealias Field = ANTBMSCardConfiguration.Field
            let temperature = Field.temperature.text(reading)
            let mos = reading.mosTemperature.map { String(format: "%.0f°C", $0) } ?? "--"
            let states = [0: "无状态", 1: "静止", 2: "充电", 3: "待机", 4: "放电", 5: "异常"]
            let state = reading.available.contains("state") ? states[reading.stateCode] ?? "未知" : "未提供"
            let protection = reading.available.contains("protection") ? String(format: "0x%llX", reading.protectionBits) : "未提供"
            let warning = reading.available.contains("warnings") ? String(format: "0x%llX", reading.alarmBits) : "未提供"
            let provided = BMSFieldCapabilities.fields(in: reading)
            let measurements = [Field.charge, .voltage, .current, .power].filter { provided.contains($0) }
                .map { $0.text(reading) }.joined(separator: " · ")
            let protocolName = reading.extraDetails["协议"] ?? reading.family.protocolDescription
            bmsDetails.text = "\(reading.family.title) · \(protocolName)\n\(measurements)\n剩余 / 总容量 \(Field.capacitySummary.text(reading))\n最高温度 \(temperature) · MOS \(mos)\n\(Field.cellDelta.text(reading))\n状态：\(state)\n保护位：\(protection) · 告警位：\(warning)"
        } else {
            bmsDetails.text = "等待所选板型返回有效实时数据。"
        }
        bmsOverlay.update(enabled: bmsEnabledSwitch.isOn && !bmsClient.isConfirmingSelection,
                          reading: freshReading, status: bmsClient.status,
                          configuration: bmsCardConfiguration)
        bmsCardPreview.update(reading: reading, configuration: bmsCardConfiguration,
                             aspectRatio: aspectRatio)
        bmsCardPreviewStatus.text = reading.map { "实时数据 · \($0.family.title)" } ?? "示例数据 · 当前没有实时读数"
        let devices = bmsClient.found.devices
        let confirming = bmsClient.isConfirmingSelection
        let canConfirm = confirming && reading != nil
        if devices != bmsDeviceList || bmsClient.selectedID != lastSelectedID
            || confirming != wasConfirmingSelection || canConfirm != couldConfirmSelection {
            lastSelectedID = bmsClient.selectedID
            bmsDeviceList = devices
            wasConfirmingSelection = confirming
            couldConfirmSelection = canConfirm
            reloadVisibleSettings()
        }
    }
    func settingsPage() -> SettingsPageController {
        let root = page("电池与 BMS") { [unowned self] in
            [SettingsSection("电池与保护板", [
                .control("读取并显示 BMS", self.bmsEnabledSwitch),
                .note(self.bmsStatus),
                .page("连接设备", icon: ("antenna.radiowaves.left.and.right", .systemBlue), detail: { [unowned self] in
                    self.bmsClient.selectedName
                }) { [unowned self] in self.bmsDevicesPage() }
            ]),
            SettingsSection("实时电池", footer: "只显示最近 5 秒内的有效数据，断开后自动清空旧值。", [.view(self.bmsLiveSummary)]),
            SettingsSection("卡片与详情", [
                .page("卡片显示", icon: ("rectangle.topthird.inset.filled", .systemBlue), detail: { [unowned self] in
                    "\(self.bmsCardConfiguration.fields.count) 项 · \(self.bmsCardConfiguration.size.title)号"
                }) { [unowned self] in self.bmsCardPage() },
                .page("电池详情", icon: ("list.bullet.rectangle", .systemGray)) { [unowned self] in
                    self.page("电池详情") { [unowned self] in
                        [SettingsSection("实时参数", footer: "字段取决于设备上报。蚂蚁、蓝宝和陆行沿用原厂电流符号，其他板型以放电为正。", [.note(self.bmsDetails)])]
                    }
                }
            ])]
        }
        rootPage = root
        return root
    }

    private func bmsDevicesPage() -> SettingsPageController {
        page("BMS 连接设备") { [unowned self] in
            var sections = [SettingsSection("当前设备", [
                .info("已记住的设备", self.bmsClient.savedName),
                .note(self.bmsStatus)
            ])]
            guard self.bmsEnabledSwitch.isOn else {
                sections.append(SettingsSection(footer: "开启读取后搜索并选择自己的保护板或电量计。", [
                    .action("开启读取并查找设备", icon: ("antenna.radiowaves.left.and.right", .systemBlue)) { [unowned self] in
                        self.bmsEnabledSwitch.setOn(true, animated: false)
                        self.bmsSettingsChanged()
                    }
                ]))
                return sections
            }
            if self.bmsClient.isConfirmingSelection {
                sections.append(SettingsSection([.page("继续核对设备") { [unowned self] in self.bmsSetupPage() }]))
            } else if self.bmsClient.savedID != nil {
                sections.append(SettingsSection([.page("当前板型与连接设置", detail: { [weak self] in
                    self?.bmsClient.selectedFamily.title
                }) { [unowned self] in self.bmsSetupPage() }]))
            }
            var actions: [SettingsRow] = [.action("扫描附近 BMS", icon: ("antenna.radiowaves.left.and.right", .systemBlue)) { [unowned self] in
                self.bmsClient.scan()
            }]
            if !self.bmsClient.isConfirmingSelection, self.bmsClient.savedID != nil {
                actions.append(.action("忘记已保存的 BMS", destructive: true) { [unowned self] in
                    self.bmsClient.forget()
                    self.reloadVisibleSettings()
                })
            }
            sections.append(SettingsSection(footer: "保存后会自动重连。连接不上时，请先断开其他 BMS App。", actions))
            let devices = self.bmsClient.found.devices.map { device in
                var row = SettingsRow.page(device.name ?? "未命名设备", detail: { [weak self] in
                    self?.bmsClient.suggestedFamily(for: device.id)?.shortName ?? "请选择板型"
                }) { [unowned self] in
                    self.bmsFamilyPicker(for: device.id)
                }
                row.checked = { [weak self] in self?.bmsClient.savedID == device.id }
                return row
            }
            sections.append(SettingsSection("附近设备", footer: "蓝牙名称只用于提示板型。请按实际设备选择协议，核对有效读数后再保存。",
                devices.isEmpty ? [.info("暂无设备", "点击上方扫描")] : devices))
            return sections
        }
    }

    private func bmsFamilyPicker(for id: UUID) -> SettingsPageController {
        page("选择板型") { [unowned self] in
            BMSFamily.Category.allCases.map { category in
                let rows = category.families.map { family -> SettingsRow in
                    var row = SettingsRow.page(family.title) { [unowned self] in
                        guard self.bmsClient.select(id, family: family, requiresConfirmation: true) else {
                            return self.page("设备已离开扫描列表") { [unowned self] in
                                [SettingsSection([.page("返回设备扫描") { [unowned self] in self.bmsDevicesPage() }])]
                            }
                        }
                        return self.bmsSetupPage()
                    }
                    row.checked = { [weak self] in self?.bmsClient.suggestedFamily(for: id) == family }
                    return row
                }
                return SettingsSection(category.title, rows)
            }
        }
    }

    private func bmsSetupPage() -> SettingsPageController {
        page("核对电池连接") { [unowned self] in
            let family = self.bmsClient.selectedFamily
            var rows: [SettingsRow] = [
                .info(self.bmsClient.selectedName, family.shortName),
                .note(self.bmsStatus),
                .action("重试连接") { [unowned self] in self.bmsClient.retry() }
            ]
            if family == .jbd || family == .lanbao {
                rows.append(.action("输入模块登录信息", icon: ("key", .systemBlue)) { [unowned self] in self.configureBMSAccess() })
            }
            if self.bmsClient.isConfirmingSelection {
                if self.bmsClient.freshReading != nil {
                    rows.append(.action("确认并记住设备") { [unowned self] in
                        if !self.bmsClient.confirmSelection() { self.alert("暂未获取实时读数", "等板型返回有效数据后再保存。") }
                    })
                }
                rows.append(.action("取消这次连接") { [unowned self] in
                    self.bmsClient.cancelSelection()
                    self.rootPage?.navigationController?.popViewController(animated: true)
                })
            }
            return [SettingsSection(family.title, footer: family.supportDescription, rows),
                    SettingsSection("实时参数", [.note(self.bmsDetails)])]
        }
    }

    private func configureBMSAccess() {
        let isJBD = bmsClient.selectedFamily == .jbd
        let prompt = UIAlertController(title: isJBD ? "嘉佰达模块登录" : "蓝宝匹配码",
                                       message: "使用你已有的登录信息，保存到本机钥匙串。", preferredStyle: .alert)
        prompt.addTextField { field in
            field.placeholder = isJBD ? "六位密码" : "六位数字或十二位十六进制匹配码"
            field.isSecureTextEntry = true
            field.autocapitalizationType = .none
        }
        if isJBD { prompt.addTextField { $0.placeholder = "真实 MAC（可留空）" } }
        prompt.addAction(UIAlertAction(title: "取消", style: .cancel))
        prompt.addAction(UIAlertAction(title: "保存并重连", style: .default) { [weak self, weak prompt] _ in
            guard let self, let fields = prompt?.textFields, let password = fields.first?.text else { return }
            do {
                try self.bmsClient.saveAccess(password: password, mac: fields.dropFirst().first?.text ?? "")
            } catch {
                self.alert("无法保存登录信息", error.localizedDescription)
            }
        })
        rootPage?.navigationController?.topViewController?.present(prompt, animated: true)
    }

    private func bmsCardPage() -> SettingsPageController {
        bmsCardPreview.update(reading: bmsClient.freshReading, configuration: bmsCardConfiguration,
                             aspectRatio: aspectRatio)
        return page("BMS 卡片显示") { [unowned self] in
            var sections = [SettingsSection("布局", footer: "修改后立即同步到手机和九号五寸、七寸投屏，并自动保存。卡片最多两行；减少显示项可留出更多地图空间。", [
                .control("字号", self.bmsCardSize),
                .control("显示位置", self.bmsPosition),
                .control("背景", self.bmsCardBackground),
                .page("字段顺序", icon: ("arrow.up.arrow.down", .systemBlue)) { [unowned self] in
                    BMSCardOrderViewController(fields: self.bmsCardConfiguration.fields) { [weak self] field, destination in
                        guard let self else { return }
                        self.bmsCardConfiguration.move(field, to: destination)
                        self.saveBMSCardConfiguration()
                    }
                }
            ])]
            sections.append(SettingsSection("布局预览", footer: "背景为布局示意，比例随所选仪表变化。没有实时读数时使用示例数据，示例不会进入实时读数或投屏画面。", [
                .note(self.bmsCardPreviewStatus), .view(self.bmsCardPreview)
            ]))
            sections.append(SettingsSection("快捷布局", [
                .action("精简：电量、总压、压差", icon: ("minus.circle", .systemBlue)) { [unowned self] in
                    self.applyBMSCardPreset(ANTBMSCardConfiguration.compactFields)
                },
                .action("常用：显示六项读数", icon: ("square.grid.2x2", .systemBlue)) { [unowned self] in
                    self.applyBMSCardPreset(ANTBMSCardConfiguration.legacyFields)
                }
            ]))
            let fields = ANTBMSCardConfiguration.Field.allCases.compactMap { field -> SettingsRow? in
                guard let control = self.bmsFieldSwitches[field] else { return nil }
                return .control(field.title, control)
            }
            sections.append(SettingsSection("显示内容", footer: "至少保留一项。单体压差以 mV 显示；未知读数显示 --，BMS 告警会保留提示。", fields))
            return sections
        }
    }


}
