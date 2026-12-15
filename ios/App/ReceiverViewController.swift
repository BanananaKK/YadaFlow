import UIKit
import AVKit
import Network
import NetworkExtension
import CoreLocation
import PhotosUI
import ImageIO
import UniformTypeIdentifiers
import Security
#if !targetEnvironment(macCatalyst)
import VisionKit
#endif

final class ReceiverViewController: UIViewController, CLLocationManagerDelegate {
    private let receiver = NativeReceiver()
    private let antBMS = ANTBMSController()
    private let bluetooth = BLEBootstrap()
    private let sameDevice = SameDeviceProbe()
    #if DEBUG
    private let transportProbe = DirectAccessoryTransport()
    #endif
    private let controlBrowser = CarPlayControlBrowser()
    private let receiverBrowser = TDSCarKitReceiverBrowser()
    private let receiverPicker = UIButton(type: .system)
    private var remoteTarget: TDSCarKitReceiverBrowser.Target?
    private let modeControl = UISegmentedControl(items: [CWL("接收其他设备"), CWL("本机 CarPlay"), CWL("投送到 iPad")])
    private let nameField = UITextField()
    private let ipField = UITextField()
    private let ssidField = UITextField()
    private let passwordField = UITextField()
    private var passwordLoadedForSSID: String?
    private let channelField = UITextField()
    private let openNetworkSwitch = UISwitch()
    private enum SoundOutput: Int, CaseIterable {
        // Retain the persisted values so the existing Wi-Fi preference survives this change.
        case carWithin = 0, phone = 1, browser = 2

        var title: String { [CWL("在接收设备上播放"), CWL("由 iPhone 输出"), CWL("随画面传输（Wi-Fi）")][rawValue] }

        var explanation: String {
            switch self {
            case .carWithin: return CWL("声音由当前接收设备播放，例如 iPad 的扬声器。")
            case .phone: return CWL("用 iPhone 当前的声音输出。想让车机出声，请先配对并选中车机蓝牙。")
            case .browser: return CWL("由接收画面的设备播放。画面自动播放后，若网页提示「开启声音」，点一下即可。")
            }
        }
    }
    private var selectedSoundOutput: SoundOutput = {
        let defaults = UserDefaults.standard
        let receivesOnPad = UIDevice.current.userInterfaceIdiom == .pad
        let legacy: SoundOutput = receivesOnPad && (defaults.object(forKey: "speakerAudio") as? Bool ?? true)
            ? .carWithin : .phone
        let saved = (defaults.object(forKey: "soundOutput") as? Int).flatMap(SoundOutput.init(rawValue:)) ?? legacy
        if saved == .carWithin && !receivesOnPad {
            defaults.set(SoundOutput.phone.rawValue, forKey: "soundOutput")
            return .phone
        }
        return saved
    }()
    private var receivesAudioFromAnotherDevice: Bool { modeControl.selectedSegmentIndex == 0 }
    private var soundOutput: SoundOutput {
        if outputMode == .carLife || outputMode == .airPlay || outputMode.usesInstrumentWiFi { return .phone }
        if selectedSoundOutput == .carWithin && !receivesAudioFromAnotherDevice { return .phone }
        if selectedSoundOutput == .browser && !videoOutputSwitch.isOn { return .phone }
        return selectedSoundOutput
    }
    private let videoOutputSwitch = UISwitch()
    private let videoOutputPortField = UITextField()
    private let secureVideoOutputPortField = UITextField()
    private let httpsMode = ChoiceMenu(items: [CWL("本地 IP"), "sslip.io", "DuckDNS"])
    private let httpsDomainField = UITextField()
    private let httpsTokenField = UITextField()
    private let httpsStatus = StatusLabel()
    private let portStatus = StatusLabel()
    private let pictureInPictureButton = UIButton(type: .system)
    private let driveControl = ChoiceMenu(items: [CWL("左舵"), CWL("右舵")])
    private let networkSummary = UILabel()
    private let locationManager = CLLocationManager()
    private var awaitingNetworkPermission = false
    private var activeWiFiForm: UUID?
    private var fetchingNetwork = false
    private var canDetectWiFiName: Bool { (Bundle.main.object(forInfoDictionaryKey: "TDSWiFiNameDetection") as? String) == "YES" }
    /// The settings sheet while it is shown.
    private weak var settingsNavigation: UINavigationController?
    /// 底部功能栏：连接 / 设置 / 日志 三个页签。
    private let tabBar = UIView()
    private var tabButtons: [UIButton] = []
    private var selectedTab = 0
    private var standaloneDashboardRunning = false
    private let navStatusPill = UIView()
    private let navStatusDot = UIView()
    private let navStatusLabel = UILabel()
    private let carPlayDashboardHint = UILabel()
    // MARK: - Home / R4a. These colors are local to the connection tab.
    enum RideInk {
        static func rgb(_ value: Int) -> UIColor {
            UIColor(red: CGFloat((value >> 16) & 255) / 255,
                    green: CGFloat((value >> 8) & 255) / 255,
                    blue: CGFloat(value & 255) / 255, alpha: 1)
        }
        static func pair(_ light: Int, _ dark: Int) -> UIColor {
            let day = rgb(light), night = rgb(dark)
            return UIColor { $0.userInterfaceStyle == .dark ? night : day }
        }
        static let background = pair(0xf1f4f8, 0x0a0e15)
        static let panel = pair(0xffffff, 0x151d29)
        static let edge = pair(0xdfe6ee, 0x273444)
        static let ink = pair(0x101a2c, 0xf1f6fc)
        static let note = pair(0x596980, 0xa2b1c4)
        static let accent = pair(0x116bd4, 0x56caff)
        static let selected = pair(0xe7f4ff, 0x14384d)
        static let unselected = pair(0xf4f7fa, 0x101722)
        static let screen = rgb(0x0b1017)
        static let green = pair(0x18815c, 0x75deb5)
        static let greenFill = pair(0xdeefe9, 0x16372f)
    }

    private final class RideBand: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }
        init(marker: Bool) {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            let colors = marker ? [0x2371f5, 0x21bcde] : [0x195ed5, 0x137cdc, 0x0392ba]
            let band = layer as! CAGradientLayer
            band.colors = colors.map { RideInk.rgb($0).cgColor }
            band.startPoint = CGPoint(x: 0, y: 0.3)
            band.endPoint = CGPoint(x: 1, y: 0.7)
            band.cornerRadius = marker ? 1 : 15
            band.cornerCurve = .continuous
        }
        required init?(coder: NSCoder) { return nil }
    }

    /// A single hit area covers the thumbnail and the selected caption.
    private final class RideTile: UIControl {
        let picture = UIImageView()
        private let caption = UILabel()
        private let mark = UIImageView(image: UIImage(systemName: "checkmark",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
        private let band = RideBand(marker: true)

        init(style: DashboardStyle) {
            super.init(frame: .zero)
            layer.cornerRadius = 11
            layer.cornerCurve = .continuous
            isAccessibilityElement = true
            accessibilityLabel = style.shortTitle
            caption.text = style.shortTitle
            caption.adjustsFontForContentSizeCategory = true
            caption.adjustsFontSizeToFitWidth = true
            caption.minimumScaleFactor = 0.8
            caption.textAlignment = .center
            mark.tintColor = RideInk.accent
            mark.setContentCompressionResistancePriority(.required, for: .horizontal)
            let text = UIStackView(arrangedSubviews: [caption, mark])
            text.alignment = .center
            text.spacing = 4
            text.isUserInteractionEnabled = false
            picture.contentMode = .scaleAspectFit
            picture.backgroundColor = RideInk.screen
            picture.clipsToBounds = true
            picture.layer.cornerRadius = 8
            picture.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            picture.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
            for item in [picture, text, band] as [UIView] {
                item.translatesAutoresizingMaskIntoConstraints = false
                addSubview(item)
            }
            NSLayoutConstraint.activate([
                picture.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
                picture.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
                picture.topAnchor.constraint(equalTo: topAnchor, constant: 3),
                picture.heightAnchor.constraint(equalTo: picture.widthAnchor, multiplier: 0.48),
                text.topAnchor.constraint(equalTo: picture.bottomAnchor),
                text.centerXAnchor.constraint(equalTo: centerXAnchor),
                text.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -6),
                text.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),
                text.bottomAnchor.constraint(equalTo: bottomAnchor),
                band.widthAnchor.constraint(equalToConstant: 44),
                band.heightAnchor.constraint(equalToConstant: 2),
                band.centerXAnchor.constraint(equalTo: centerXAnchor),
                band.bottomAnchor.constraint(equalTo: bottomAnchor)
            ])
            displaySelection(false)
        }
        required init?(coder: NSCoder) { return nil }
        override var isHighlighted: Bool {
            didSet { alpha = isHighlighted ? 0.72 : 1 }
        }
        func displaySelection(_ on: Bool) {
            isSelected = on
            accessibilityTraits = on ? [.selected, .button] : .button
            backgroundColor = on ? RideInk.selected : RideInk.unselected
            caption.textColor = on ? RideInk.accent : RideInk.ink
            caption.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
                for: .systemFont(ofSize: 13, weight: on ? .semibold : .medium), maximumPointSize: 24)
            mark.isHidden = !on
            band.isHidden = !on
        }
    }

    private let ridePreview = UIImageView()
    private weak var rideAnimationButton: UIButton?
    private let rideBootPlayer = DashboardInlineBootPlayer()
    private var ridePreviewStillImage: UIImage?
    private let rideSizes = UISegmentedControl(items: ["4.3 寸", "5 寸", "6 寸", "7 寸"])
    private let rideNight = UIButton(type: .system)
    private let rideVehicle = UIButton(type: .system)
    private let rideShortcuts = UIStackView()
    private weak var rideThemeShortcut: UIButton?
    private let rideStyleLabel = UILabel()
    private let rideInches = UILabel()
    private let rideGrid = UIStackView()
    private var rideHomeActions: [UIButton] = []
    private var rideResponsiveRows: [UIStackView] = []
    private var ridePanels: [UIStackView] = []
    private var rideToolsRules: [UIView] = []
    private var rideTiles: [RideTile] = []
    private var phoneStreetFeedback: String?
    private var ridePreviewKey = ""
    private var rideAssetSuffix = ""
    private let homeStyles: [DashboardStyle] = [.mPower, .navFirst, .track]

    var communityUsesDarkAppearance: Bool {
        appearanceControl.selectedSegmentIndex == 2 ||
            (appearanceControl.selectedSegmentIndex == 0 && traitCollection.userInterfaceStyle == .dark)
    }

    var communitySizeIndex: Int {
        let index = yadeaSizeControl.selectedSegmentIndex
        return (0...3).contains(index) ? index : 1
    }

    func applyCommunityDashboard(_ style: DashboardStyle) {
        guard homeStyles.contains(style) else { return }
        yadeaDashboardStyleControl.selectedSegmentIndex = style.segmentIndex
        yadeaDashboardStyleChanged()
        refreshRideHome()
    }

    // The gallery order differs from DashboardStyle.selectableCases. Resolve using the control.
    private var rideThemeAction: (title: String, symbol: String, makePage: () -> SettingsPageController) {
        switch DashboardStyle.fromSegmentIndex(yadeaDashboardStyleControl.selectedSegmentIndex) {
        case .mPower, .minimal: return ("M Power 设置", "speedometer", yadeaSideWidgetsPage)
        case .navFirst: return ("领航设置", "location", navFirstPage)
        case .track: return ("F1 设置", "flag.checkered", rideTrackSettingsPage)
        }
    }

    private func showHomePage(_ page: SettingsPageController) {
        revealSettings()
        embeddedSettings?.popToRootViewController(animated: false)
        embeddedSettings?.pushViewController(page, animated: true)
    }

    private var rideBootStyle: DashboardStyle {
        DashboardStyle.fromSegmentIndex(yadeaDashboardStyleControl.selectedSegmentIndex)
    }

    private var rideBootAvailable: Bool {
        (rideBootStyle == .track || rideBootStyle == .navFirst) && selectedTab == 0 &&
            !running && !waitingForNetwork && !standaloneDashboardRunning
    }

    private func updateRideBootButton() {
        let style = rideBootStyle
        let supported = style == .track || style == .navFirst
        rideAnimationButton?.isHidden = !supported
        rideAnimationButton?.isEnabled = rideBootAvailable
        ridePreview.isUserInteractionEnabled = rideBootAvailable
        let playing = rideBootPlayer.isPlaying
        let english = CarWithinLanguage.isEnglish
        rideAnimationButton?.configuration?.title = playing
            ? (english ? "Stop" : "停止播放")
            : (english ? "Play startup" : "播放开机动画")
        rideAnimationButton?.configuration?.image = UIImage(systemName: playing ? "stop.circle" : "play.circle")
        ridePreview.accessibilityLabel = playing
            ? (english ? "Offline dashboard startup demonstration" : "离线开机演示，非实时数据")
            : style.shortTitle
        rideStyleLabel.text = playing
            ? (english ? "Startup demo" : "开机演示")
            : style.shortTitle
    }

    private func restoreRideBootStill() {
        ridePreview.layer.removeAllAnimations()
        ridePreview.image = ridePreviewStillImage
        updateRideBootButton()
    }

    private func stopRideBootPreview() {
        guard rideBootPlayer.isPlaying else { return }
        rideBootPlayer.stop()
        restoreRideBootStill()
    }

    @objc private func toggleRideBootPreview() {
        if rideBootPlayer.isPlaying { stopRideBootPreview(); return }
        guard rideBootAvailable, presentedViewController == nil, ridePreview.window != nil else { return }
        let style = rideBootStyle
        let dark = appearanceControl.selectedSegmentIndex == 2 ||
            (appearanceControl.selectedSegmentIndex == 0 && traitCollection.userInterfaceStyle == .dark)
        ridePreview.layer.removeAllAnimations()
        let started = rideBootPlayer.play(style: style, profile: selectedYadeaProfile, isLight: !dark,
            onFrame: { [weak self] image in
                guard let self else { return }
                guard self.rideBootAvailable else { self.stopRideBootPreview(); return }
                self.ridePreview.image = image
            }, completion: { [weak self] in self?.restoreRideBootStill() })
        if started { updateRideBootButton() }
    }

    private func makeRideHome() -> UIView {
        func button(_ name: String, _ symbol: String, _ action: @escaping (ReceiverViewController) -> Void) -> UIButton {
            let b = UIButton(type: .system)
            var c = UIButton.Configuration.plain()
            c.title = name
            c.image = UIImage(systemName: symbol)
            c.imagePadding = 5
            b.configuration = c
            b.addAction(UIAction { [weak self] _ in if let self { action(self) } }, for: .touchUpInside)
            b.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            return b
        }
        func stack(_ items: [UIView], gap: CGFloat = 0, vertical: Bool = false) -> UIStackView {
            let v = UIStackView(arrangedSubviews: items)
            v.axis = vertical ? .vertical : .horizontal
            v.spacing = gap
            v.alignment = vertical ? .fill : .center
            return v
        }
        func panel(_ children: [UIView], inset: CGFloat, bottom: CGFloat) -> UIStackView {
            let card = stack(children, vertical: true)
            card.isLayoutMarginsRelativeArrangement = true
            card.directionalLayoutMargins = .init(top: 0, leading: inset, bottom: bottom, trailing: inset)
            card.backgroundColor = RideInk.panel
            card.layer.cornerRadius = 19
            card.layer.cornerCurve = .continuous
            card.layer.borderWidth = 0.75
            ridePanels.append(card)
            return card
        }
        func title(_ name: String) -> UILabel {
            let label = UILabel()
            label.text = name
            label.font = .preferredFont(forTextStyle: .headline)
            label.textColor = RideInk.ink
            label.adjustsFontForContentSizeCategory = true
            label.accessibilityTraits = .header
            return label
        }

        ridePreview.contentMode = .scaleAspectFit
        ridePreview.backgroundColor = RideInk.screen
        ridePreview.layer.cornerRadius = 11
        ridePreview.clipsToBounds = true
        ridePreview.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        ridePreview.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        ridePreview.heightAnchor.constraint(equalTo: ridePreview.widthAnchor, multiplier: 0.48).isActive = true
        ridePreview.isUserInteractionEnabled = true
        ridePreview.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(toggleRideBootPreview)))
        rideNight.configuration = .plain()
        rideNight.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        rideNight.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let value = self.traitCollection.userInterfaceStyle == .dark ? 1 : 2
            self.appearanceControl.selectedSegmentIndex = value
            self.yadeaDashboardThemeControl.selectedSegmentIndex = value
            self.yadeaDashboardThemeChanged()
            self.appearanceChanged()
        }, for: .touchUpInside)
        let actions = stack([rideNight], gap: 14)
        let previewHeader = stack([title("仪表预览"), UIView(), actions], gap: 4)
        rideStyleLabel.font = .preferredFont(forTextStyle: .headline)
        rideStyleLabel.textColor = RideInk.ink
        rideStyleLabel.adjustsFontForContentSizeCategory = true
        rideStyleLabel.adjustsFontSizeToFitWidth = true
        rideStyleLabel.minimumScaleFactor = 0.75
        let animation = button(CarWithinLanguage.isEnglish ? "Play startup" : "播放开机动画", "play.circle") {
            $0.toggleRideBootPreview()
        }
        rideAnimationButton = animation
        animation.setContentCompressionResistancePriority(.required, for: .horizontal)
        rideInches.font = .preferredFont(forTextStyle: .caption1)
        rideInches.adjustsFontForContentSizeCategory = true
        rideInches.textColor = RideInk.note
        rideInches.setContentCompressionResistancePriority(.required, for: .horizontal)
        let previewFooter = stack([rideStyleLabel, UIView(), animation, rideInches], gap: 8)
        previewFooter.heightAnchor.constraint(greaterThanOrEqualToConstant: 42).isActive = true
        let previewPanel = panel([previewHeader, ridePreview, previewFooter], inset: 11, bottom: 0)

        rideVehicle.configuration = .plain()
        rideVehicle.contentHorizontalAlignment = .leading
        rideVehicle.showsMenuAsPrimaryAction = true
        rideVehicle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        rideVehicle.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        rideSizes.selectedSegmentTintColor = RideInk.pair(0xffffff, 0x293849)
        rideSizes.backgroundColor = RideInk.pair(0xedf1f6, 0x0b121c)
        rideSizes.heightAnchor.constraint(greaterThanOrEqualToConstant: 35).isActive = true
        rideSizes.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.yadeaSizeControl.selectedSegmentIndex = self.rideSizes.selectedSegmentIndex
            self.yadeaSizeChanged()
            self.refreshRideHome()
        }, for: .valueChanged)
        let update = button("快速更新", "arrow.down.to.line") { $0.showHomePage($0.vehiclePresetsPage()) }
        update.setContentCompressionResistancePriority(.required, for: .horizontal)
        let modelHeader = stack([rideVehicle, UIView(), update], gap: 4)
        let modelPanel = panel([modelHeader, rideSizes], inset: 13, bottom: 10)

        let community = button("社区主题", "square.grid.2x2") { $0.showCommunityThemes() }
        let themeHeader = stack([title("表盘主题"), UIView(), community], gap: 5)
        themeHeader.isLayoutMarginsRelativeArrangement = true
        themeHeader.directionalLayoutMargins = .init(top: 0, leading: 5, bottom: 0, trailing: 4)
        rideGrid.distribution = .fillEqually
        rideGrid.spacing = 6
        for style in homeStyles {
            let tile = RideTile(style: style)
            tile.addAction(UIAction { [weak self] _ in
                self?.applyCommunityDashboard(style)
            }, for: .touchUpInside)
            rideGrid.addArrangedSubview(tile)
            rideTiles.append(tile)
        }
        let gallery = panel([themeHeader, rideGrid], inset: 9, bottom: 8)
        rideResponsiveRows = [previewHeader, previewFooter, modelHeader, themeHeader]
        rideHomeActions = [rideVehicle, update, rideNight, community, animation]
        rideShortcuts.distribution = .fillEqually
        let theme = rideThemeAction
        let themeButton = button(theme.title, theme.symbol) { owner in
            owner.showHomePage(owner.rideThemeAction.makePage())
        }
        rideThemeShortcut = themeButton
        let shortcuts = [
            themeButton,
            button("BMS", "battery.100") { $0.showHomePage($0.antBMS.settingsPage()) },
            button("教程", "book") { $0.showHomePage($0.usagePage()) }
        ]
        for (index, action) in shortcuts.enumerated() {
            rideShortcuts.addArrangedSubview(action)
            if index > 0 {
                let line = UIView()
                line.translatesAutoresizingMaskIntoConstraints = false
                line.backgroundColor = RideInk.edge
                line.isUserInteractionEnabled = false
                action.addSubview(line)
                NSLayoutConstraint.activate([
                    line.leadingAnchor.constraint(equalTo: action.leadingAnchor),
                    line.centerYAnchor.constraint(equalTo: action.centerYAnchor),
                    line.widthAnchor.constraint(equalToConstant: 1),
                    line.heightAnchor.constraint(equalToConstant: 30)
                ])
                rideToolsRules.append(line)
            }
        }
        updateRideHomeTypography()
        return stack([previewPanel, modelPanel, gallery, rideShortcuts], gap: 10, vertical: true)
    }

    private func updateRideHomeTypography() {
        let largeText = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        for row in rideResponsiveRows {
            row.axis = largeText ? .vertical : .horizontal
            row.alignment = largeText ? .leading : .center
            // A horizontal spacer should not become a blank row in accessibility layouts.
            row.arrangedSubviews[1].isHidden = largeText
        }
        rideShortcuts.axis = largeText ? .vertical : .horizontal
        rideGrid.axis = largeText ? .vertical : .horizontal
        for rule in rideToolsRules { rule.isHidden = largeText }
        let metrics = UIFontMetrics(forTextStyle: .subheadline)
        let shortcuts = rideShortcuts.arrangedSubviews.compactMap { $0 as? UIButton }
        for button in rideHomeActions + shortcuts {
            let tool = shortcuts.contains(button)
            let point: CGFloat = tool ? 13 : 14
            let font = metrics.scaledFont(for: .systemFont(ofSize: point, weight: .semibold),
                                          maximumPointSize: 25, compatibleWith: traitCollection)
            var config = button.configuration ?? .plain()
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var attributes = incoming
                attributes.font = font
                return attributes
            }
            config.baseForegroundColor = tool || button === rideVehicle ? RideInk.ink : RideInk.accent
            config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
                pointSize: min(25, metrics.scaledValue(for: tool ? 19 : 15, compatibleWith: traitCollection)),
                weight: .medium)
            config.titleLineBreakMode = .byTruncatingTail
            config.imagePadding = 5
            config.contentInsets = .init(top: 4, leading: 0, bottom: 4, trailing: 0)
            if tool {
                config.imageColorTransformer = UIConfigurationColorTransformer { _ in RideInk.accent }
                config.imagePlacement = largeText ? .leading : .top
            }
            button.configuration = config
            button.titleLabel?.numberOfLines = 1
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.8
        }
        let sizeFont = UIFontMetrics(forTextStyle: .footnote).scaledFont(
            for: .systemFont(ofSize: 13, weight: .semibold), maximumPointSize: 15, compatibleWith: traitCollection)
        for state: UIControl.State in [.normal, .selected, .disabled] {
            let color = state == .selected ? RideInk.accent : RideInk.note
            rideSizes.setTitleTextAttributes([.font: sizeFont, .foregroundColor: color], for: state)
        }
    }

    private func refreshRideHome() {
        guard rideTiles.count == homeStyles.count else { return }
        for panel in ridePanels { panel.layer.borderColor = RideInk.edge.resolvedColor(with: traitCollection).cgColor }
        rideVehicle.configuration?.title = "车型   \(outputMode == .yadea && importedVehicle == nil ? "雅迪通用" : currentOutputTitle)  ›"
        rideVehicle.isEnabled = !running && !waitingForNetwork && !standaloneDashboardRunning
        if !rideBootAvailable { stopRideBootPreview() }
        updateRideBootButton()
        let choices = Self.builtInOutputs.map { $0 == .yadea ? "雅迪通用" : $0.title } + vehiclePresets.map { $0.preset.displayName }
        rideVehicle.menu = UIMenu(children: choices.enumerated().map { index, title in
            UIAction(title: title, state: index == outputModeControl.selectedSegmentIndex ? .on : .off) { [weak self] _ in
                guard let self, self.rideVehicle.isEnabled else { return }
                self.outputModeControl.selectedSegmentIndex = index
                self.outputModeChanged()
                self.refreshRideHome()
            }
        })
        rideSizes.isEnabled = rideVehicle.isEnabled && outputMode == .yadea
        let index = communitySizeIndex
        rideSizes.selectedSegmentIndex = index
        rideInches.text = rideSizes.titleForSegment(at: index)
        let dark = communityUsesDarkAppearance
        rideNight.configuration?.title = dark ? "日间" : "夜间"
        rideNight.configuration?.image = UIImage(systemName: dark ? "sun.max" : "moon")
        let shortcut = rideThemeAction
        if let button = rideThemeShortcut, var config = button.configuration, config.title != shortcut.title {
            config.title = shortcut.title
            config.image = UIImage(systemName: shortcut.symbol)
            button.configuration = config
        }
        let style = DashboardStyle.fromSegmentIndex(yadeaDashboardStyleControl.selectedSegmentIndex)
        let suffix = ["43", "5", "6", "7"][index] + (dark ? "night" : "day")
        let key = suffix + style.shortTitle
        guard ridePreviewKey != key else { return }
        stopRideBootPreview()
        ridePreviewKey = key
        rideStyleLabel.text = style.shortTitle
        let changedAssets = rideAssetSuffix != suffix
        rideAssetSuffix = suffix
        var selectedImage: UIImage?
        for (i, tile) in rideTiles.enumerated() {
            if changedAssets {
                tile.picture.image = DashboardHomeArtwork.image(style: homeStyles[i], index: index, dark: dark)
            }
            let selected = homeStyles[i] == style
            tile.displaySelection(selected)
            if selected { selectedImage = tile.picture.image }
        }
        ridePreviewStillImage = selectedImage
        // A fixed aspect frame keeps scrolling stable for every profile. Never delay the live dashboard.
        if ridePreview.window != nil, ridePreview.image != nil, !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: ridePreview, duration: 0.16,
                              options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState],
                              animations: { [weak self] in self?.ridePreview.image = selectedImage })
        } else {
            ridePreview.image = selectedImage
        }
    }

    private let rideDashboardButton = UIButton(type: .system)
    private let contextBar = UIControl()
    private let contextIcon = UIImageView()
    private let contextLabel = UILabel()
    private let contextActionLabel = UILabel()
    private let browserModeExplanation = UILabel()
    private let bottomActionBar = UIView()
    private var hasValidWifiPreset: Bool {
        guard let preset = WiFiPresetStore.selected(), preset.ssid == ssidField.text else { return false }
        return preset.isOpen || (8...63).contains((passwordField.text ?? "").utf8.count)
    }
    /// 连接页的滚动容器，切页签时整体显隐。
    private let connectScroll = UIScrollView()
    /// 设置页与日志页的宿主视图，和连接页平级。
    private let settingsHost = UIView()
    private let logHost = UIView()
    private let tabLogView = UITextView()
    private var embeddedSettings: UINavigationController?
    private let orientationControl = ChoiceMenu(items: [CWL("横屏"), CWL("竖屏")])
    private let wifiPathMonitor = NWPathMonitor(requiredInterfaceType: .wifi)
    private var networkStartupTask: Task<Void, Never>?
    private var waitingForNetwork = false {
        didSet {
            if isViewLoaded { refreshHomeReadinessUI() }
        }
    }
    private var networkRestartCount = 0
    private var localStartupID: UUID?
    private let aspectRatioControl = ChoiceMenu(items: [CWL("预设比例")] + ReceiverConfiguration.aspectRatios.map(\.title))
    private let resolutionControl = ChoiceMenu(items: ReceiverConfiguration.resolutions.map { "\($0.label)（\($0.width)×\($0.height)）" })
    private let frameRateControl = ChoiceMenu(items: [CWL("自动"), "30 FPS", "60 FPS"])
    private let codecControl = ChoiceMenu(items: [CWL("自动"), "H.264", "H.265"])
    /// 0 = follow the head unit's screen, 1 = the fixed resolution.
    private let sizeModeControl = ChoiceMenu(items: [CWL("跟随车机"), CWL("固定尺寸")])
    private let iconSizeControl = ChoiceMenu(items: ReceiverConfiguration.iconSizes.map { "\($0.title)（\($0.widthMM) mm）" })
    private let autoRestartSwitch = UISwitch()
    private let performanceControl = ChoiceMenu(items: BrowserPerformance.allCases.map(\.title))
    private let showTouchesSwitch = UISwitch()
    private let carButtonSwitch = UISwitch()
    private static let customVehicleIconKey = "customVehicleButtonPNG"
    private var customVehicleIcon: Data? { UserDefaults.standard.data(forKey: Self.customVehicleIconKey) }
    private var importingVehicleIcon = false
    /// 0 = off, 1 = when leaving the app, 2 = as soon as CarPlay shows.
    private let pictureInPictureTiming = ChoiceMenu(items: [CWL("关闭"), CWL("离开 App 时"), CWL("出画面后立即")])
    private var didRequestImmediatePiP = false
    /// What the running session was started with; compared against what the head unit reports.
    private var liveDisplay: DisplayPlan?
    /// Screen reported by a browser in this run; it wins over the saved default.
    private var reportedScreen: CarScreen?
    private var primaryViewer: UUID?
    private var screenAdaptation: DispatchWorkItem?
    /// Automatic restarts for lighter settings in this connection; at most two.
    private var autoRestarts = 0
    /// 0 = normal, 1 = 30 FPS, 2 = also at most 720p. Raised by CWL("自动重启") when a browser keeps hitching.
    private var lightLevel = 0
    private var restartingAutomatically = false
    private var pendingRestartReason: String?
    private let appearanceControl = ChoiceMenu(items: ReceiverConfiguration.Appearance.allCases.map(\.title))
    /// CarPlay keys under the inline video.
    private let controlBar = UIStackView()
    private let secureBrowserURLLabel = UILabel()
    private let secureBrowserCopyButton = UIButton(type: .system)
    private let secureBrowserRow = UIStackView()
    private let secureBrowserDisclosure = UIButton(type: .system)
    private let httpsExpandedKey = "browserHTTPSExpanded"
    private var httpsExpanded: Bool { UserDefaults.standard.bool(forKey: httpsExpandedKey) }
    private let browserCard = UIStackView()
    private let zeehoCard = UIStackView()
    private let zeehoCardStatus = UILabel()
    private let zeehoStatus = StatusLabel()
    private let zeehoAddressField = UITextField()
    private let zeehoSEPlusAddressField = UITextField()
    private let zeehoSEPlusAutomaticSwitch = UISwitch()
    private let zeeho62AutomaticSwitch = UISwitch()
    private let zeehoSEPlusFrameRateControl = ChoiceMenu(items: ZeehoFrameRate.allCases.map(\.title))
    private let zeehoSEPlusCanvasControl = ChoiceMenu(items: ZeehoCanvas.allCases.map(\.title))
    private let zeehoSEPlusVideoModeControl = ChoiceMenu(items: ZeehoVideoMode.allCases.map(\.title))
    private let audioRoutePicker: AVRoutePickerView = {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        picker.widthAnchor.constraint(equalToConstant: 44).isActive = true
        picker.heightAnchor.constraint(equalToConstant: 36).isActive = true
        return picker
    }()
    private var selectedZeehoCanvas: ZeehoCanvas {
        ZeehoCanvas(rawValue: zeehoSEPlusCanvasControl.selectedSegmentIndex) ?? .wide
    }
    private var selectedZeehoVideoMode: ZeehoVideoMode {
        guard outputMode == .zeehoSEPlus else { return .transcode }
        let mode = ZeehoVideoMode(rawValue: zeehoSEPlusVideoModeControl.selectedSegmentIndex) ?? .transcode
        return mode.effective(for: selectedZeehoFrameRate)
    }
    private var audioRouteDescription: String {
        AVAudioSession.sharedInstance().currentRoute.outputs.map { "\($0.portName)（\($0.portType.rawValue)）" }.joined(separator: "、")
    }
    private var selectedZeehoFrameRate: ZeehoFrameRate {
        guard outputMode == .zeehoSEPlus else { return .fps25 }
        let rates = ZeehoFrameRate.allCases
        let index = max(0, min(zeehoSEPlusFrameRateControl.selectedSegmentIndex, rates.count - 1))
        return rates[index]
    }
    private var usesAutomaticZeehoAddress: Bool {
        if outputMode == .zeehoSEPlus { return zeehoSEPlusAutomaticSwitch.isOn }
        return outputMode == .zeeho && zeeho62AutomaticSwitch.isOn
    }
    private var activeZeehoAddressField: UITextField {
        outputMode == .zeehoSEPlus ? zeehoSEPlusAddressField : zeehoAddressField
    }
    private func updateZeehoStatus(_ message: String) {
        zeehoStatus.text = message
        zeehoCardStatus.text = message
    }
    private let cfmotoCard = UIStackView()
    private let cfmotoCardStatus = UILabel()
    private let cfmotoStatus = StatusLabel()
    private let cfmotoAddressField = UITextField()
    /// 春风 5 寸 / 6.2 寸共用地址与端口，只有画面规格不同。
    private var cfmotoProfile: CfmotoProfile? {
        switch outputMode {
        case .cfmoto5: return .fiveInch
        case .cfmoto62: return .sixInch
        default: return nil
        }
    }
    private func updateCfmotoStatus(_ message: String) {
        cfmotoStatus.text = message
        cfmotoCardStatus.text = message
    }
    private let yadeaCard = UIStackView()
    private let yadeaCardStatus = UILabel()
    private let yadeaAddressField = UITextField()
    private let yadeaSizeControl = UISegmentedControl(items: YadeaInstrumentProfile.settingsOrder.map(\.title))
    private let yadeaFiveInch480Switch = UISwitch()
    private let yadeaCalibrationSwitch = UISwitch()
    private weak var yadeaOutputSettingsPage: SettingsPageController?
    private let yadeaSizeStatus = StatusLabel()
    private var activeYadeaProfile: YadeaInstrumentProfile?
    private var selectedYadeaProfile: YadeaInstrumentProfile {
        let index = yadeaSizeControl.selectedSegmentIndex
        let profiles = YadeaInstrumentProfile.settingsOrder
        return profiles.indices.contains(index) ? profiles[index] : .fiveInch
    }
    private let yadeaDashboardStyleControl = ChoiceMenu(items: DashboardStyle.selectableCases.map(\.title))
    private let yadeaDashboardThemeControl = ChoiceMenu(items: DashboardThemeMode.allCases.map(\.title))
    /// 铺满全屏的取景微调：缩放百分比与上下偏移。
    private let yadeaScaleSlider = UISlider()
    private let yadeaScaleLabel = UILabel()
    private let yadeaVerticalSlider = UISlider()
    private let yadeaVerticalLabel = UILabel()
    private lazy var yadeaFramingRows = [
        yadeaSliderRow(CWL("画面缩放"), slider: yadeaScaleSlider, value: yadeaScaleLabel),
        yadeaSliderRow(CWL("上下位置"), slider: yadeaVerticalSlider, value: yadeaVerticalLabel)
    ]
    private lazy var yadeaAddressRow = SettingsRow.field(CWL("仪表 IP 地址"), yadeaAddressField, placeholder: "留空自动取网关 .1")
    private lazy var yadeaKeyRows = YadeaKeyAction.allCases.compactMap { action -> SettingsRow? in
        guard let field = yadeaKeyFields[action] else { return nil }
        return .field(action.title, field, placeholder: CWL("如 1A 01"))
    }
    private var yadeaKeyFields: [YadeaKeyAction: UITextField] = [:]
    /// 上车自动连接：App 打开后不必再手动点启动。
    private let autoConnectSwitch = UISwitch()
    private let yadeaBluetooth = YadeaBLEScanner()
    private var didAutoConnect = false
    private var pendingYadeaAutoStart = false {
        didSet {
            if !pendingYadeaAutoStart {
                yadeaWiFiRetryTimer?.invalidate()
                yadeaWiFiRetryTimer = nil
            }
        }
    }
    private var yadeaWiFiRetryTimer: Timer?
    /// 首页的「已记住车机」提示条。
    private let rememberedBar = UIStackView()
    private let rememberedTitle = UILabel()
    private let rememberedDetail = UILabel()
    private static let rememberedVehicleKey = "rememberedVehicleName"
    private static let lastConnectedKey = "lastConnectedAt"
    private static let yadeaWiFiGatewaysKey = "yadeaWiFiGateways"
    private var rememberedVehicleName: String? {
        UserDefaults.standard.string(forKey: Self.rememberedVehicleKey)
    }
    private var lastConnectedAt: Date? {
        (UserDefaults.standard.object(forKey: Self.lastConnectedKey) as? Double).map { Date(timeIntervalSince1970: $0) }
    }
    private var lastConnectedText: String? {
        guard let date = lastConnectedAt else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        if Calendar.current.isDateInToday(date) { formatter.dateFormat = "今天 HH:mm" }
        else if Calendar.current.isDateInYesterday(date) { formatter.dateFormat = "昨天 HH:mm" }
        else { formatter.dateFormat = "M月d日 HH:mm" }
        return formatter.string(from: date)
    }
    /// 连上并出画面后记住这台车机，下次开机直接接管。
    private func rememberVehicle() {
        let ssid = (ssidField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(ssid.isEmpty ? outputMode.title : ssid, forKey: Self.rememberedVehicleKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastConnectedKey)
        refreshRememberedState()
    }
    private func forgetVehicle() {
        UserDefaults.standard.removeObject(forKey: Self.rememberedVehicleKey)
        UserDefaults.standard.removeObject(forKey: Self.lastConnectedKey)
        refreshRememberedState()
        reloadVisibleSettings()
    }
    private func refreshRememberedState() {
        let auto = (UserDefaults.standard.object(forKey: "autoConnect") as? Bool) ?? true
        guard let name = rememberedVehicleName else {
            rememberedBar.isHidden = true
            return
        }
        rememberedBar.isHidden = false
        rememberedTitle.text = CWL("已记住 {1} · {2}", [name, auto ? CWL("开机自动连接") : CWL("仅手动启动")])
        rememberedDetail.text = auto ? CWL("iPhone 加入仪表 Wi-Fi 后自动启动")
            : CWL("自动连接已关闭，需要手动点启动")
    }
    private func updateYadeaStatus(_ message: String) {
        yadeaCardStatus.text = message
    }
    /// 当前滑块取值，设置页与启动配置共用。
    private var yadeaScalePercent: Int { Int(yadeaScaleSlider.value.rounded()) }
    private var yadeaVerticalPercent: Int { Int(yadeaVerticalSlider.value.rounded()) }
    private func yadeaKeyMapValues() -> [String: String] {
        var values: [String: String] = [:]
        for (action, field) in yadeaKeyFields {
            let text = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { values[action.rawValue] = text }
        }
        return values
    }

    @objc private func autoConnectChanged() {
        UserDefaults.standard.set(autoConnectSwitch.isOn, forKey: "autoConnect")
        if !autoConnectSwitch.isOn, pendingYadeaAutoStart {
            pendingYadeaAutoStart = false
            if waitingForNetwork { stop() }
        }
        if !autoConnectSwitch.isOn { yadeaBluetooth.stop() }
        refreshRememberedState()
        reloadVisibleSettings()
        log(autoConnectSwitch.isOn ? CWL("已开启开机自动连接") : CWL("已关闭开机自动连接"))
    }

    @objc private func openRememberedSettings() { showHomePage(myVehiclesPage()) }

    /// 冷启动后自动开始：只对仪表类输出生效，且每次启动只自动尝试一次。
    private func autoConnectIfNeeded() {
        guard !didAutoConnect, !standaloneDashboardRunning, hasValidWifiPreset else { return }
        guard (UserDefaults.standard.object(forKey: "autoConnect") as? Bool) ?? true else { return }
        guard !running, !waitingForNetwork, !finishingSessionLog,
              identity != nil, outputMode.usesInstrumentWiFi else { return }
        log(CWL("上车自动连接：已按上次的输出方式自动启动 CarPlay"))
        startAutomatically()
    }

    /// 供快捷指令调用：yadaflow://start
    @objc private func handleAutoStartRequest() {
        guard !running, !waitingForNetwork, !standaloneDashboardRunning, !finishingSessionLog else { return }
        guard identity != nil else {
            log(CWL("自动连接请求已忽略：尚未载入 MFI 身份"))
            return
        }
        log(CWL("收到 YadaFlow 快捷指令，正在启动 CarPlay"))
        startAutomatically()
    }

    private func startAutomatically() {
        didAutoConnect = true
        view.endEditing(true)
        refreshNetworkAddresses()
        if outputMode == .yadea, modeControl.selectedSegmentIndex == 1 {
            pendingYadeaAutoStart = true
            yadeaBluetooth.reconnect()
            waitForLocalNetwork(requireYadeaWiFi: true)
        } else {
            toggleReceiver()
        }
    }

    private func resumePendingYadeaAutoStart() {
        guard pendingYadeaAutoStart, outputMode == .yadea, modeControl.selectedSegmentIndex == 1,
              !standaloneDashboardRunning, !waitingForNetwork, !running, !finishingSessionLog,
              UIApplication.shared.applicationState == .active else { return }
        Task { [weak self] in
            guard let self, await self.readyYadeaWiFiAddress() != nil,
                  self.pendingYadeaAutoStart, !self.standaloneDashboardRunning,
                  self.outputMode == .yadea, self.modeControl.selectedSegmentIndex == 1,
                  UIApplication.shared.applicationState == .active else { return }
            self.waitForLocalNetwork(requireYadeaWiFi: true)
        }
    }
    private func scheduleYadeaWiFiRetry() {
        guard yadeaWiFiRetryTimer == nil else { return }
        yadeaWiFiRetryTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.resumePendingYadeaAutoStart() }
        }
    }

    private let ninebotCard = UIStackView()
    private var ninebotCardInstructions: UILabel?
    private static let ninebotFiveInstructions = CWL("连接仪表 Wi-Fi，先启动本机 CarPlay。没有画面时，再到九号出行开启投屏导航。")
    private static let ninebotOfficialInstructions = CWL("加入仪表 Wi-Fi 后，先在这里启动 CarPlay，再到九号出行开启投屏导航，并让九号出行留在后台。")
    private let ninebotCardStatus = UILabel()
    private let ninebotStatus = StatusLabel()
    private let ninebotAddressField = UITextField()
    private let ninebot43AddressField = UITextField()
    private var activeNinebotAddressField: UITextField { outputMode == .ninebot43 ? ninebot43AddressField : ninebotAddressField }
    private var ninebotInstructions: String {
        outputMode == .ninebot ? Self.ninebotFiveInstructions : Self.ninebotOfficialInstructions
    }
    private func updateNinebotStatus(_ message: String) {
        ninebotStatus.text = message
        ninebotCardStatus.text = message
    }
    private let tailingCard = UIStackView()
    private let tailingCardStatus = UILabel()
    private let tailingAddressField = UITextField()
    private let tailingStatus = StatusLabel()
    private func updateTailingStatus(_ message: String) {
        tailingStatus.text = message; tailingCardStatus.text = message
    }
    private let carLifeCard = UIStackView()
    private let airPlayCard = UIStackView()
    private let carLifeCardStatus = UILabel()
    private let airPlayCardStatus = UILabel()
    private let airPlayRoutePicker = AVRoutePickerView()
    private let airPlayRetryButton = UIButton(type: .system)
    private let browserURLLabel = UILabel()
    private let browserViewersLabel = UILabel()
    private let browserCopyButton = UIButton(type: .system)
    private let bluetoothSetupSwitch = UISwitch()
    private var needsNetworkDetails: Bool { modeControl.selectedSegmentIndex != 0 || bluetoothSetupSwitch.isOn }
    private let startButton = UIButton(type: .system)
    private weak var rideDashboard: DashboardViewController?
    private let heading = UILabel()
    private let explanation = UILabel()
    private let statusLabel = UILabel()
    private let startupHint = UILabel()
    private var startupHintTask: DispatchWorkItem?
    private var startupHintGeneration = UUID()
    private let connectionHelp = UILabel()
    private let logView = UITextView()
    private let videoSurface = H264Surface()
    private let inlineVideoContainer = UIView()
    private var inlineVideoConstraints: [NSLayoutConstraint] = []
    private lazy var pictureInPicture = CarPlayPictureInPicture(surface: videoSurface)
    private let keepAlive = BackgroundKeepAlive()
    private let keepAliveSwitch = UISwitch()
    private enum HeadUnitOutput: Int {
        // Persisted in headUnitOutputV2. Append new modes after existing values.
        case browser, carLife, airPlay, tailing, ninebot, zeeho, ninebotSeven, ninebot43, zeehoSEPlus, zeehoAE2, cfmoto5, cfmoto62, yadea
        case declaredProtocol
        var title: String {
            switch self {
            case .browser: return CWL("浏览器")
            case .carLife: return "CarLife"
            case .airPlay: return "AirPlay"
            case .ninebot43: return CWL("九号 4.3 寸")
            case .ninebot: return CWL("九号 5 寸")
            case .ninebotSeven: return CWL("九号 7 寸")
            case .tailing: return CWL("台铃 4.3 寸")
            case .zeeho: return CWL("极核 6.2 寸")
            case .zeehoSEPlus: return CWL("极核 SE+ 5/5.5 寸")
            case .zeehoAE2: return CWL("极核 AE2 Pro 5 寸")
            case .cfmoto5: return CWL("春风 5 寸")
            case .cfmoto62: return CWL("春风 6.2 寸")
            case .yadea: return CWL("雅迪仪表")
            case .declaredProtocol: return CWL("自定义仪表协议")
            }
        }
        var ninebotMode: NinebotOutput.Mode? {
            switch self {
            case .ninebot: .fiveInch
            case .ninebotSeven: .sevenInch
            case .ninebot43: .fourThreeInch
            default: nil
            }
        }
        var zeehoProfile: TailingDisplayProfile? {
            switch self {
            case .zeeho: return .zeeho62
            case .zeehoAE2: return .zeehoAE2
            case .zeehoSEPlus: return .zeehoSEPlus
            default: return nil
            }
        }
        var cfmoto: Bool { self == .cfmoto5 || self == .cfmoto62 }
        var usesInstrumentWiFi: Bool { cfmoto || self == .tailing || self == .yadea || self == .declaredProtocol || zeehoProfile != nil || ninebotMode != nil }
    }
    private var airPlayStreamID: UUID?
    private var airPlayStreamURL: URL?
    private var airPlayPlayer: AVPlayer?
    private var airPlayRouteObservation: NSKeyValueObservation?
    private var airPlayItemObservation: NSKeyValueObservation?
    private var airPlayHealthTimer: Timer?
    private var airPlayLastVideoAt: TimeInterval?
    private var airPlayWaitingSince: TimeInterval?
    private var airPlaySourceWasStale = false
    private var airPlayTimeObservation: NSKeyValueObservation?
    #if DEBUG
    private var airPlayDiagnostic = ""
    #endif
    private static let lastAirPlayDeviceKey = "lastAirPlayDeviceName"
    private var airPlayReady = false
    private let airPlayStatus = StatusLabel()
    private func updateAirPlayStatus(_ message: String) {
        airPlayStatus.text = message
        airPlayCardStatus.text = message
        airPlayRoutePicker.isUserInteractionEnabled = airPlayReady
        airPlayRoutePicker.alpha = airPlayReady ? 1 : 0.45
        if airPlayReady {
            airPlayRoutePicker.accessibilityTraits.remove(.notEnabled)
        } else {
            airPlayRoutePicker.accessibilityTraits.insert(.notEnabled)
        }
    }
    private static let builtInOutputs: [HeadUnitOutput] = [.yadea, .browser]
    private static let builtInOutputTitles = [HeadUnitOutput.yadea.title, CWL("浏览器（网络连接）")]
    private let outputModeControl = ChoiceMenu(items: ReceiverViewController.builtInOutputTitles)
    private let homeOutputModeControl = UISegmentedControl(items: [HeadUnitOutput.yadea.title, CWL("浏览器（HTTP）")])
    private let vehiclePresetStore = VehiclePresetStore()
    private var vehiclePresets: [VehiclePresetStore.Entry] = []
    private let automaticVehiclePresetUpdate = UISwitch()
    private var vehiclePresetUpdateTask: Task<Void, Never>?
    private weak var navPresetPicker: UIDocumentPickerViewController?
    private weak var vehiclePresetPicker: UIDocumentPickerViewController?
    private let declaredOutputStatus = StatusLabel()
    private static let selectedVehiclePresetKey = "selectedVehiclePreset"
    private static let vehiclePresetAutoUpdateKey = "vehiclePresetAutoUpdate"
    private static let vehiclePresetCheckDatesKey = "vehiclePresetCheckDates"

    private var importedVehicle: VehiclePreset? {
        let index = outputModeControl.selectedSegmentIndex - Self.builtInOutputs.count
        return vehiclePresets.indices.contains(index) ? vehiclePresets[index].preset : nil
    }
    private var outputMode: HeadUnitOutput {
        if importedVehicle != nil { return .declaredProtocol }
        let index = outputModeControl.selectedSegmentIndex
        return Self.builtInOutputs.indices.contains(index) ? Self.builtInOutputs[index] : .browser
    }
    private var currentOutputTitle: String { importedVehicle?.displayName ?? outputMode.title }
    private let carLifeAddressField = UITextField()
    private let carLifeStatus = StatusLabel()
    private func updateCarLifeStatus(_ message: String) {
        carLifeStatus.text = message
        carLifeCardStatus.text = message
    }
    struct DisplayPlan: Equatable {
        var width: Int; var height: Int; var fps: Int; var codec: VideoCodec; var iconWidthMM: Int
    }
    /// Local frames were dropped in the background; the display needs a new keyframe on return.
    private var skippedLocalVideo = false
    /// The session survives backgrounding through PiP or the silent keep-alive audio.
    private var canRunInBackgroundWithoutPiP: Bool {
        keepAlive.isRunning || rideDashboard?.isUpdatingLocationInBackground == true
    }
    private let fullscreenButton = UIButton(type: .system)
    private let videoActions = UIStackView()
    private let passwordStatus = StatusLabel()
    private var videoHeight: NSLayoutConstraint!
    private var fullscreenContainer: UIView?
    private var fullscreenConstraints: [NSLayoutConstraint] = []
    private var sessionHasVehicleButton = false
    private weak var fullscreenExitButton: UIButton?
    private var fullscreenFadeTimer: Timer?
    override var prefersStatusBarHidden: Bool { fullscreenContainer != nil }
    override var prefersHomeIndicatorAutoHidden: Bool { fullscreenContainer != nil }
    private var displayedVideo = false
    private var identity: AccessoryIdentity?
    private var running = false
    private static let projectURL = URL(string: "https://github.com/BanananaKK/YadaFlow")!
    private static let authorURL = URL(string: "https://v.douyin.com/Xr4PpN5nPeo/")!
    private var lines: [String] = []
    private var sessionLog: (url: URL, handle: FileHandle)?
    private var appDiagnosticLog: (url: URL, handle: FileHandle)?
    private var finishingSessionLog = false
    private let sessionLogTimestamp = ISO8601DateFormatter()
    private var sessionLogDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CarPlaySessionLogs", isDirectory: true)
    }
    private var launchedTransportTest = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        applyAppearance()
        if !running && !waitingForNetwork && !standaloneDashboardRunning {
            modeChanged()
        } else {
            refreshHomeReadinessUI()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.autoConnectIfNeeded()
        }
        scheduleVehiclePresetUpdateCheck()
        #if DEBUG
        if !launchedTransportTest, ProcessInfo.processInfo.arguments.contains("--test-same-device-transport") {
            launchedTransportTest = true
            revealSettings()
            testSameDeviceTransport()
        } else if !launchedTransportTest, ProcessInfo.processInfo.arguments.contains("--test-local-transport") {
            launchedTransportTest = true
            modeControl.selectedSegmentIndex = 1; modeChanged(); toggleReceiver()
        } else if !launchedTransportTest, let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--open-settings") {
            // Screenshots: --open-settings [display|screens|wifi|presets|vehicle|sound|output|web|log|lab|about|usage]
            launchedTransportTest = true
            revealSettings()
            let arguments = ProcessInfo.processInfo.arguments
            let pages: [String: () -> UIViewController] = [
                "display": displayPage, "screens": screensPage, "wifi": wifiPage, "presets": presetsPage,
                "vehicle": vehiclePage, "sound": soundPage, "output": headUnitPage,
                "web": headUnitPage, "log": logPage, "lab": diagnosticsPage, "about": aboutPage,
                "usage": usagePage, "https": httpsSettingsPage]
            if arguments.indices.contains(index + 1), let make = pages[arguments[index + 1]] {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    self?.settingsNavigation?.pushViewController(make(), animated: false)
                }
            }
        }
        #endif
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        do {
            appDiagnosticLog = try openLogFile(suffix: "diagnostic")
            log("App 启动 · 未连接 CarPlay 也会保存诊断")
        } catch {
            log("无法建立 App 诊断日志 · \(error.localizedDescription)")
        }
        title = nil
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemGroupedBackground
        configureTopNavigationBar()
        locationManager.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(handleAutoStartRequest),
                                               name: .carwithinAutoStart, object: nil)
        heading.font = .systemFont(ofSize: 28, weight: .bold)
        heading.numberOfLines = 0

        explanation.font = .preferredFont(forTextStyle: .body); explanation.textColor = .secondaryLabel; explanation.numberOfLines = 0
        [heading, explanation, statusLabel, connectionHelp, networkSummary].forEach { $0.adjustsFontForContentSizeCategory = true; $0.lineBreakMode = .byWordWrapping }
        statusLabel.font = .preferredFont(forTextStyle: .headline); statusLabel.numberOfLines = 0
        statusLabel.textColor = .systemBlue
        let savedName = UserDefaults.standard.string(forKey: "receiverName")
        // Earlier default names follow the rename; a name the user typed is kept.
        let legacyDefaults: Set<String> = ["tds car kit", "carplays", "carwithin"]
        let trimmedSaved = savedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmedSaved.isEmpty || legacyDefaults.contains(trimmedSaved.lowercased()) {
            nameField.text = "YadaFlow"
            UserDefaults.standard.set("YadaFlow", forKey: "receiverName")
        } else {
            nameField.text = trimmedSaved
        }
        ipField.text = ReceiverConfiguration.localIPv4Addresses().first
        let selectedPreset = WiFiPresetStore.selected()
        ssidField.text = selectedPreset?.ssid ?? UserDefaults.standard.string(forKey: "wifiSSID")
        ssidField.addTarget(self, action: #selector(networkNameChanged), for: .editingChanged)
        ssidField.addTarget(self, action: #selector(loadWiFiPassword), for: .editingDidEnd)
        channelField.text = String(Int(selectedPreset?.channel ?? UInt8(UserDefaults.standard.object(forKey: "wifiChannel") as? Int ?? 36)))
        openNetworkSwitch.isOn = selectedPreset?.isOpen ?? false
        channelField.keyboardType = .numberPad
        channelField.placeholder = CWL("默认 36，一般无需修改")
        bluetoothSetupSwitch.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        modeControl.selectedSegmentIndex = UIDevice.current.userInterfaceIdiom == .phone ? 1 : 0
        modeControl.isHidden = UIDevice.current.userInterfaceIdiom == .phone
        modeControl.setEnabled(UIDevice.current.userInterfaceIdiom == .phone, forSegmentAt: 1)
        modeControl.setEnabled(UIDevice.current.userInterfaceIdiom == .phone, forSegmentAt: 2)
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        connectionHelp.font = .preferredFont(forTextStyle: .body)
        connectionHelp.textColor = .secondaryLabel; connectionHelp.numberOfLines = 0
        receiverPicker.configuration = .bordered(); receiverPicker.showsMenuAsPrimaryAction = true
        startupHint.font = .preferredFont(forTextStyle: .footnote)
        startupHint.textColor = .secondaryLabel
        startupHint.numberOfLines = 0
        startupHint.adjustsFontForContentSizeCategory = true
        startupHint.isHidden = true

        // 已记住车机：连过一次后在这里显示自动连接状态，点一下进设置。
        let shieldIcon = UIImageView(image: UIImage(systemName: "checkmark.shield.fill"))
        shieldIcon.tintColor = .label
        shieldIcon.contentMode = .scaleAspectFit
        shieldIcon.widthAnchor.constraint(equalToConstant: 16).isActive = true
        shieldIcon.heightAnchor.constraint(equalToConstant: 16).isActive = true
        shieldIcon.setContentHuggingPriority(.required, for: .horizontal)
        rememberedTitle.font = .preferredFont(forTextStyle: .footnote)
        rememberedTitle.textColor = .label
        rememberedTitle.adjustsFontForContentSizeCategory = true
        rememberedTitle.numberOfLines = 0
        rememberedDetail.font = .preferredFont(forTextStyle: .caption2)
        rememberedDetail.textColor = .secondaryLabel
        rememberedDetail.adjustsFontForContentSizeCategory = true
        rememberedDetail.numberOfLines = 0
        let rememberedText = UIStackView(arrangedSubviews: [rememberedTitle, rememberedDetail])
        rememberedText.axis = .vertical; rememberedText.spacing = 2
        rememberedBar.addArrangedSubview(shieldIcon)
        rememberedBar.addArrangedSubview(rememberedText)
        rememberedBar.axis = .horizontal; rememberedBar.alignment = .top; rememberedBar.spacing = 10
        rememberedBar.isLayoutMarginsRelativeArrangement = true
        rememberedBar.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
        rememberedBar.backgroundColor = .secondarySystemGroupedBackground
        rememberedBar.layer.cornerRadius = 14; rememberedBar.layer.cornerCurve = .continuous
        rememberedBar.isHidden = true
        rememberedBar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(openRememberedSettings)))

        let section1Header = makeHomeSectionHeader("连接详情")
        configureContextBar()
        carPlayDashboardHint.text = CWL("CarPlay 连接后，点桌面的 YadaFlow 车辆图标打开骑行表盘，返回时继续原连接。")
        carPlayDashboardHint.font = .preferredFont(forTextStyle: .footnote)
        carPlayDashboardHint.adjustsFontForContentSizeCategory = true
        carPlayDashboardHint.textColor = .secondaryLabel
        carPlayDashboardHint.numberOfLines = 0

        var dashboardAction = UIButton.Configuration.plain()
        dashboardAction.image = UIImage(systemName: "speedometer")
        dashboardAction.imagePadding = 8
        dashboardAction.baseForegroundColor = .systemBlue
        rideDashboardButton.configuration = dashboardAction
        rideDashboardButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        rideDashboardButton.addTarget(self, action: #selector(rideDashboardButtonTapped), for: .touchUpInside)

        let section2Header = makeHomeSectionHeader(CWL("输出目标与连接"))
        let outputCard = UIStackView()
        outputCard.axis = .vertical
        outputCard.spacing = 12
        outputCard.isLayoutMarginsRelativeArrangement = true
        outputCard.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)
        outputCard.backgroundColor = .secondarySystemGroupedBackground
        outputCard.layer.cornerRadius = 14
        outputCard.layer.cornerCurve = .continuous
        homeOutputModeControl.heightAnchor.constraint(equalToConstant: 34).isActive = true
        outputCard.addArrangedSubview(homeOutputModeControl)

        let details = UIStackView(arrangedSubviews: [
            section1Header, contextBar, carPlayDashboardHint, rememberedBar, section2Header, outputCard
        ])
        details.axis = .vertical
        details.spacing = 8
        details.isHidden = true
        let connectionDisclosure = UIButton(type: .system)
        var disclosure = UIButton.Configuration.plain()
        disclosure.title = "更多连接选项"
        disclosure.baseForegroundColor = RideInk.note
        disclosure.image = UIImage(systemName: "chevron.down")
        disclosure.imagePlacement = .trailing
        disclosure.imagePadding = 6
        disclosure.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        disclosure.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { input in
            var result = input
            result.font = .preferredFont(forTextStyle: .footnote)
            return result
        }
        connectionDisclosure.configuration = disclosure
        connectionDisclosure.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        connectionDisclosure.addAction(UIAction { [weak details, weak connectionDisclosure] _ in
            guard let details else { return }
            details.isHidden.toggle()
            connectionDisclosure?.configuration?.title = details.isHidden ? "更多连接选项" : "收起连接选项"
            connectionDisclosure?.configuration?.image = UIImage(systemName: details.isHidden ? "chevron.down" : "chevron.up")
            if !details.isHidden, !UIAccessibility.isReduceMotionEnabled {
                details.alpha = 0
                UIView.animate(withDuration: 0.16) { details.alpha = 1 }
            }
        }, for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [
            makeRideHome(), rideDashboardButton, startupHint, receiverPicker, connectionDisclosure, details
        ])
        configureSettingsControls()
        refreshRideHome()
        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _: UITraitCollection) in self.applyAppearance() }
            registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _: UITraitCollection) in
                self.updateRideHomeTypography()
            }
        }
        applyAppearance()
        refreshVideoOutputSummary()

        startButton.addTarget(self, action: #selector(startButtonTapped), for: .touchUpInside)
        startButton.heightAnchor.constraint(equalToConstant: 52).isActive = true

        let browserIcon = UIImageView(image: UIImage(systemName: "safari"))
        browserIcon.tintColor = .label; browserIcon.contentMode = .scaleAspectFit
        browserIcon.widthAnchor.constraint(equalToConstant: 20).isActive = true
        let browserTitle = UILabel(); browserTitle.text = CWL("浏览器 (HTTP)")
        browserTitle.font = .preferredFont(forTextStyle: .headline); browserTitle.adjustsFontForContentSizeCategory = true
        let browserHeader = UIStackView(arrangedSubviews: [browserIcon, browserTitle])
        browserHeader.spacing = 8; browserHeader.alignment = .center
        browserModeExplanation.font = .preferredFont(forTextStyle: .footnote)
        browserModeExplanation.textColor = .secondaryLabel
        browserModeExplanation.numberOfLines = 0
        browserModeExplanation.adjustsFontForContentSizeCategory = true
        browserURLLabel.font = .monospacedSystemFont(ofSize: 14.5, weight: .semibold)
        browserURLLabel.adjustsFontSizeToFitWidth = true; browserURLLabel.minimumScaleFactor = 0.65
        browserURLLabel.textColor = .label
        browserViewersLabel.font = .preferredFont(forTextStyle: .footnote); browserViewersLabel.textColor = .secondaryLabel
        browserViewersLabel.numberOfLines = 0
        browserCopyButton.configuration = .tinted()
        browserCopyButton.configuration?.image = UIImage(systemName: "doc.on.doc")
        browserCopyButton.configuration?.imagePadding = 6
        browserCopyButton.setTitle(CWL("复制"), for: .normal)
        browserCopyButton.addTarget(self, action: #selector(copyVideoURL), for: .touchUpInside)
        browserCopyButton.setContentHuggingPriority(.required, for: .horizontal)
        browserCopyButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        let urlRow = UIStackView(arrangedSubviews: [browserURLLabel, browserCopyButton])
        urlRow.spacing = 10; urlRow.alignment = .center
        secureBrowserURLLabel.font = browserURLLabel.font
        secureBrowserURLLabel.adjustsFontSizeToFitWidth = true; secureBrowserURLLabel.minimumScaleFactor = 0.65
        secureBrowserCopyButton.configuration = .tinted()
        secureBrowserCopyButton.configuration?.image = UIImage(systemName: "doc.on.doc")
        secureBrowserCopyButton.configuration?.imagePadding = 6
        secureBrowserCopyButton.setTitle(CWL("复制"), for: .normal)
        secureBrowserCopyButton.addTarget(self, action: #selector(copySecureVideoURL), for: .touchUpInside)
        secureBrowserCopyButton.setContentHuggingPriority(.required, for: .horizontal)
        secureBrowserCopyButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        secureBrowserRow.addArrangedSubview(secureBrowserURLLabel)
        secureBrowserRow.addArrangedSubview(secureBrowserCopyButton)
        secureBrowserRow.spacing = 10; secureBrowserRow.alignment = .center
        var httpsDisclosureConfig = UIButton.Configuration.plain()
        httpsDisclosureConfig.title = CWL("HTTPS（低延迟）")
        httpsDisclosureConfig.imagePlacement = .trailing
        httpsDisclosureConfig.imagePadding = 6
        httpsDisclosureConfig.contentInsets = .zero
        secureBrowserDisclosure.configuration = httpsDisclosureConfig
        secureBrowserDisclosure.contentHorizontalAlignment = .leading
        secureBrowserDisclosure.addTarget(self, action: #selector(toggleHTTPSAddress), for: .touchUpInside)
        browserCard.axis = .vertical
        browserCard.spacing = 8
        browserCard.addArrangedSubview(browserHeader)
        browserCard.addArrangedSubview(browserModeExplanation)
        browserCard.addArrangedSubview(urlRow)
        browserCard.addArrangedSubview(secureBrowserDisclosure)
        browserCard.addArrangedSubview(secureBrowserRow)
        browserCard.addArrangedSubview(browserViewersLabel)
        outputCard.addArrangedSubview(browserCard)
        configureConnectionCard(carLifeCard, title: CWL("CarLife 连接"), symbol: "square.grid.2x2.fill", color: .systemGreen,
            instructions: CWL("让车机和 iPhone 连同一个 Wi-Fi。打开车机上的 CarLife，再启动本机 CarPlay。"),
            status: carLifeCardStatus)
        let carLifeSettings = UIButton(type: .system)
        carLifeSettings.configuration = .tinted()
        carLifeSettings.configuration?.title = CWL("连接设置")
        carLifeSettings.addAction(UIAction { [weak self] _ in self?.revealSettings(output: true) }, for: .touchUpInside)
        carLifeCard.addArrangedSubview(carLifeSettings)
        stack.addArrangedSubview(carLifeCard)

        configureConnectionCard(zeehoCard, title: "极核仪表连接", symbol: "display", color: .label,
            instructions: CWL("让 iPhone 加入极核仪表 Wi-Fi，打开仪表投屏后启动 CarPlay。"), status: zeehoCardStatus)
        let zeehoSettings = UIButton(type: .system)
        zeehoSettings.configuration = .tinted()
        zeehoSettings.configuration?.title = CWL("连接设置")
        zeehoSettings.addAction(UIAction { [weak self] _ in self?.revealSettings(output: true) }, for: .touchUpInside)
        zeehoCard.addArrangedSubview(zeehoSettings)
        stack.addArrangedSubview(zeehoCard)

        configureConnectionCard(cfmotoCard, title: "春风仪表连接", symbol: "display", color: .label,
            instructions: "让 iPhone 加入春风仪表 Wi-Fi，打开仪表投屏后启动 CarPlay。春风和极核同一套 PXC 协议（TCP 10920/10921/10922 + 10930 通知），由仪表回连后再逐帧拉画面。", status: cfmotoCardStatus)
        let cfmotoSettings = UIButton(type: .system)
        cfmotoSettings.configuration = .tinted()
        cfmotoSettings.configuration?.title = CWL("连接设置")
        cfmotoSettings.addAction(UIAction { [weak self] _ in self?.revealSettings(output: true) }, for: .touchUpInside)
        cfmotoCard.addArrangedSubview(cfmotoSettings)
        stack.addArrangedSubview(cfmotoCard)

        let yadeaIcon = UIImageView(image: UIImage(systemName: "display"))
        yadeaIcon.tintColor = .label
        yadeaIcon.contentMode = .scaleAspectFit
        yadeaIcon.widthAnchor.constraint(equalToConstant: 20).isActive = true
        let yadeaTitle = UILabel()
        yadeaTitle.text = CWL("雅迪仪表连接")
        yadeaTitle.font = .preferredFont(forTextStyle: .headline)
        yadeaTitle.adjustsFontForContentSizeCategory = true
        let yadeaConfigButton = UIButton(type: .system)
        var yadeaConfig = UIButton.Configuration.plain()
        yadeaConfig.title = CWL("配置 ›")
        yadeaConfig.contentInsets = .zero
        yadeaConfigButton.configuration = yadeaConfig
        yadeaConfigButton.setContentHuggingPriority(.required, for: .horizontal)
        yadeaConfigButton.addAction(UIAction { [weak self] _ in self?.revealSettings(output: true) }, for: .touchUpInside)
        let yadeaHeader = UIStackView(arrangedSubviews: [yadeaIcon, yadeaTitle, UIView(), yadeaConfigButton])
        yadeaHeader.axis = .horizontal
        yadeaHeader.alignment = .center
        yadeaHeader.spacing = 8
        let yadeaHelp = UILabel()
        yadeaHelp.text = CWL("先在系统 Wi-Fi 加入仪表热点，并在仪表进入投屏等待界面。")
        yadeaHelp.font = .preferredFont(forTextStyle: .footnote)
        yadeaHelp.textColor = .secondaryLabel
        yadeaHelp.numberOfLines = 0
        yadeaHelp.adjustsFontForContentSizeCategory = true
        yadeaCardStatus.font = .preferredFont(forTextStyle: .footnote)
        yadeaCardStatus.textColor = .label
        yadeaCardStatus.numberOfLines = 0
        yadeaCardStatus.adjustsFontForContentSizeCategory = true
        yadeaCard.axis = .vertical
        yadeaCard.spacing = 6
        yadeaCard.addArrangedSubview(yadeaHeader)
        yadeaCard.addArrangedSubview(yadeaHelp)
        yadeaCard.addArrangedSubview(yadeaCardStatus)
        outputCard.addArrangedSubview(yadeaCard)
        ninebotCardInstructions = configureConnectionCard(ninebotCard, title: CWL("九号仪表连接"), symbol: "display", color: .label,
            instructions: Self.ninebotFiveInstructions, status: ninebotCardStatus)
        let ninebotSettings = UIButton(type: .system)
        ninebotSettings.configuration = .tinted()
        ninebotSettings.configuration?.title = CWL("连接设置")
        ninebotSettings.addAction(UIAction { [weak self] _ in self?.revealSettings(output: true) }, for: .touchUpInside)
        ninebotCard.addArrangedSubview(ninebotSettings)
        stack.addArrangedSubview(ninebotCard)
        configureConnectionCard(tailingCard, title: CWL("台铃 4.3 寸连接"), symbol: "display", color: .systemOrange,
            instructions: CWL("iPhone 加入仪表的 Wi-Fi，打开仪表投屏，再启动本机 CarPlay。画面在仪表上显示，操作在 iPhone 上完成。"),
            status: tailingCardStatus)
        let tailingSettings = UIButton(type: .system)
        tailingSettings.configuration = .tinted()
        tailingSettings.configuration?.title = CWL("连接设置")
        tailingSettings.addAction(UIAction { [weak self] _ in self?.revealSettings(output: true) }, for: .touchUpInside)
        tailingCard.addArrangedSubview(tailingSettings)
        stack.addArrangedSubview(tailingCard)

        configureConnectionCard(airPlayCard, title: CWL("AirPlay 连接"), symbol: "airplayvideo", color: .systemBlue,
            instructions: CWL("接收设备与 iPhone 连同一 Wi-Fi。启动 CarPlay 后，可在这里选择设备。"),
            status: airPlayCardStatus)
        let routeTitle = UILabel()
        routeTitle.text = CWL("选择 AirPlay 设备")
        routeTitle.font = .preferredFont(forTextStyle: .body)
        routeTitle.adjustsFontForContentSizeCategory = true
        routeTitle.numberOfLines = 0
        airPlayRoutePicker.prioritizesVideoDevices = true
        airPlayRoutePicker.tintColor = .systemBlue
        airPlayRoutePicker.activeTintColor = .systemGreen
        airPlayRoutePicker.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.1)
        airPlayRoutePicker.layer.cornerRadius = 14
        airPlayRoutePicker.accessibilityLabel = routeTitle.text
        routeTitle.isAccessibilityElement = false
        NSLayoutConstraint.activate([
            airPlayRoutePicker.widthAnchor.constraint(equalToConstant: 44),
            airPlayRoutePicker.heightAnchor.constraint(equalToConstant: 44)
        ])
        let routeRow = UIStackView(arrangedSubviews: [routeTitle, airPlayRoutePicker])
        routeRow.alignment = .center
        routeRow.spacing = 8
        airPlayCard.addArrangedSubview(routeRow)
        airPlayRetryButton.configuration = .tinted()
        airPlayRetryButton.configuration?.title = CWL("重试 AirPlay")
        airPlayRetryButton.addAction(UIAction { [weak self] _ in self?.retryAirPlayTransport() }, for: .touchUpInside)
        airPlayRetryButton.isHidden = true
        airPlayCard.addArrangedSubview(airPlayRetryButton)
        stack.addArrangedSubview(airPlayCard)

        inlineVideoContainer.isHidden = true
        inlineVideoContainer.clipsToBounds = true
        inlineVideoContainer.layer.cornerRadius = 20
        inlineVideoContainer.layer.cornerCurve = .continuous
        videoSurface.translatesAutoresizingMaskIntoConstraints = false
        restoreInlineVideoSurface()
        videoHeight = inlineVideoContainer.heightAnchor.constraint(equalTo: inlineVideoContainer.widthAnchor,
                                                                    multiplier: displayAspectHeight)
        videoHeight.priority = .defaultLow
        videoHeight.isActive = true
        stack.addArrangedSubview(inlineVideoContainer)
        videoActions.addArrangedSubview(fullscreenButton)
        videoActions.addArrangedSubview(pictureInPictureButton)
        videoActions.axis = .horizontal; videoActions.distribution = .fillEqually; videoActions.spacing = 10
        fullscreenButton.configuration = .borderedProminent()
        fullscreenButton.setTitle(CWL("全屏显示"), for: .normal)
        fullscreenButton.setImage(UIImage(systemName: "arrow.up.left.and.arrow.down.right"), for: .normal)
        fullscreenButton.addTarget(self, action: #selector(showFullscreen), for: .touchUpInside)
        pictureInPictureButton.configuration = .bordered()
        pictureInPictureButton.setTitle(CWL("画中画"), for: .normal)
        pictureInPictureButton.setImage(UIImage(systemName: "pip.enter"), for: .normal)
        pictureInPictureButton.addTarget(self, action: #selector(startPictureInPicture), for: .touchUpInside)
        videoActions.isHidden = true
        fullscreenButton.isHidden = false; pictureInPictureButton.isHidden = false
        videoActions.tag = 8801
        stack.addArrangedSubview(videoActions)
        Self.barControls.forEach { controlBar.addArrangedSubview(makeControlButton($0)) }
        controlBar.axis = .horizontal; controlBar.distribution = .fillEqually; controlBar.spacing = 8
        controlBar.isHidden = true
        stack.addArrangedSubview(controlBar)
        logView.isEditable = false; logView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        logView.backgroundColor = .secondarySystemBackground; logView.layer.cornerRadius = 12
        logView.heightAnchor.constraint(equalToConstant: 220).isActive = true
        stack.axis = .vertical; stack.spacing = 3; stack.translatesAutoresizingMaskIntoConstraints = false
        let scroll = connectScroll
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.keyboardDismissMode = .interactive
        scroll.panGestureRecognizer.require(toFail: videoSurface.touchOwnershipGestureRecognizer)
        view.addSubview(scroll); scroll.addSubview(stack)
        let preferredWidth = stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        preferredWidth.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -5),
            stack.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            preferredWidth, stack.widthAnchor.constraint(lessThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 720)
        ])
        buildTabBar(scroll)
        receiver.onLog = { [weak self] in self?.log($0) }; bluetooth.onLog = { [weak self] in self?.log($0) }
        receiver.onControlConnected = { [weak self] in self?.sameDevice.didConnectControl() }
        receiver.onVideo = { [weak self] data, codec in
            guard let self, self.running else { return }
            if self.outputMode == .airPlay { self.airPlayLastVideoAt = ProcessInfo.processInfo.systemUptime }
            // Nothing local is visible in the background without PiP: save the decoding work.
            // The browser output is fed before this callback and keeps running.
            if (self.outputMode == .zeehoSEPlus && UIApplication.shared.applicationState != .active)
                || (UIApplication.shared.applicationState == .background && !self.pictureInPicture.canKeepSessionInBackground) {
                self.skippedLocalVideo = true; return
            }
            do {
                try self.videoSurface.enqueue(accessUnit: data, codec: codec)
                if !self.displayedVideo {
                    self.inlineVideoContainer.isHidden = false
                    self.displayedVideo = true; self.statusLabel.text = CWL("正在显示 CarPlay")
                    self.rememberVehicle()
                    self.clearStartupHint()
                    self.networkStartupTask?.cancel()
                    self.networkStartupTask = nil
                    self.videoActions.isHidden = false; self.controlBar.isHidden = false
                    self.pictureInPictureButton.isHidden = self.outputMode == .zeehoSEPlus
                    self.log(CWL("视频已送入本机显示层"))
                    if UIDevice.current.userInterfaceIdiom == .pad { self.showFullscreen() }
                    self.updatePictureInPicturePolicy()
                }
                self.pictureInPicture.sourceMayBeReady()
            } catch {
                self.statusLabel.text = CWL("视频显示异常")
                self.log(CWL("视频显示失败：{1}", [String(describing: error.localizedDescription)]))
            }
        }
        antBMS.onLog = { [weak self] in self?.log($0) }
        antBMS.onImage = { [weak self] image, configuration in
            self?.receiver.setBMSOverlay(image, configuration: configuration)
        }
        antBMS.attach(to: videoSurface)
        videoSurface.onLog = { [weak self] in self?.log($0) }
        videoSurface.onKeyframeNeeded = { [weak self] reason in
            guard let self else { return }
            if self.outputMode == .zeehoSEPlus, UIApplication.shared.applicationState != .active { return }
            // In the background without PiP nothing is drawn locally; asking for keyframes then
            // would only bloat the browser stream with repeated IDRs.
            guard UIApplication.shared.applicationState != .background || self.pictureInPicture.canKeepSessionInBackground else { return }
            self.receiver.requestKeyFrame(reason: reason)
        }
        videoSurface.onTouches = { [weak self] points in
            self?.receiver.touches(source: "local", points)
            self?.refreshFullscreenExitButton()
        }
        receiver.onZeehoState = { [weak self] message in
            guard let self, self.running, self.outputMode.zeehoProfile != nil else { return }
            self.updateZeehoStatus(message)
        }
        receiver.onCfmotoState = { [weak self] message in
            guard let self, self.running, self.outputMode.cfmoto else { return }
            self.updateCfmotoStatus(message)
        }
        receiver.onYadeaState = { [weak self] message in
            guard let self, self.running || self.standaloneDashboardRunning, self.outputMode == .yadea else { return }
            self.updateYadeaStatus(message)
        }
        receiver.onYadeaDisplayConfig = { [weak self] display in
            guard let self, self.running || self.standaloneDashboardRunning, self.outputMode == .yadea else { return }
            self.activeYadeaProfile = YadeaInstrumentProfile.negotiated(width: display.width, height: display.height)
            self.yadeaSizeStatus.text = "仪表协商：\(display.summary) · JPEG"
            self.rideDashboard?.setInstrumentProfile(self.activeYadeaProfile ?? self.selectedYadeaProfile)
            self.rideDashboard?.notifyInstrumentConnected()
        }
        receiver.onYadeaConnectionLost = { [weak self] in
            guard let self, self.outputMode == .yadea else { return }
            if self.standaloneDashboardRunning {
                self.closeRideDashboard()
                self.statusLabel.text = CWL("仪表连接已断开，骑行表盘已停止")
                return
            }
            guard self.running, self.modeControl.selectedSegmentIndex == 1 else { return }
            // Do not turn an unsuccessful first handshake into an automatic restart loop.
            let retry = self.autoConnectSwitch.isOn && self.activeYadeaProfile != nil
            self.stop()
            guard retry else { return }
            self.log(CWL("雅迪控制连接未恢复，结束旧会话并等待仪表 Wi-Fi"))
            self.pendingYadeaAutoStart = true
            self.statusLabel.text = CWL("正在等待雅迪仪表 Wi-Fi…")
            self.scheduleYadeaWiFiRetry()
        }
        receiver.onYadeaNetworkReady = { [weak self] ssid, address in
            guard let self, self.running, self.outputMode == .yadea,
                  ReceiverConfiguration.wifiIPv4Address() == address,
                  let gateway = PxcConnection.gateway(for: address) else { return }
            let defaults = UserDefaults.standard
            var gateways = defaults.dictionary(forKey: Self.yadeaWiFiGatewaysKey) ?? [:]
            gateways[ssid.trimmingCharacters(in: .whitespacesAndNewlines)] = gateway
            defaults.set(gateways, forKey: Self.yadeaWiFiGatewaysKey)
        }
        receiver.onYadeaDashboardExit = { [weak self] in
            guard let self, self.rideDashboard != nil else { return }
            self.log("车把按键关闭运动表盘")
            self.closeRideDashboard()
        }
        receiver.onYadeaDashboardToggleTheme = { [weak self] in
            guard let self, let dashboard = self.rideDashboard else { return }
            dashboard.toggleLightDark(showHUD: true)
            self.log("车把按键切换表盘配色")
        }
        receiver.onYadeaDashboardCycleStyle = { [weak self] step in
            guard let self, let dashboard = self.rideDashboard else { return }
            dashboard.cycleStyle(step: step)
            self.log("车把按键切换表盘主题")
        }
        receiver.onYadeaDashboardToggleSwitcher = { [weak self] in
            guard let self, let dashboard = self.rideDashboard else { return }
            dashboard.toggleSwitcherHUD()
        }
        receiver.onNinebotState = { [weak self] message in
            guard let self, self.running, self.outputMode.ninebotMode != nil else { return }
            self.updateNinebotStatus(message)
        }
        receiver.onTailingState = { [weak self] message in
            guard let self, self.running, self.outputMode == .tailing else { return }
            self.updateTailingStatus(message)
        }
        receiver.onDeclaredOutputState = { [weak self] message in
            guard let self, self.running, self.outputMode == .declaredProtocol else { return }
            self.declaredOutputStatus.text = message
        }
        receiver.onCarLifeState = { [weak self] message in
            guard let self, self.running, self.outputMode == .carLife else { return }
            self.updateCarLifeStatus(message)
        }
        receiver.onBrowserDisplay = { [weak self] display, viewerID in self?.browserReportedDisplay(display, viewerID: viewerID) }
        receiver.onStaleBrowserSource = { [weak self] in
            guard let self, self.running, self.outputMode == .browser, self.browserAddress != nil else { return }
            self.restartCarPlay(reason: CWL("浏览器视频源中断，正在恢复"))
        }
        receiver.onBrowserStruggling = { [weak self] peer, reason in self?.browserStruggling(peer: peer, reason: reason) }
        receiver.onCarUIRequested = { [weak self] in
            guard let self else { return }
            if self.running, self.supportsCarPlayDashboard {
                self.log("在 CarPlay 桌面点按了「运动表盘」图标")
                self.hideFullscreen()
                if self.rideDashboard == nil {
                    self.openRideDashboard()
                } else {
                    self.closeRideDashboard()
                }
                return
            }
            self.log(CWL("在 CarPlay 中点按了 YadaFlow 车辆按钮"))
            self.hideFullscreen(); self.revealSettings()
        }
        receiver.onAirPlayReady = { [weak self] id in
            guard let self, self.airPlayStreamID == id else { return }
            self.airPlayReady = true
            self.startAirPlayTransport()
        }
        receiver.onVideoOutputState = { [weak self] message in
            self?.portStatus.text = message
            self?.browserViewersLabel.text = message
            if let self, self.outputMode == .airPlay, self.running, !self.airPlayReady { self.updateAirPlayStatus(message) }
        }
        pictureInPicture.onLog = { [weak self] in self?.log($0) }
        pictureInPicture.onFailure = { [weak self] in
            guard let self, self.running else { return }
            if UIApplication.shared.applicationState == .background {
                if !self.canRunInBackgroundWithoutPiP { self.stop() }
            } else {
                self.statusLabel.text = CWL("画中画未开启，可点「画中画」重试")
            }
        }
        pictureInPicture.onStopped = { [weak self] in
            guard let self, self.running else { return }
            if UIApplication.shared.applicationState == .background {
                if !self.canRunInBackgroundWithoutPiP { self.stop() }
            } else {
                self.resumeLocalVideo()
            }
        }
        keepAlive.onLog = { [weak self] in self?.log($0) }
        pictureInPicture.onRestore = { [weak self] in
            self?.hideFullscreen()
        }
        receiver.onFailure = { [weak self] in
            guard let self else { return }
            if self.standaloneDashboardRunning {
                self.closeRideDashboard { [weak self] in
                    self?.showDashboardStartError(CWL("表盘推流失败。"))
                }
            } else {
                self.stop()
            }
        }
        bluetooth.onFailure = { [weak self] message in
            self?.stop()
            self?.statusLabel.text = message
        }
        bluetooth.onAdvertising = { [weak self] in
            guard let self, self.running else { return }
            self.statusLabel.text = CWL("蓝牙广播已开启，正在等待 iPhone")
        }
        controlBrowser.onLog = { [weak self] in self?.log($0) }
        receiverBrowser.onLog = { [weak self] in self?.log($0) }
        receiverBrowser.onTargets = { [weak self] targets in
            guard let self, !self.running, self.modeControl.selectedSegmentIndex == 2 else { return }
            if let selected = self.remoteTarget, !targets.contains(selected) { self.remoteTarget = nil }
            self.receiverPicker.isEnabled = !targets.isEmpty
            self.receiverPicker.setTitle(self.remoteTarget.map { "\($0.name) · \($0.address)" }
                ?? (targets.isEmpty ? CWL("正在搜索 iPad 接收端…") : CWL("选择 iPad 接收端")), for: .normal)
            self.receiverPicker.menu = UIMenu(children: targets.map { target in
                UIAction(title: target.name, subtitle: "\(target.address):\(target.port)") { [weak self] _ in
                    self?.remoteTarget = target
                    self?.receiverPicker.setTitle("\(target.name) · \(target.address)", for: .normal)
                }
            })
        }
        sameDevice.onStage = { [weak self] message in
            guard let self, self.running, !self.displayedVideo else { return }
            if self.modeControl.selectedSegmentIndex == 2 {
                self.statusLabel.text = CWL("正在连接 iPad…")
            } else {
                self.statusLabel.text = CWL("正在连接 CarPlay…")
                self.scheduleStartupHint()
            }
        }
        sameDevice.onLog = { [weak self] in self?.log($0) }
        sameDevice.onFinished = { [weak self] message in
            self?.stop()
            self?.statusLabel.text = message
        }
        #if DEBUG
        // Clears screens recorded by automated tests with a simulated browser.
        if ProcessInfo.processInfo.arguments.contains("--reset-car-screens") {
            CarScreenStore.screens().forEach { CarScreenStore.remove($0.key) }
            refreshScreenMenu()
        }
        #endif
        wifiPathMonitor.pathUpdateHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.refreshNetworkAddresses()
                self?.resumePendingYadeaAutoStart()
            }
        }
        wifiPathMonitor.start(queue: DispatchQueue(label: "CarWithin.wifiPath"))
        yadeaBluetooth.onChange = { [weak self] in self?.reloadVisibleSettings() }
        yadeaBluetooth.onLog = { [weak self] in self?.log($0) }
        yadeaBluetooth.onConnect = { [weak self] in self?.resumePendingYadeaAutoStart() }
        loadIdentity()
        loadWiFiPassword()
        modeChanged()
        #if targetEnvironment(macCatalyst)
        log(CWL("正在 Mac Catalyst 上运行原生 UIKit 接收端"))
        #elseif targetEnvironment(simulator)
        log(CWL("模拟器无法验证蓝牙和 CoreAccessories 真机能力"))
        #else
        log(CWL("正在 iPhone/iPad 真机上运行"))
        #endif
        NotificationCenter.default.addObserver(self, selector: #selector(willResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(becameActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(foregrounded), name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(backgrounded), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(airPlayAudioRouteChanged),
            name: AVAudioSession.routeChangeNotification, object: nil)
    }
    deinit {
        wifiPathMonitor.cancel()
        networkStartupTask?.cancel()
        yadeaWiFiRetryTimer?.invalidate()
    }

    /// Presets are listed on their own settings page; refresh it if it is open.
    private func refreshWiFiPresetMenu() { reloadVisibleSettings() }
    private func applyWiFiPreset(_ preset: WiFiPreset) {
        WiFiPresetStore.select(preset.ssid)
        ssidField.text = preset.ssid
        channelField.text = String(preset.channel)
        openNetworkSwitch.isOn = preset.isOpen
        passwordField.text = ""
        passwordLoadedForSSID = nil
        loadWiFiPassword()
        refreshWiFiPresetMenu(); refreshNetworkSummary()
    }
    private func saveCurrentWiFiPreset() -> Bool {
        let ssid = ssidField.text ?? ""
        let channelText = channelField.text ?? ""
        let channel = channelText.isEmpty ? UInt8(36) : UInt8(channelText)
        guard !ssid.isEmpty, ssid.utf8.count <= 32, let channel, (1...196).contains(channel) else {
            passwordStatus.text = CWL("请输入有效的 Wi-Fi 名称和 1–196 的兼容信道。"); return false
        }
        let password = openNetworkSwitch.isOn ? "" : (passwordField.text ?? "")
        guard openNetworkSwitch.isOn || (8...63).contains(password.utf8.count) else {
            passwordStatus.text = CWL("Wi-Fi 密码需要 8–63 字节。"); return false
        }
        do {
            try WiFiCredentials.save(password, for: ssid)
            WiFiPresetStore.upsert(ssid: ssid, channel: channel, isOpen: openNetworkSwitch.isOn)
            passwordStatus.text = WiFiCredentials.isTemporary(for: ssid)
                ? WiFiCredentials.temporaryNotice : CWL("已保存 Wi-Fi 预设“{1}”", [String(describing: ssid)])
            refreshWiFiPresetMenu()
            return true
        } catch { passwordStatus.text = CWL("保存 Wi-Fi 预设失败：{1}", [String(describing: error.localizedDescription)]); return false }
    }
    @objc private func displaySettingChanged() {
        guard !running else { return }
        saveDisplaySettings()
        updateVideoAspect()
        reloadVisibleSettings()
    }
    private func saveDisplaySettings() {
        let defaults = UserDefaults.standard
        defaults.set(resolutionControl.selectedSegmentIndex, forKey: "displayResolutionIndex")
        defaults.set(aspectRatioControl.selectedTitle, forKey: "displayAspectRatio")
        defaults.set([0, 30, 60][max(0, frameRateControl.selectedSegmentIndex)], forKey: "displayMaxFPS")
        defaults.set(["auto", "h264", "h265"][max(0, codecControl.selectedSegmentIndex)], forKey: "videoCodec")
        defaults.set(sizeModeControl.selectedSegmentIndex, forKey: "displaySizeMode")
        defaults.set(ReceiverConfiguration.iconSizes[max(0, iconSizeControl.selectedSegmentIndex)].widthMM, forKey: "widthPhysicalMM")
        defaults.set(selectedPerformance.rawValue, forKey: "browserPerformance")
        defaults.set(autoRestartSwitch.isOn, forKey: "autoRestart")
        defaults.set(showTouchesSwitch.isOn, forKey: "showTouches")
        defaults.set(carButtonSwitch.isOn, forKey: "carButton")
    }
    private var selectedPerformance: BrowserPerformance { BrowserPerformance.allCases[max(0, performanceControl.selectedSegmentIndex)] }
    private var followsCarScreen: Bool { sizeModeControl.selectedSegmentIndex == 0 }
    /// The screen CWL("跟随车机") sizes for: reported in this run, else the ticked or latest saved one.
    private var targetScreen: CarScreen? { outputMode == .browser ? reportedScreen ?? CarScreenStore.preferred() : nil }

    /// Size, frame rate and codec for the next session from the settings, the known head-unit
    /// screen and any lighter level chosen by CWL("自动重启").
    private func planDisplay(for screen: CarScreen?) -> DisplayPlan {
        if let preset = importedVehicle {
            let canvas = preset.declaredSourceCanvas
            let icon = ReceiverConfiguration.iconSizes[max(0, iconSizeControl.selectedSegmentIndex)].widthMM
            return DisplayPlan(width: canvas.width, height: canvas.height, fps: 30, codec: .h264, iconWidthMM: icon)
        }
        if outputMode == .yadea {
            let icon = ReceiverConfiguration.iconSizes[max(0, iconSizeControl.selectedSegmentIndex)].widthMM
            let profile = selectedYadeaProfile
            return DisplayPlan(width: profile.width, height: yadeaSourceHeight,
                               fps: 30, codec: .h264, iconWidthMM: icon)
        }
        if let cfmoto = cfmotoProfile {
            let icon = ReceiverConfiguration.iconSizes[max(0, iconSizeControl.selectedSegmentIndex)].widthMM
            // 按偶数对齐：H.264 4:2:0 不接受 515 这样的奇数高度。
            return DisplayPlan(width: cfmoto.encodeWidth, height: cfmoto.encodeHeight,
                               fps: cfmoto.fps, codec: .h264, iconWidthMM: icon)
        }
        if let profile = outputMode.zeehoProfile {
            let icon = ReceiverConfiguration.iconSizes[max(0, iconSizeControl.selectedSegmentIndex)].widthMM
            let size = profile == .zeehoSEPlus ? selectedZeehoCanvas.size : profile.preferredSize
            return DisplayPlan(width: size.width, height: size.height, fps: selectedZeehoFrameRate.sourceFPS,
                               codec: .h264, iconWidthMM: icon)
        }
        if let mode = outputMode.ninebotMode {
            let icon = ReceiverConfiguration.iconSizes[max(0, iconSizeControl.selectedSegmentIndex)].widthMM
            let dimensions: (Int, Int)
            switch mode {
            case .fiveInch: dimensions = (NinebotOutput.width, NinebotOutput.height)
            case .sevenInch: dimensions = (NinebotOutput.sevenInchFormat.width, NinebotOutput.sevenInchFormat.height)
            case .fourThreeInch: dimensions = (NinebotOutput.fourThreeFormat.width * 2, NinebotOutput.fourThreeFormat.height * 2)
            }
            // CarPlay advertises at least 30 FPS. NinebotOutput limits the instrument independently.
            return DisplayPlan(width: dimensions.0, height: dimensions.1, fps: 30, codec: .h264, iconWidthMM: icon)
        }
        if outputMode == .tailing {
            // CarPlay requires at least 320 per side; render 2× the instrument then downsample.
            let icon = ReceiverConfiguration.iconSizes[max(0, iconSizeControl.selectedSegmentIndex)].widthMM
            return DisplayPlan(width: 960, height: 544, fps: 30, codec: .h264, iconWidthMM: icon)
        }
        let cap = selectedResolution()
        let portrait = UIDevice.current.userInterfaceIdiom == .pad && orientationControl.selectedSegmentIndex == 1
        var width = portrait ? cap.height : cap.width, height = portrait ? cap.width : cap.height
        var capArea = cap.width * cap.height
        if lightLevel >= 2 { capArea = min(capArea, 1280 * 720) }
        // CarLife head units decode H.264 up to 1080p and usually ask for 30 FPS.
        if outputMode != .browser { capArea = min(capArea, 1920 * 1080) }
        if followsCarScreen, let screen {
            width = screen.width; height = screen.height
        }
        // Scale down, keeping the aspect ratio, to the chosen maximum area and 3840 per side.
        var scale = min(1, (Double(capArea) / Double(width * height)).squareRoot(), 3840 / Double(max(width, height)))
        if outputMode != .browser {
            scale = min(scale, 1920 / Double(width), 1080 / Double(height))
        }
        width = max(320, Int(Double(width) * scale) / 2 * 2); height = max(320, Int(Double(height) * scale) / 2 * 2)
        if !followsCarScreen, let ratio = selectedAspectRatio {
            (width, height) = ReceiverConfiguration.fixedDisplaySize(area: capArea, ratio: ratio,
                maxWidth: outputMode == .browser ? 3840 : 1920,
                maxHeight: outputMode == .browser ? 3840 : 1080)
        }
        var fps: Int
        switch frameRateControl.selectedSegmentIndex {
        case 1: fps = 30
        case 2: fps = 60
        default: fps = screen.map { (1..<45).contains($0.refreshHz) ? 30 : 60 } ?? 60
        }
        if lightLevel >= 1 { fps = min(fps, 30) }
        if outputMode != .browser { fps = min(fps, 30) }
        var codec: VideoCodec
        switch codecControl.selectedSegmentIndex {
        case 1: codec = .h264
        case 2: codec = .h265
        default: codec = screen?.supportsH265 == true ? .h265 : .h264
        }
        if outputMode != .browser { codec = .h264 }
        let defaultIconWidth = ReceiverConfiguration.iconSizes[max(0, iconSizeControl.selectedSegmentIndex)].widthMM
        let iconWidth = followsCarScreen ? screen?.iconWidthMM ?? defaultIconWidth : defaultIconWidth
        return DisplayPlan(width: width, height: height, fps: fps, codec: codec, iconWidthMM: iconWidth)
    }
    private func refreshScreenMenu() { reloadVisibleSettings() }
    private var selectedAspectRatio: ReceiverConfiguration.AspectRatio? {
        ReceiverConfiguration.aspectRatios.first { $0.title == aspectRatioControl.selectedTitle }
    }
    private func selectedResolution() -> (width: Int, height: Int) {
        let options = ReceiverConfiguration.resolutions
        let index = resolutionControl.selectedSegmentIndex
        let option = options.indices.contains(index) ? options[index] : options[ReceiverConfiguration.defaultResolutionIndex]
        return (option.width, option.height)
    }
    private func reloadVisibleSettings() {
        (settingsNavigation?.topViewController as? SettingsPageController)?.reload()
    }
    private func updateVideoAspect() {
        antBMS.aspectRatio = outputMode == .ninebotSeven ? 1024 / 600 : 848 / 480
        guard videoHeight != nil else { return }
        let plan = running ? (liveDisplay ?? planDisplay(for: targetScreen)) : planDisplay(for: targetScreen)
        let width = plan.width, height = plan.height
        videoHeight.isActive = false
        videoHeight = inlineVideoContainer.heightAnchor.constraint(equalTo: inlineVideoContainer.widthAnchor,
                                                           multiplier: CGFloat(height) / CGFloat(width))
        videoHeight.priority = .defaultLow
        videoHeight.isActive = true
    }
    @objc private func keepAliveChanged() {
        UserDefaults.standard.set(keepAliveSwitch.isOn, forKey: "backgroundKeepAlive")
        if !keepAliveSwitch.isOn { keepAlive.stop() }
        else if running, UIApplication.shared.applicationState == .active { keepAlive.start() }
    }
    @objc private func appearanceChanged() {
        UserDefaults.standard.set(appearanceControl.selectedSegmentIndex, forKey: "carPlayAppearance")
        applyAppearance()
    }
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if #unavailable(iOS 17.0) {
            if traitCollection.preferredContentSizeCategory != previousTraitCollection?.preferredContentSizeCategory {
                updateRideHomeTypography()
            }
            applyAppearance()
        }
    }
    /// Sends the wanted day/night state; the receiver keeps it for the next session too.
    private func applyAppearance() {
        // iOS flips light/dark while taking the app-switcher snapshot; ignore changes off screen.
        guard UIApplication.shared.applicationState != .background else { return }
        let choice = ReceiverConfiguration.Appearance(rawValue: appearanceControl.selectedSegmentIndex) ?? .system
        let appStyle: UIUserInterfaceStyle
        switch choice {
        case .system: appStyle = .unspecified
        case .light: appStyle = .light
        case .dark: appStyle = .dark
        }
        // The brand and status pill live in the parent navigation bar, not the home view.
        if let window = viewIfLoaded?.window, window.overrideUserInterfaceStyle != appStyle {
            window.overrideUserInterfaceStyle = appStyle
        }
        if let navigation = navigationController, navigation.overrideUserInterfaceStyle != appStyle {
            navigation.overrideUserInterfaceStyle = appStyle
            navigation.setNeedsStatusBarAppearanceUpdate()
        }
        if overrideUserInterfaceStyle != appStyle { overrideUserInterfaceStyle = appStyle }
        let night = appStyle == .dark || (appStyle == .unspecified && traitCollection.userInterfaceStyle == .dark)
        refreshRideHome()
        receiver.setNightMode(night)
        rideDashboard?.refreshSystemAppearance()
    }
    private func makeControlButton(_ control: CarPlayControl) -> UIButton {
        var configuration = UIButton.Configuration.tinted()
        configuration.image = UIImage(systemName: control.symbol)
        configuration.cornerStyle = .capsule
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
        let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            self?.receiver.press(control)
        })
        button.accessibilityLabel = control.title
        button.showsLargeContentViewer = true; button.largeContentTitle = control.title
        return button
    }
    /// The keys worth a button on a touch screen; knob up/down/select stay on keyboards.
    private static let barControls: [CarPlayControl] = [.home, .back, .siri, .previous, .playPause, .next, .hookSwitch]
    @objc private func videoOutputSettingChanged() {
        guard !running else { return }
        refreshVideoOutputSummary()
        (settingsNavigation?.topViewController as? SettingsPageController)?.refreshDetails()
    }
    @objc private func saveBrowserPorts() {
        guard !running, let browserPort else { return }
        let defaults = UserDefaults.standard
        if outputMode == .airPlay {
            defaults.set(Int(browserPort), forKey: "videoOutputPort")
            return
        }
        guard browserPortError == nil else { return }
        defaults.set(Int(browserPort), forKey: "videoOutputPort")
        if secureVideoOutputPortField.text?.isEmpty == false, let secureBrowserPort {
            defaults.set(Int(secureBrowserPort), forKey: "secureVideoOutputPort")
        } else {
            defaults.removeObject(forKey: "secureVideoOutputPort")
        }
    }
    @objc private func videoOutputToggled() {
        guard !running else { return }
        UserDefaults.standard.set(videoOutputSwitch.isOn, forKey: "videoOutputEnabled")
        refreshVideoOutputSummary()
        reloadVisibleSettings()
    }
    private var browserAddress: String? {
        ReceiverConfiguration.wifiIPv4Address()
            ?? (UIDevice.current.userInterfaceIdiom == .phone ? nil : ReceiverConfiguration.localIPv4Addresses().first)
    }
    private func portNumber(_ text: String?) -> UInt16? {
        guard let text, let port = UInt16(text), port > 0 else { return nil }
        return port
    }
    private var browserPort: UInt16? { portNumber(videoOutputPortField.text) }
    private var defaultSecurePort: UInt16 {
        guard let browserPort, browserPort < UInt16.max else { return 9889 }
        return browserPort + 1
    }
    private var secureBrowserPort: UInt16? {
        if secureVideoOutputPortField.text?.isEmpty != false { return defaultSecurePort }
        return portNumber(secureVideoOutputPortField.text)
    }
    private var browserPortError: String? {
        guard let browserPort else { return CWL("HTTP 端口请输入 1–65535。") }
        guard let secureBrowserPort else { return CWL("HTTPS 端口请输入 1–65535，或留空使用默认值。") }
        guard browserPort != secureBrowserPort else { return CWL("HTTP 和 HTTPS 端口不能相同。") }
        return nil
    }
    private var browserURL: String? {
        guard let address = browserAddress, let browserPort else { return nil }
        return "http://\(address):\(browserPort)"
    }
    private var localBrowserURL: URL? {
        browserPort.flatMap { URL(string: "http://127.0.0.1:\($0)/") }
    }
    private var secureBrowserURL: String? {
        guard let address = browserAddress, let port = secureBrowserPort, port != browserPort else { return nil }
        guard let host = HTTPSConfiguration.host(address: address) else { return nil }
        return "https://\(host):\(port)"
    }
    private func configureOutputCard(_ card: UIStackView) {
        card.axis = .vertical
        card.spacing = 10
        card.isLayoutMarginsRelativeArrangement = true
        card.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18)
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
    }

    @discardableResult
    private func configureConnectionCard(_ card: UIStackView, title: String, symbol: String, color: UIColor,
                                         instructions: String, status: UILabel) -> UILabel {
        configureOutputCard(card)
        let icon = UIImageView(image: UIImage(systemName: symbol))
        icon.tintColor = color
        icon.contentMode = .scaleAspectFit
        icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        let header = UIStackView(arrangedSubviews: [icon, titleLabel])
        header.spacing = 8; header.alignment = .center
        let help = UILabel()
        help.text = instructions
        help.font = .preferredFont(forTextStyle: .subheadline)
        status.font = .preferredFont(forTextStyle: .footnote)
        status.textColor = .secondaryLabel
        for label in [help, status] {
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
        }
        card.addArrangedSubview(header)
        card.addArrangedSubview(help)
        card.addArrangedSubview(status)
        return help
    }

    private func refreshBrowserAddressLabels() {
        browserURLLabel.text = browserURL ?? (browserPort == nil ? CWL("HTTP 端口无效") : CWL("未连接 Wi-Fi"))
        browserCopyButton.isEnabled = browserURL != nil
        secureBrowserURLLabel.text = secureBrowserURL ?? (browserPortError == nil ? CWL("未连接 Wi-Fi") : CWL("请检查 HTTPS 端口"))
        secureBrowserCopyButton.isEnabled = secureBrowserURL != nil
    }

    private func refreshVideoOutputSummary() {
        refreshRememberedState()
        videoOutputSwitch.isEnabled = !running && outputMode == .browser
        videoOutputPortField.isEnabled = !running && outputMode == .browser && videoOutputSwitch.isOn
        secureVideoOutputPortField.isEnabled = videoOutputPortField.isEnabled
        if outputMode == .airPlay {
            videoOutputPortField.isEnabled = !running
            if !running {
                updateAirPlayStatus(browserPort == nil ? CWL("播放端口请输入 1–65535。") : CWL("等待启动 CarPlay。"))
            }
        }
        secureVideoOutputPortField.placeholder = String(defaultSecurePort)
        portStatus.text = browserPortError ?? (running ? CWL("停止 CarPlay 后可修改端口。") : CWL("启动 CarPlay 后即可打开上方地址。"))
        let showsLocalOutput = modeControl.selectedSegmentIndex != 2
        zeehoCard.isHidden = !showsLocalOutput || outputMode.zeehoProfile == nil
        if !running {
            let address = usesAutomaticZeehoAddress ? "自动查找仪表 IP" : "仪表 IP：\(activeZeehoAddressField.text ?? "192.168.0.1")"
            updateZeehoStatus("等待启动 CarPlay · \(address)")
        }
        ninebotCard.isHidden = !showsLocalOutput || outputMode.ninebotMode == nil
        ninebotCardInstructions?.text = ninebotInstructions
        if !running {
            updateNinebotStatus("等待启动 CarPlay · 仪表 IP：\(activeNinebotAddressField.text ?? "")")
            if let preset = importedVehicle {
                declaredOutputStatus.text = CWL("等待启动 CarPlay · 仪表 IP：{1}", [preset.address])
            }
        }
        cfmotoCard.isHidden = !showsLocalOutput || !outputMode.cfmoto
        if !running {
            updateCfmotoStatus("等待启动 CarPlay · 仪表 IP：\(cfmotoAddressField.text?.isEmpty == false ? cfmotoAddressField.text! : "自动取网关")")
        }
        yadeaCard.isHidden = !showsLocalOutput || outputMode != .yadea
        if !running {
            let address = yadeaAddressField.text?.isEmpty == false ? yadeaAddressField.text! : CWL("自动取网关 .1")
            updateYadeaStatus(CWL("等待启动 CarPlay · 仪表 IP：{1} · 缩放 {2}%", [String(describing: address), String(describing: yadeaScalePercent)]))
        }
        tailingCard.isHidden = !showsLocalOutput || outputMode != .tailing
        if !running { updateTailingStatus(CWL("等待启动 CarPlay · 仪表 IP：{1}", [String(describing: tailingAddressField.text ?? "192.168.1.1")])) }
        carLifeCard.isHidden = !showsLocalOutput || outputMode != .carLife
        airPlayCard.isHidden = !showsLocalOutput || outputMode != .airPlay
        browserCard.isHidden = outputMode != .browser || !videoOutputSwitch.isOn
        refreshHomeReadinessUI()
        guard outputMode == .browser, videoOutputSwitch.isOn else { return }
        refreshBrowserAddressLabels()
        secureBrowserDisclosure.configuration?.image = UIImage(systemName: httpsExpanded ? "chevron.up" : "chevron.down")
        secureBrowserDisclosure.accessibilityValue = httpsExpanded ? CWL("已展开") : CWL("已折叠")
        secureBrowserRow.isHidden = !httpsExpanded
        if !running {
            browserViewersLabel.text = CWL("启动后最多 {1} 台同时观看。", [String(describing: VideoOutputServer.maximumViewers)])
        }
    }
    @objc private func toggleHTTPSAddress() {
        UserDefaults.standard.set(!httpsExpanded, forKey: httpsExpandedKey)
        refreshVideoOutputSummary()
    }
    @objc private func copyVideoURL() { copy(browserURL, button: browserCopyButton) }
    @objc private func copySecureVideoURL() { copy(secureBrowserURL, button: secureBrowserCopyButton) }
    private func copy(_ url: String?, button: UIButton) {
        guard let url else { return }
        UIPasteboard.general.string = url
        button.setTitle(CWL("已复制"), for: .normal)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { button.setTitle(CWL("复制"), for: .normal) }
    }
    @objc private func startPictureInPicture() {
        if !pictureInPicture.start() { statusLabel.text = CWL("暂时无法开启画中画") }
    }
    private var displayAspectHeight: CGFloat {
        let plan = planDisplay(for: targetScreen)
        return CGFloat(plan.height) / CGFloat(plan.width)
    }
    private func configureDisplay(_ config: inout ReceiverConfiguration) {
        let screen = targetScreen
        let plan = planDisplay(for: screen)
        config.rightHandDrive = driveControl.selectedSegmentIndex == 1
        config.width = plan.width; config.height = plan.height
        config.maxFPS = plan.fps; config.videoCodec = plan.codec
        config.widthPhysicalMM = plan.iconWidthMM
        config.browserPerformance = selectedPerformance
        config.showTouches = showTouchesSwitch.isOn
        if carButtonSwitch.isOn {
            config.oemIconPNG = customVehicleIcon ?? Self.yadaFlowYButtonIcon ?? Self.yadeaDashboardButtonIcon
            let cleanLabel = (nameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            config.oemIconLabel = (cleanLabel.isEmpty || cleanLabel.lowercased() == "carwithin") ? "YadaFlow" : String(cleanLabel.prefix(12))
        }
        let source = outputMode != .browser ? currentOutputTitle
            : followsCarScreen ? (screen.map { CWL("车机屏幕 {1}", [String(describing: $0.title)]) } ?? CWL("尚无车机屏幕，用固定分辨率")) : CWL("固定尺寸")
        log(CWL("画面计划：{1}×{2} @ {3} FPS {4}（{5}{6}）", [String(describing: plan.width), String(describing: plan.height), String(describing: plan.fps), String(describing: plan.codec.displayName), String(describing: source), String(describing: lightLevel > 0 ? CWL("，减轻档 {1}", [String(describing: lightLevel)]) : "")]))
        config.browserAudio = soundOutput == .browser && config.videoOutputPort != nil && outputMode == .browser
        if outputMode == .airPlay, config.videoOutputPort != nil { config.airPlayStreamID = UUID() }
        if let profile = outputMode.zeehoProfile {
            config.zeehoProfile = profile
            config.zeehoFrameRate = selectedZeehoFrameRate
            config.zeehoVideoMode = selectedZeehoVideoMode
            config.zeehoAutomaticAddress = usesAutomaticZeehoAddress
            config.zeehoAddress = (activeZeehoAddressField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let profile = cfmotoProfile {
            config.cfmotoAddress = (cfmotoAddressField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            config.cfmotoProfile = profile
        }
        if outputMode == .yadea {
            // 空串表示启用雅迪输出、并在连接时自动取网关 .1。
            config.yadeaAddress = (yadeaAddressField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            config.yadeaInstrumentProfile = selectedYadeaProfile
            config.yadeaDisplayArea = .saved(for: selectedYadeaProfile)
            config.yadeaScalePercent = yadeaScalePercent
            config.yadeaVerticalPercent = yadeaVerticalPercent
            config.yadeaKeyMap = yadeaKeyMapValues()
        }
        if let mode = outputMode.ninebotMode {
            config.ninebotAddress = (activeNinebotAddressField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            config.ninebotMode = mode
        }
        if outputMode == .declaredProtocol { config.declaredProtocolOutput = importedVehicle }
        if outputMode.usesInstrumentWiFi {
            let screen = view.window?.screen ?? UIScreen.main
            let orientation = view.window?.windowScene?.interfaceOrientation
            let rotation: Int
            switch orientation {
            case .landscapeLeft: rotation = 1
            case .portraitUpsideDown: rotation = 2
            case .landscapeRight: rotation = 3
            default: rotation = 0
            }
            config.tailingPhoneInfo = TailingPhoneInfo(package: Bundle.main.bundleIdentifier ?? "CarWithin",
                versionCode: Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0,
                model: UIDevice.current.model, systemVersion: UIDevice.current.systemVersion,
                width: Int(screen.bounds.width * screen.scale), height: Int(screen.bounds.height * screen.scale), rotation: rotation)
        }
        if outputMode == .tailing {
            config.tailingAddress = (tailingAddressField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        }
        config.carLifeEnabled = outputMode == .carLife
        let carLifeAddress = (carLifeAddressField.text ?? "").trimmingCharacters(in: .whitespaces)
        config.carLifeAddress = !config.carLifeEnabled || carLifeAddress.isEmpty ? nil : carLifeAddress
    }
    @objc private func toggleSettings() { revealSettings() }
    @objc private func driveChanged() {
        UserDefaults.standard.set(driveControl.selectedSegmentIndex == 1, forKey: "rightHandDrive")
    }
    @objc private func orientationChanged() {
        guard !running else { return }
        UserDefaults.standard.set(orientationControl.selectedSegmentIndex == 1, forKey: "portraitDisplay")
        updateVideoAspect()
        reloadVisibleSettings()
    }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        guard fullscreenContainer != nil, UIDevice.current.userInterfaceIdiom == .pad else { return .all }
        return orientationControl.selectedSegmentIndex == 1 ? .portrait : .landscape
    }
    @objc private func showFullscreen() {
        guard displayedVideo, fullscreenContainer == nil else { return }
        view.endEditing(true)
        NSLayoutConstraint.deactivate(inlineVideoConstraints)
        videoSurface.removeFromSuperview()
        let container = UIView(); container.backgroundColor = .black; container.translatesAutoresizingMaskIntoConstraints = false
        fullscreenContainer = container; view.addSubview(container); container.addSubview(videoSurface)
        videoSurface.translatesAutoresizingMaskIntoConstraints = false
        fullscreenConstraints = [container.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: view.trailingAnchor), container.topAnchor.constraint(equalTo: view.topAnchor),
            container.bottomAnchor.constraint(equalTo: view.bottomAnchor), videoSurface.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            videoSurface.trailingAnchor.constraint(equalTo: container.trailingAnchor), videoSurface.topAnchor.constraint(equalTo: container.topAnchor),
            videoSurface.bottomAnchor.constraint(equalTo: container.bottomAnchor)]
        NSLayoutConstraint.activate(fullscreenConstraints)
        if !sessionHasVehicleButton { addFullscreenExitButton(to: container) }
        navigationController?.setNavigationBarHidden(true, animated: false)
        setNeedsStatusBarAppearanceUpdate(); setNeedsUpdateOfHomeIndicatorAutoHidden()
        if UIDevice.current.userInterfaceIdiom == .pad {
            setNeedsUpdateOfSupportedInterfaceOrientations()
            view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: supportedInterfaceOrientations)) { [weak self] _ in
                self?.log(CWL("请把 iPad 旋转到所选方向以获得全屏画面"))
            }
        }
    }

    private func addFullscreenExitButton(to container: UIView) {
        let exit = UIButton(type: .system)
        let icon = UIImage(systemName: "arrow.down.right.and.arrow.up.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .medium))
        exit.setImage(icon, for: .normal)
        exit.tintColor = .white
        exit.backgroundColor = .clear
        exit.layer.cornerRadius = 22
        exit.layer.borderWidth = 1
        exit.layer.borderColor = UIColor.white.withAlphaComponent(0.35).cgColor
        exit.layer.shadowColor = UIColor.black.cgColor
        exit.layer.shadowOpacity = 0.8
        exit.layer.shadowRadius = 2
        exit.layer.shadowOffset = .zero
        exit.accessibilityLabel = CWL("退出全屏")
        exit.addTarget(self, action: #selector(hideFullscreen), for: .touchUpInside)
        exit.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(exit)
        fullscreenExitButton = exit

        let constraints = [
            exit.widthAnchor.constraint(equalToConstant: 44), exit.heightAnchor.constraint(equalToConstant: 44),
            exit.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor, constant: 8),
            exit.leadingAnchor.constraint(equalTo: container.safeAreaLayoutGuide.leadingAnchor, constant: 8)]
        NSLayoutConstraint.activate(constraints)
        fullscreenConstraints += constraints
        refreshFullscreenExitButton()
    }
    private func refreshFullscreenExitButton() {
        guard let exit = fullscreenExitButton else { return }
        if exit.alpha < 1 {
            UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                exit.alpha = 1
            }
        }
        if let fullscreenFadeTimer {
            fullscreenFadeTimer.fireDate = Date(timeIntervalSinceNow: 5)
            return
        }
        let timer = Timer(timeInterval: 5, repeats: false) { [weak self, weak exit] _ in
            self?.fullscreenFadeTimer = nil
            UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                exit?.alpha = 0.3
            }
        }
        fullscreenFadeTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func hideFullscreen() {
        guard let container = fullscreenContainer else { return }
        fullscreenFadeTimer?.invalidate()
        fullscreenFadeTimer = nil
        fullscreenExitButton = nil
        UIView.performWithoutAnimation {
            NSLayoutConstraint.deactivate(fullscreenConstraints)
            fullscreenConstraints = []
            videoSurface.removeFromSuperview()
            container.removeFromSuperview()
            fullscreenContainer = nil
            restoreInlineVideoSurface()
            navigationController?.setNavigationBarHidden(false, animated: false)
            setNeedsUpdateOfSupportedInterfaceOrientations()
            setNeedsStatusBarAppearanceUpdate()
            setNeedsUpdateOfHomeIndicatorAutoHidden()
            view.layoutIfNeeded()
        }
        pictureInPicture.sourceMayBeReady()
    }

    private func restoreInlineVideoSurface() {
        inlineVideoContainer.addSubview(videoSurface)
        inlineVideoConstraints = [
            videoSurface.leadingAnchor.constraint(equalTo: inlineVideoContainer.leadingAnchor),
            videoSurface.trailingAnchor.constraint(equalTo: inlineVideoContainer.trailingAnchor),
            videoSurface.topAnchor.constraint(equalTo: inlineVideoContainer.topAnchor),
            videoSurface.bottomAnchor.constraint(equalTo: inlineVideoContainer.bottomAnchor)
        ]
        NSLayoutConstraint.activate(inlineVideoConstraints)
    }

    @objc private func networkNameChanged() {
        passwordLoadedForSSID = nil
        passwordField.text = ""; openNetworkSwitch.isOn = false; passwordStatus.text = ""
        // No table rebuild while the user is typing an SSID or composing Chinese text.
        refreshNetworkSummary()
    }
    @objc private func loadWiFiPassword() {
        let ssid = ssidField.text ?? ""
        // Merely revisiting the name field must not overwrite an edited password with Keychain.
        guard passwordLoadedForSSID != ssid else { return }
        passwordLoadedForSSID = ssid
        do {
            if let saved = try WiFiCredentials.password(for: ssid) {
                passwordField.text = saved; openNetworkSwitch.isOn = saved.isEmpty
                passwordStatus.text = WiFiCredentials.isTemporary(for: ssid)
                    ? WiFiCredentials.temporaryNotice : CWL("已读取保存的 Wi-Fi 配置")
            }
        } catch {
            if (error as NSError).domain == NSOSStatusErrorDomain,
               (error as NSError).code == Int(errSecMissingEntitlement) {
                passwordStatus.text = CWL("当前签名无法读取钥匙串（-34018）。请手动输入 Wi-Fi 密码，密码仅在本次 App 运行期间保留。")
            } else { passwordStatus.text = CWL("无法读取已保存的密码，请重新输入。") }
        }
    }
    private func refreshNetworkSummary() {
        let name = ssidField.text ?? ""
        if needsNetworkDetails, !name.isEmpty {
            networkSummary.text = CWL("CarPlay Wi-Fi 预设：{1}", [String(describing: name)])
        } else if needsNetworkDetails {
            networkSummary.text = CWL("请在设置中添加或选择 Wi-Fi 预设。")
        } else {
            networkSummary.text = CWL("让两台设备连接同一个 Wi-Fi。")
        }
        refreshHomeReadinessUI()
    }
    @objc private func detectNetwork() { refreshCurrentNetwork(requestPermission: true) }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard awaitingNetworkPermission, manager.authorizationStatus != .notDetermined else { return }
        awaitingNetworkPermission = false
        guard activeWiFiForm != nil else { return }
        refreshCurrentNetwork(requestPermission: true)
    }
    private func refreshCurrentNetwork(requestPermission: Bool) {
        guard canDetectWiFiName, !running, !waitingForNetwork, !fetchingNetwork, needsNetworkDetails,
              requestPermission || (activeWiFiForm == nil && (ssidField.text ?? "").isEmpty) else { return }
        let authorization = locationManager.authorizationStatus
        if authorization == .notDetermined, requestPermission {
            awaitingNetworkPermission = true; locationManager.requestWhenInUseAuthorization(); return
        }
        guard authorization == .authorizedWhenInUse || authorization == .authorizedAlways else {
            if requestPermission {
                passwordStatus.text = CWL("可以手动填写 Wi-Fi 名称，也可允许定位后自动读取。")
                reloadVisibleSettings()
            }
            return
        }
        fetchingNetwork = true
        let previousSSID = ssidField.text
        let form = activeWiFiForm
        NEHotspotNetwork.fetchCurrent { [weak self] network in
            DispatchQueue.main.async {
                guard let self else { return }; self.fetchingNetwork = false
                guard !self.running, !self.ssidField.isFirstResponder, !self.passwordField.isFirstResponder,
                      self.ssidField.text == previousSSID, self.activeWiFiForm == form, !self.waitingForNetwork else { return }
                guard let network else {
                    if requestPermission {
                        self.passwordStatus.text = CWL("无法读取 Wi-Fi 名称，请手动填写。")
                        self.reloadVisibleSettings()
                    }
                    return
                }
                if self.ssidField.text != network.ssid {
                    self.ssidField.text = network.ssid; self.networkNameChanged(); self.loadWiFiPassword()
                }
                self.refreshNetworkSummary()
                if requestPermission { self.reloadVisibleSettings() }
            }
        }
    }
    @objc private func forgetWiFiPassword() {
        let ssid = ssidField.text ?? ""
        guard !ssid.isEmpty else { return }
        do {
            try WiFiCredentials.forget(ssid)
            WiFiPresetStore.remove(ssid)
            if let next = WiFiPresetStore.selected() { applyWiFiPreset(next) }
            else {
                ssidField.text = ""; passwordField.text = ""; channelField.text = "36"; openNetworkSwitch.isOn = false
                passwordLoadedForSSID = nil
                refreshWiFiPresetMenu(); refreshNetworkSummary()
            }
            passwordStatus.text = CWL("已删除 Wi-Fi 预设“{1}”", [String(describing: ssid)])
        } catch { passwordStatus.text = CWL("无法删除 Wi-Fi 预设：{1}", [String(describing: error.localizedDescription)]) }
    }
    private func saveSettings(_ config: ReceiverConfiguration) -> Bool {
        do { if needsNetworkDetails { try WiFiCredentials.save(config.password, for: config.ssid) } }
        catch { statusLabel.text = CWL("无法安全保存 Wi-Fi 密码，请重试。"); return false }
        if needsNetworkDetails {
            passwordStatus.text = WiFiCredentials.savedMessage(for: config.ssid)
            UserDefaults.standard.set(config.ssid, forKey: "wifiSSID")
            UserDefaults.standard.set(Int(config.wifiChannel), forKey: "wifiChannel")
            WiFiPresetStore.upsert(ssid: config.ssid, channel: config.wifiChannel, isOpen: openNetworkSwitch.isOn)
            refreshWiFiPresetMenu()
        }
        audioSettingChanged()
        UserDefaults.standard.set(resolutionControl.selectedSegmentIndex, forKey: "displayResolutionIndex")
        saveDisplaySettings()
        UserDefaults.standard.set(pictureInPictureTiming.selectedSegmentIndex != 0, forKey: "pictureInPictureEnabled")
        UserDefaults.standard.set(pictureInPictureTiming.selectedSegmentIndex, forKey: "pictureInPictureTiming")
        UserDefaults.standard.set(videoOutputSwitch.isOn, forKey: "videoOutputEnabled")
        saveHeadUnitOutput()
        if config.videoOutputPort != nil { saveBrowserPorts() }
        if modeControl.selectedSegmentIndex != 2 { UserDefaults.standard.set(config.name, forKey: "receiverName") }
        return true
    }
    #if DEBUG
    @objc private func testSameDeviceTransport() {
        guard !running else {
            statusLabel.text = CWL("请先停止 CarPlay，再测试本机传输。")
            saveTransportProbeResult(CWL("blocked: CarPlay 正在运行"))
            return
        }
        transportProbe.stop()
        do {
            let identifier = "CarWithin-Transport-Probe-\(UUID().uuidString)"
            try transportProbe.start(withIdentifier: identifier, transportType: 2)
            statusLabel.text = CWL("本机传输能力可用")
            log(CWL("CoreAccessories 已创建并发布 protocol-4 iAP2 endpoint"))
            saveTransportProbeResult(CWL("success: CoreAccessories 已发布 protocol-4 iAP2 endpoint"))
        } catch {
            statusLabel.text = CWL("本机传输能力不可用")
            log(CWL("CoreAccessories 传输测试失败：{1}", [String(describing: error.localizedDescription)]))
            saveTransportProbeResult("failure: \(error.localizedDescription)")
        }
        transportProbe.stop()
    }
    private func saveTransportProbeResult(_ result: String) {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let value = "\(ISO8601DateFormatter().string(from: Date()))\n\(result)\n"
        do {
            try value.write(to: documents.appendingPathComponent("transport-probe.txt"), atomically: true, encoding: .utf8)
        } catch {
            log(CWL("无法保存传输测试结果：{1}", [String(describing: error.localizedDescription)]))
        }
    }
    #endif
    private func loadIdentity() {
        let importing = ProcessInfo.processInfo.arguments.contains("--import-mfi-identity")
        do {
            if importing {
                identity = try AccessoryIdentityStore.importFromDocuments()
                log(CWL("MFi 身份验证通过并已保存到本机 Keychain"))
                saveIdentityImportResult(CWL("success: MFi 身份已验证并保存到 Keychain"))
            } else if let keychainIdentity = try? AccessoryIdentityStore.load() {
                identity = keychainIdentity
                log(CWL("已从 Keychain 载入 MFi 身份，ECDSA 自检通过"))
            } else {
                identity = try AccessoryIdentityStore.loadFromBundle()
                log(CWL("已从内置资源载入 MFi 身份，ECDSA 自检通过"))
            }
            statusLabel.text = CWL("可以开始连接")
        } catch {
            identity = nil
            statusLabel.text = CWL("尚未导入有效的 MFi 身份")
            log(CWL("请通过 Documents/IdentityImport 导入 certificate.p7b、leaf.cer 和 private.x963。错误：{1}", [String(describing: error.localizedDescription)]))
            if importing { saveIdentityImportResult("failure: \(error.localizedDescription)") }
        }
    }
    private func saveIdentityImportResult(_ result: String) {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let value = "\(ISO8601DateFormatter().string(from: Date()))\n\(result)\n"
        do {
            try value.write(to: documents.appendingPathComponent("identity-import-result.txt"), atomically: true, encoding: .utf8)
        } catch {
            log(CWL("无法保存身份导入结果：{1}", [String(describing: error.localizedDescription)]))
        }
    }
    private var supportsCarPlayDashboard: Bool {
        modeControl.selectedSegmentIndex == 1 && (outputMode == .yadea || outputMode == .browser)
    }

    @objc private func rideDashboardButtonTapped() {
        if running {
            openRideDashboard()
            return
        }
        guard !waitingForNetwork, !standaloneDashboardRunning else { return }
        didAutoConnect = true
        pendingYadeaAutoStart = false
        startStandaloneRideDashboard()
    }

    private func openRideDashboard() {
        guard running, supportsCarPlayDashboard, rideDashboard == nil, presentedViewController == nil else { return }
        if yadeaCalibrationSwitch.isOn {
            yadeaCalibrationSwitch.isOn = false
            receiver.setYadeaCalibrationEnabled(false)
        }

        let dashboard = DashboardViewController(
            frameRate: 10,
            instrumentProfile: outputMode == .yadea ? (activeYadeaProfile ?? selectedYadeaProfile) : .fiveInch,
            style: DashboardStyle.fromSegmentIndex(yadeaDashboardStyleControl.selectedSegmentIndex),
            themeMode: DashboardThemeMode(rawValue: yadeaDashboardThemeControl.selectedSegmentIndex) ?? .saved,
            systemIsLight: { [weak self] in
                (self?.traitCollection.userInterfaceStyle ?? .dark) != .dark
            },
            onThemeChanged: { [weak self] mode in
                self?.yadeaDashboardThemeControl.selectedSegmentIndex = mode.rawValue
            },
            onStyleChanged: { [weak self] style in
                self?.yadeaDashboardStyleControl.selectedSegmentIndex = style.segmentIndex
            },
            bmsReading: { [weak self] in self?.antBMS.freshReading },
            onLog: { [weak self] in self?.log($0) },
            onFrame: { [weak self] image, nativeLayout, deadline in
                self?.receiver.displayYadeaDashboard(image, nativeLayout: nativeLayout, validUntil: deadline)
            },
            onStop: { [weak self] in
                self?.closeRideDashboard()
            }
        )
        rideDashboard = dashboard
        dashboard.modalPresentationStyle = .fullScreen
        dashboard.updateStatus("点按手机预览或下方按钮返回 CarPlay")
        present(dashboard, animated: true)
    }

    private func startStandaloneRideDashboard() {
        guard rideDashboard == nil, presentedViewController == nil, !finishingSessionLog else { return }
        let usesBrowser = outputMode == .browser
        if outputMode == .yadea {
            let target = (yadeaAddressField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let local = ReceiverConfiguration.wifiIPv4Address(),
                  !target.isEmpty || PxcConnection.gateway(for: local) != nil else {
                showDashboardStartError(CWL("请先加入仪表热点，并检查输出设置中的仪表 IP。"))
                return
            }
            let profile = activeYadeaProfile ?? selectedYadeaProfile
            receiver.startYadeaDashboardOnly(
                localAddress: local,
                targetAddress: target,
                keyMap: yadeaKeyMapValues(),
                profile: profile,
                displayArea: .saved(for: profile),
                scalePercent: yadeaScalePercent,
                verticalPercent: yadeaVerticalPercent
            )
        } else if usesBrowser {
            guard browserAddress != nil else {
                showDashboardStartError(CWL("请先连接 Wi-Fi。"))
                return
            }
            if let error = browserPortError {
                showDashboardStartError(error)
                return
            }
            guard let port = browserPort else { return }
            receiver.startBrowserDashboardOnly(port: port, securePort: secureBrowserPort)
        } else {
            showDashboardStartError(CWL("请为骑行表盘选择雅迪仪表或浏览器输出。"))
            return
        }
        standaloneDashboardRunning = true
        refreshHomeReadinessUI()
        let dashboard = DashboardViewController(
            frameRate: 10,
            instrumentProfile: outputMode == .yadea ? (activeYadeaProfile ?? selectedYadeaProfile) : .fiveInch,
            style: DashboardStyle.fromSegmentIndex(yadeaDashboardStyleControl.selectedSegmentIndex),
            themeMode: DashboardThemeMode(rawValue: yadeaDashboardThemeControl.selectedSegmentIndex) ?? .saved,
            systemIsLight: { [weak self] in
                (self?.traitCollection.userInterfaceStyle ?? .dark) != .dark
            },
            onThemeChanged: { [weak self] mode in
                self?.yadeaDashboardThemeControl.selectedSegmentIndex = mode.rawValue
            },
            onStyleChanged: { [weak self] style in
                self?.yadeaDashboardStyleControl.selectedSegmentIndex = style.segmentIndex
            },
            bmsReading: { [weak self] in self?.antBMS.freshReading },
            onLog: { [weak self] in self?.log($0) },
            closeButtonTitle: CWL("退出骑行表盘"),
            onFrame: { [weak self] image, nativeLayout, deadline in
                if usesBrowser {
                    self?.receiver.displayBrowserDashboard(image)
                } else {
                    self?.receiver.displayYadeaDashboard(image, nativeLayout: nativeLayout, validUntil: deadline)
                }
            },
            onStop: { [weak self] in
                self?.closeRideDashboard()
            }
        )
        rideDashboard = dashboard
        dashboard.modalPresentationStyle = .fullScreen
        dashboard.updateStatus(usesBrowser ? (browserURL ?? "") : "骑行表盘运行中 · 点按预览或返回退出")
        present(dashboard, animated: true)
    }

    private func showDashboardStartError(_ message: String) {
        alert(CWL("连接异常"), message)
    }

    private func closeRideDashboard(completion: (() -> Void)? = nil) {
        guard let rideDashboard else { return }
        rideDashboard.endProjectionSession()
        receiver.displayYadeaDashboard(nil)
        if standaloneDashboardRunning {
            standaloneDashboardRunning = false
            activeYadeaProfile = nil
            refreshYadeaSizeLabel()
            receiver.stop()
        }
        rideDashboard.dismiss(animated: UIApplication.shared.applicationState == .active, completion: completion)
        self.rideDashboard = nil
        refreshHomeReadinessUI()
    }

    @objc private func startButtonTapped() {
        didAutoConnect = true
        if standaloneDashboardRunning {
            closeRideDashboard()
            return
        }
        pendingYadeaAutoStart = false
        switch currentHomeReadinessState() {
        case .needsWifiPreset:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            presentWiFiPresetSheet()
        case .ready:
            toggleReceiver()
        case .connecting, .running:
            yadeaBluetooth.stop()
            stop()
        }
    }

    private var skipWiFiMismatchCheckOnce = false

    private func toggleReceiver() {
        guard rideDashboard == nil else { return }
        guard !finishingSessionLog else { return }
        if running || waitingForNetwork { stop(); return }
        if !restartingAutomatically { networkRestartCount = 0 }
        clearStartupHint()
        view.endEditing(true)
        refreshNetworkAddresses()
        let channel = UInt8(channelField.text ?? "") ?? 36
        guard (1...196).contains(channel) else {
            revealSettings(); statusLabel.text = CWL("兼容信道请输入 1–196，或留空使用默认值 36。"); return
        }
        let outputPort: UInt16?
        let httpsPort: UInt16?
        if outputMode == .browser && videoOutputSwitch.isOn {
            if let error = browserPortError {
                statusLabel.text = error
                revealSettings(output: true)
                return
            }
            outputPort = browserPort
            httpsPort = secureBrowserPort
        } else if outputMode == .airPlay {
            guard let browserPort else {
                revealSettings(output: true)
                return
            }
            outputPort = browserPort
            httpsPort = nil
        } else {
            outputPort = nil
            httpsPort = nil
        }
        guard !needsNetworkDetails || openNetworkSwitch.isOn || !(passwordField.text ?? "").isEmpty else {
            statusLabel.text = CWL("请输入 Wi-Fi 密码；开放网络请选择“无密码”。")
            revealSettings(wifi: true); return
        }
        let password = !needsNetworkDetails || openNetworkSwitch.isOn ? "" : (passwordField.text ?? "")
        if modeControl.selectedSegmentIndex == 2 {
            guard let identity, let target = remoteTarget else {
                statusLabel.text = CWL("请先选择 iPad 接收端，并确保两台设备位于同一 Wi-Fi。"); return
            }
            let config = ReceiverConfiguration(name: target.name, address: target.address,
                ssid: ssidField.text ?? "", password: password, port: target.port,
                wifiChannel: channel, audioEnabled: false, videoOutputPort: nil, deviceID: target.deviceID)
            do { try config.validate(requiresLocalAddress: false) } catch {
                revealSettings(); statusLabel.text = error.localizedDescription; return
            }
            guard saveSettings(config) else { return }
            beginSessionLog("iPad 连接")
            if keepAliveSwitch.isOn { keepAlive.start() }
            view.endEditing(true); running = true; modeControl.isEnabled = false; setEditing(false)
            receiverPicker.isEnabled = false; receiverBrowser.stop()
            UIApplication.shared.isIdleTimerDisabled = true
            log(CWL("正在请求把本机 CarPlay 投送到 {1}（{2}:{3}）", [String(describing: target.name), String(describing: target.address), String(describing: target.port)]))
            sameDevice.start(configuration: config, identity: identity, expectsLocalControl: false)
            return
        }
        if modeControl.selectedSegmentIndex == 1 {
            guard let identity else { return }
            guard let address = localCarPlayAddress else { waitForLocalNetwork(); return }
            let configuredSSID = (ssidField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !restartingAutomatically && !skipWiFiMismatchCheckOnce && outputMode == .browser && !configuredSSID.isEmpty {
                NEHotspotNetwork.fetchCurrent { [weak self] network in
                    DispatchQueue.main.async {
                        guard let self, !self.running, !self.waitingForNetwork else { return }
                        if let currentSSID = network?.ssid, !currentSSID.isEmpty, currentSSID != configuredSSID {
                            let alert = UIAlertController(
                                title: CWL("Wi-Fi 预设与当前网络不一致"),
                                message: "手机当前连接的是「\(currentSSID)」，但 Wi-Fi 预设选的是「\(configuredSSID)」。直接启动会导致 iPhone 断开当前 Wi-Fi。\n\n请先在「设置 › 我的车辆」中选择「\(currentSSID)」并填写准确密码。",
                                preferredStyle: .alert
                            )
                            alert.addAction(UIAlertAction(title: CWL("去选择 Wi-Fi 预设"), style: .default) { [weak self] _ in
                                self?.revealSettings(wifi: true)
                            })
                            alert.addAction(UIAlertAction(title: CWL("仍要启动"), style: .destructive) { [weak self] _ in
                                guard let self else { return }
                                self.skipWiFiMismatchCheckOnce = true
                                self.toggleReceiver()
                            })
                            alert.addAction(UIAlertAction(title: CWL("取消"), style: .cancel))
                            self.present(alert, animated: true)
                        } else {
                            self.skipWiFiMismatchCheckOnce = true
                            self.toggleReceiver()
                        }
                    }
                }
                return
            }
            skipWiFiMismatchCheckOnce = false
            var config = ReceiverConfiguration(name: nameField.text ?? "YadaFlow", address: address,
                ssid: ssidField.text ?? "", password: password, wifiChannel: channel, audioEnabled: soundOutput != .phone,
                videoOutputPort: outputPort, secureVideoOutputPort: httpsPort,
                deviceID: ReceiverConfiguration.persistentDeviceID())
            if !restartingAutomatically { autoRestarts = 0; lightLevel = 0; reportedScreen = nil; primaryViewer = nil }
            configureDisplay(&config)
            do { try config.validate() } catch {
                log(CWL("无法启动本机 CarPlay：{1}", [String(describing: error.localizedDescription)]))
                revealSettings(); statusLabel.text = error.localizedDescription; return
            }
            liveDisplay = DisplayPlan(width: config.width, height: config.height, fps: config.maxFPS,
                                      codec: config.videoCodec, iconWidthMM: config.widthPhysicalMM)
            updateVideoAspect()
            guard saveSettings(config) else { return }
            beginSessionLog("本机 CarPlay")
            sessionHasVehicleButton = CarPlayInfo.vehicleButtonSize(in: config) != nil
            // Activate while foregrounded, before the virtual CarPlay route is selected.
            // Waiting until willResignActive can fail to acquire an audio session on CarAudio.
            if keepAliveSwitch.isOn { keepAlive.start() }
            view.endEditing(true)
            running = true; modeControl.isEnabled = false; setEditing(false)
            statusLabel.text = CWL("正在启动本机 CarPlay…")
            UIApplication.shared.isIdleTimerDisabled = true
            let startupID = UUID()
            localStartupID = startupID
            receiver.onListening = { [weak self] port in
                guard let self, self.running, self.localStartupID == startupID else { return }
                var live = config; live.port = port
                self.controlBrowser.start()
                self.sameDevice.start(configuration: live, identity: identity)
            }
            prepareExternalOutput(configuration: config)
            receiver.start(configuration: config, identity: identity, preferredViewer: primaryViewer)
            watchStartupAddress(address)
            return
        }
        guard let identity else { return }
        let addresses = ReceiverConfiguration.localIPv4Addresses()
        if !addresses.contains(ipField.text ?? "") { ipField.text = browserAddress ?? addresses.first }
        var config = ReceiverConfiguration(name: nameField.text ?? "YadaFlow", address: ipField.text ?? "",
            ssid: ssidField.text ?? "", password: password, wifiChannel: channel, audioEnabled: soundOutput != .phone,
            videoOutputPort: outputPort, secureVideoOutputPort: httpsPort,
            deviceID: ReceiverConfiguration.persistentDeviceID())
        configureDisplay(&config)
        do { try config.validate(requiresWiFiCredentials: needsNetworkDetails) } catch {
            statusLabel.text = error.localizedDescription
            log(CWL("无法启动：{1}", [String(describing: error.localizedDescription)]))
            revealSettings(wifi: config.ssid.isEmpty)
            return
        }
        guard saveSettings(config) else { return }
        beginSessionLog("CarPlay 接收")
        sessionHasVehicleButton = CarPlayInfo.vehicleButtonSize(in: config) != nil
        if keepAliveSwitch.isOn { keepAlive.start() }
        view.endEditing(true)
        running = true; modeControl.isEnabled = false; setEditing(false)
        UIApplication.shared.isIdleTimerDisabled = true; statusLabel.text = CWL("正在启动接收服务…")
        receiver.onListening = { [weak self] port in
            guard let self, self.running else { return }
            var live = config; live.port = port
            self.statusLabel.text = CWL("正在等待 iPhone 连接")
            if self.bluetoothSetupSwitch.isOn { self.bluetooth.start(configuration: live) }
        }
        prepareExternalOutput(configuration: config)
        receiver.start(configuration: config, identity: identity)
    }
    private var localCarPlayAddress: String? {
        outputMode.usesInstrumentWiFi ? ReceiverConfiguration.wifiIPv4Address() : browserAddress
    }

    private func refreshNetworkAddresses() {
        refreshBrowserAddressLabels()
    }

    private func readyYadeaWiFiAddress() async -> String? {
        guard let address = ReceiverConfiguration.wifiIPv4Address() else { return nil }
        let ssid = (ssidField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !ssid.isEmpty, canDetectWiFiName {
            let currentSSID: String? = await withCheckedContinuation { continuation in
                NEHotspotNetwork.fetchCurrent { continuation.resume(returning: $0?.ssid) }
            }
            guard ReceiverConfiguration.wifiIPv4Address() == address else { return nil }
            if let currentSSID { return currentSSID == ssid ? address : nil }
        }
        let configuredAddress = (yadeaAddressField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let learnedGateways = UserDefaults.standard.dictionary(forKey: Self.yadeaWiFiGatewaysKey)
        let expectedGateway = configuredAddress.isEmpty
            ? learnedGateways?[ssid] as? String
            : PxcConnection.gateway(for: configuredAddress)
        guard let expectedGateway, PxcConnection.gateway(for: address) == expectedGateway else { return nil }
        return address
    }

    private func waitForLocalNetwork(requireYadeaWiFi: Bool = false) {
        guard !running, !waitingForNetwork, !finishingSessionLog else { return }
        waitingForNetwork = true
        modeControl.isEnabled = false
        setEditing(false)
        statusLabel.text = requireYadeaWiFi ? CWL("正在等待雅迪仪表 Wi-Fi…") : CWL("正在等待 Wi-Fi 分配 IP 地址…")
        networkStartupTask?.cancel()
        networkStartupTask = Task { [weak self] in
            let startedAt = ProcessInfo.processInfo.systemUptime
            let sampleInterval: UInt64 = requireYadeaWiFi ? 250_000_000 : 500_000_000
            var candidate: String?
            // 雅迪立即检查一次，随后每 250 ms 检查，保留 30 秒的等待窗口。
            for attempt in 0..<(requireYadeaWiFi ? 121 : 20) {
                if !requireYadeaWiFi || attempt > 0 {
                    try? await Task.sleep(nanoseconds: sampleInterval)
                }
                guard !Task.isCancelled, let self else { return }
                let address = requireYadeaWiFi ? await self.readyYadeaWiFiAddress() : self.localCarPlayAddress
                guard !Task.isCancelled, self.waitingForNetwork else { return }
                if let address, address == candidate, UIApplication.shared.applicationState == .active {
                    if requireYadeaWiFi {
                        self.pendingYadeaAutoStart = false
                        let elapsedMilliseconds = Int((ProcessInfo.processInfo.systemUptime - startedAt) * 1_000)
                        self.log("\(CWL("雅迪仪表 Wi-Fi 已就绪，自动启动本机 CarPlay")) · \(elapsedMilliseconds) ms")
                    }
                    self.waitingForNetwork = false
                    self.modeControl.isEnabled = true
                    self.setEditing(true)
                    self.restartingAutomatically = self.networkRestartCount > 0
                    self.toggleReceiver()
                    self.restartingAutomatically = false
                    return
                }
                candidate = address
            }
            guard !Task.isCancelled, let self, self.waitingForNetwork else { return }
            self.stop()
            self.statusLabel.text = requireYadeaWiFi
                ? CWL("仪表 Wi-Fi 就绪后将继续自动连接。首次使用请手动启动一次。")
                : CWL("未获得 Wi-Fi 地址。请连接正确的 Wi-Fi 后重试。")
            if requireYadeaWiFi {
                self.log(CWL("雅迪仪表 Wi-Fi 尚未就绪，保留自动启动请求"))
                self.scheduleYadeaWiFiRetry()
            }
        }
    }

    private func watchStartupAddress(_ initialAddress: String) {
        networkStartupTask?.cancel()
        networkStartupTask = Task { [weak self] in
            var candidate: String?
            var stableSamples = 0
            var lostAddress = false
            for _ in 0..<90 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled, let self, self.running, !self.displayedVideo else { return }
                let address = self.localCarPlayAddress
                self.refreshNetworkAddresses()
                if address == nil { lostAddress = true }
                if address != candidate { candidate = address; stableSamples = 0 }
                stableSamples += 1
                guard let address, address != initialAddress || lostAddress, stableSamples >= 3,
                      self.networkRestartCount < 2, UIApplication.shared.applicationState == .active else { continue }
                self.networkRestartCount += 1
                self.log(CWL("启动期间 Wi-Fi 已切换或恢复，使用当前地址重新连接 CarPlay"))
                self.stop()
                self.restartingAutomatically = true
                self.toggleReceiver()
                self.restartingAutomatically = false
                return
            }
        }
    }

    private func stop() {
        closeRideDashboard()
        activeYadeaProfile = nil
        yadeaCalibrationSwitch.isOn = false
        refreshYadeaSizeLabel()
        localStartupID = nil
        networkStartupTask?.cancel()
        networkStartupTask = nil
        waitingForNetwork = false
        clearStartupHint()
        airPlayReady = false
        airPlayItemObservation = nil
        airPlayRouteObservation = nil
        airPlayTimeObservation = nil
        airPlayHealthTimer?.invalidate(); airPlayHealthTimer = nil
        airPlayLastVideoAt = nil; airPlayWaitingSince = nil
        airPlaySourceWasStale = false
        airPlayPlayer?.pause()
        airPlayPlayer?.replaceCurrentItem(with: nil)
        airPlayPlayer?.allowsExternalPlayback = false
        airPlayPlayer = nil
        airPlayStreamID = nil; airPlayStreamURL = nil
        airPlayRetryButton.isHidden = true
        updateAirPlayStatus(CWL("等待启动 CarPlay。"))
        updateCarLifeStatus(CWL("等待启动 CarPlay。"))
        running = false
        sessionHasVehicleButton = false
        screenAdaptation?.cancel(); screenAdaptation = nil
        reportedScreen = nil; primaryViewer = nil; pendingRestartReason = nil
        pictureInPicture.stop(); keepAlive.stop(); skippedLocalVideo = false
        hideFullscreen(); videoActions.isHidden = true; controlBar.isHidden = true
        displayedVideo = false; didRequestImmediatePiP = false
        videoSurface.reset(); inlineVideoContainer.isHidden = true
        receiver.onListening = nil; bluetooth.stop(); sameDevice.stop(); controlBrowser.stop()
        if sessionLog != nil, !finishingSessionLog {
            finishingSessionLog = true
            receiver.stop { [weak self] in self?.finishSessionLog() }
        } else {
            receiver.stop()
        }
        receiverBrowser.stop()
        modeControl.isEnabled = true
        UIApplication.shared.isIdleTimerDisabled = false; setEditing(true)
        modeChanged()
        statusLabel.text = identity == nil ? CWL("需要导入 MFi 身份") : CWL("已停止")
        log(CWL("CarPlay 接收已停止"))
        scheduleVehiclePresetUpdateCheck()
    }

    private func clearStartupHint() {
        startupHintTask?.cancel()
        startupHintTask = nil
        startupHintGeneration = UUID()
        startupHint.text = nil
        startupHint.isHidden = true
    }

    private func scheduleStartupHint() {
        guard modeControl.selectedSegmentIndex == 1, startupHintTask == nil else { return }
        let generation = startupHintGeneration
        let task = DispatchWorkItem { [weak self] in
            guard let self, self.startupHintGeneration == generation, self.running,
                  !self.displayedVideo, self.modeControl.selectedSegmentIndex == 1 else { return }
            self.startupHint.text = CWL("连接较久时，可尝试在系统设置中关闭再打开 Wi-Fi。当前仍在继续连接。")
            self.startupHint.isHidden = false
        }
        startupHintTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: task)
    }
    @objc private func modeChanged() {
        if UIDevice.current.userInterfaceIdiom == .phone { modeControl.selectedSegmentIndex = 1 }
        UserDefaults.standard.set(modeControl.selectedSegmentIndex, forKey: "connectionMode")
        let local = modeControl.selectedSegmentIndex == 1
        let remote = modeControl.selectedSegmentIndex == 2
        receiverBrowser.stop(); remoteTarget = nil
        receiverPicker.isHidden = !remote
        if remote {
            receiverPicker.menu = nil; receiverPicker.isEnabled = false
            receiverPicker.setTitle(CWL("正在搜索 iPad 接收端…"), for: .normal)
            receiverBrowser.start()
        }
        let title = remote ? CWL("连接到 iPad") : local ? CWL("本机 CarPlay") : CWL("CarPlay 接收屏")
        heading.text = title
        explanation.text = remote ? CWL("选择一台 iPad，把这台 iPhone 的 CarPlay 投送到它的屏幕。")
            : local ? CWL("无需外接盒子，直接在这台 iPhone 上启动并显示 CarPlay。") : CWL("接收另一台 iPhone 的导航、音乐和触控画面。")
        connectionHelp.text = remote
            ? CWL("让 iPhone 和 iPad 连接同一个 Wi-Fi。")
            : local ? CWL("先在系统设置连接 Wi-Fi，再在 YadaFlow 选择对应预设。")
            : CWL("先启动此接收屏，再从另一台 iPhone 发起连接。")
        refreshNetworkSummary()
        refreshVideoOutputSummary()
        statusLabel.text = identity == nil ? CWL("需要导入 MFi 身份") : remote ? CWL("请选择接收端") : CWL("准备就绪")
        refreshHomeReadinessUI()
        refreshCurrentNetwork(requestPermission: false)
    }
    private func setEditing(_ value: Bool) {
        [nameField, ipField, ssidField, passwordField, channelField, videoOutputPortField, secureVideoOutputPortField].forEach { $0.isEnabled = value }
        openNetworkSwitch.isEnabled = value
        outputModeControl.isEnabled = value
        homeOutputModeControl.isEnabled = value
        videoOutputSwitch.isEnabled = value && outputMode == .browser
        orientationControl.isEnabled = value
        resolutionControl.isEnabled = value
        aspectRatioControl.isEnabled = value
        frameRateControl.isEnabled = value
        codecControl.isEnabled = value
        [sizeModeControl, iconSizeControl, performanceControl].forEach { $0.isEnabled = value }
        [autoRestartSwitch, showTouchesSwitch, carButtonSwitch].forEach { $0.isEnabled = value }
        driveControl.isEnabled = value
        bluetoothSetupSwitch.isEnabled = value
        zeehoAddressField.isEnabled = value
        zeehoSEPlusAddressField.isEnabled = value
        zeehoSEPlusAutomaticSwitch.isEnabled = value
        zeeho62AutomaticSwitch.isEnabled = value
        zeehoSEPlusFrameRateControl.isEnabled = value
        zeehoSEPlusCanvasControl.isEnabled = value
        zeehoSEPlusVideoModeControl.isEnabled = value
        cfmotoAddressField.isEnabled = value
        yadeaAddressField.isEnabled = value
        yadeaSizeControl.isEnabled = value
        yadeaFiveInch480Switch.isEnabled = value
        yadeaCalibrationSwitch.isEnabled = running && outputMode == .yadea
        // 缩放/偏移滑块在投屏过程中也能拖，立即生效。
        yadeaKeyFields.values.forEach { $0.isEnabled = value }
        ninebotAddressField.isEnabled = value
        ninebot43AddressField.isEnabled = value
        tailingAddressField.isEnabled = value
        carLifeAddressField.isEnabled = value
        if isViewLoaded { refreshHomeReadinessUI() }
    }
    @objc private func willResignActive() {
        stopRideBootPreview()
        guard running else { return }
        // Normally already running; retry if foreground activation failed.
        if keepAliveSwitch.isOn { keepAlive.start() }
        if outputMode == .zeehoSEPlus {
            receiver.setLocalVideoEnabled(false)
            skippedLocalVideo = true
            pictureInPicture.stop()
            videoSurface.suspendForExternalOutput()
            log("极核仪表继续输出，手机预览已暂停；直传模式不需要手机端视频解码和编码")
            return
        }
        pictureInPicture.awaitAutomaticStart()
    }
    @objc private func becameActive() {
        // Restore system appearance even when idle after a background trait change.
        applyAppearance()
        refreshNetworkAddresses()
        if pendingYadeaAutoStart {
            yadeaBluetooth.reconnect()
        } else if outputMode == .yadea {
            autoConnectIfNeeded()
        }
        resumePendingYadeaAutoStart()
        pictureInPicture.returnedToForeground()
        receiver.setLocalVideoEnabled(true)
        if running { UIApplication.shared.isIdleTimerDisabled = true }
        resumeLocalVideo()
        pictureInPicture.sourceMayBeReady()
        if running, keepAliveSwitch.isOn { keepAlive.start() }
        if let reason = pendingRestartReason {
            pendingRestartReason = nil
            restartCarPlay(reason: reason, forPerformance: true)
        } else {
            scheduleScreenAdaptation()
        }
    }
    @objc private func pictureInPictureTimingChanged() {
        UserDefaults.standard.set(pictureInPictureTiming.selectedSegmentIndex, forKey: "pictureInPictureTiming")
        UserDefaults.standard.set(pictureInPictureTiming.selectedSegmentIndex != 0, forKey: "pictureInPictureEnabled")
        didRequestImmediatePiP = false
        pictureInPicture.cancelPendingStart()
        updatePictureInPicturePolicy()
    }

    private func updatePictureInPicturePolicy() {
        if outputMode == .zeehoSEPlus {
            pictureInPicture.setAutomatic(false)
            return
        }
        let timing = pictureInPictureTiming.selectedSegmentIndex
        pictureInPicture.setAutomatic(running && displayedVideo && timing != 0)
        guard running, displayedVideo, timing == 2, !didRequestImmediatePiP,
              presentedViewController == nil else { return }
        didRequestImmediatePiP = true
        _ = pictureInPicture.start()
    }

    // MARK: Follow the head unit

    private func browserReportedDisplay(_ display: BrowserDisplay?, viewerID: UUID?) {
        guard running else { return }
        reportedScreen = display.map(CarScreenStore.record)
        primaryViewer = viewerID
        refreshScreenMenu()
        scheduleScreenAdaptation()
    }

    private func scheduleScreenAdaptation() {
        screenAdaptation?.cancel(); screenAdaptation = nil
        guard running, reportedScreen != nil, modeControl.selectedSegmentIndex == 1 else { return }
        // Refresh rate and viewport reports can arrive separately. Apply the settled plan once.
        let work = DispatchWorkItem { [weak self] in self?.adaptToPrimaryScreen() }
        screenAdaptation = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func adaptToPrimaryScreen() {
        guard running, UIApplication.shared.applicationState == .active,
              let screen = reportedScreen, let live = liveDisplay else { return }
        let wanted = planDisplay(for: screen)
        // Ignore differences under 4 %: rounding, or a browser bar appearing.
        func near(_ a: Int, _ b: Int) -> Bool { abs(a - b) * 25 <= max(a, b) }
        let sizeChanged = !(near(wanted.width, live.width) && near(wanted.height, live.height))
        var changes: [String] = []
        if sizeChanged { changes.append("\(live.width)×\(live.height) → \(wanted.width)×\(wanted.height)") }
        if wanted.fps != live.fps { changes.append("\(live.fps) → \(wanted.fps) FPS") }
        if wanted.codec != live.codec { changes.append("\(live.codec.displayName) → \(wanted.codec.displayName)") }
        if wanted.iconWidthMM != live.iconWidthMM { changes.append(CWL("图标大小")) }
        guard !changes.isEmpty else { return }
        restartCarPlay(reason: CWL("跟随主接收屏幕（{1}）", [String(describing: changes.joined(separator: "，"))]))
    }
    private func browserStruggling(peer: String, reason: String) {
        log(CWL("浏览器 {1} 持续卡顿（{2}）", [String(describing: peer), String(describing: reason)]))
        guard autoRestartSwitch.isOn, running, lightLevel < 2 else { return }
        lightLevel += 1
        requestRestart(reason: lightLevel == 1 ? CWL("画面卡顿，改用 30 FPS") : CWL("画面卡顿，改用 720P"))
    }
    private func requestRestart(reason: String) {
        guard autoRestarts < 2 else { log(CWL("本次连接已自动重启 2 次，不再重启：{1}", [String(describing: reason)])); return }
        // Restarting off screen would drop the background keep-alive; wait until the app is back.
        guard UIApplication.shared.applicationState == .active else {
            pendingRestartReason = reason; log(CWL("回到 YadaFlow 后重启：{1}", [String(describing: reason)])); return
        }
        restartCarPlay(reason: reason, forPerformance: true)
    }
    private func restartCarPlay(reason: String, forPerformance: Bool = false) {
        guard running, modeControl.selectedSegmentIndex == 1 else { return }
        if forPerformance {
            guard autoRestarts < 2 else { return }
            autoRestarts += 1
        }
        log(CWL("自动重启 CarPlay：{1}", [String(describing: reason)]))
        let keepScreen = reportedScreen, keepViewer = primaryViewer, level = lightLevel, count = autoRestarts
        stop()
        statusLabel.text = CWL("正在按新的画面设置重启 CarPlay…")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, !self.running else { return }
            self.reportedScreen = keepScreen; self.primaryViewer = keepViewer
            self.lightLevel = level; self.autoRestarts = count
            self.restartingAutomatically = true
            self.toggleReceiver()
            self.restartingAutomatically = false
        }
    }

    /// The car button on the CarPlay home screen in Yadea mode: 120 px dark sport speedometer tile.
    private static let yadaFlowYButtonIcon: Data? = {
        guard let source = UIImage(named: "YadaFlowYIcon") else { return nil }
        let size = CGSize(width: 120, height: 120)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            source.draw(in: CGRect(origin: .zero, size: size))
        }
        return rendered.pngData()
    }()

    private static let yadeaDashboardButtonIcon: Data? = {
        let size = CGSize(width: 120, height: 120)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let g = context.cgContext
            let bgColors = [UIColor(red: 0.06, green: 0.10, blue: 0.16, alpha: 1).cgColor,
                            UIColor(red: 0.02, green: 0.03, blue: 0.06, alpha: 1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0, 1]) {
                g.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            let center = CGPoint(x: 60, y: 66)
            let radius: CGFloat = 38
            let track = UIBezierPath(arcCenter: center, radius: radius,
                                     startAngle: .pi * 0.78, endAngle: .pi * 2.22, clockwise: true)
            track.lineWidth = 10; track.lineCapStyle = .round
            UIColor(red: 0.16, green: 0.22, blue: 0.30, alpha: 1).setStroke()
            track.stroke()

            let cyanArc = UIBezierPath(arcCenter: center, radius: radius,
                                       startAngle: .pi * 0.78, endAngle: .pi * 1.82, clockwise: true)
            cyanArc.lineWidth = 10; cyanArc.lineCapStyle = .round
            UIColor(red: 0.22, green: 0.80, blue: 0.98, alpha: 1).setStroke()
            cyanArc.stroke()

            let redArc = UIBezierPath(arcCenter: center, radius: radius,
                                      startAngle: .pi * 1.86, endAngle: .pi * 2.22, clockwise: true)
            redArc.lineWidth = 10; redArc.lineCapStyle = .round
            UIColor(red: 0.98, green: 0.24, blue: 0.27, alpha: 1).setStroke()
            redArc.stroke()

            let needle = UIBezierPath()
            needle.move(to: center)
            needle.addLine(to: CGPoint(x: center.x + 24, y: center.y - 18))
            needle.lineWidth = 5; needle.lineCapStyle = .round
            UIColor.white.setStroke()
            needle.stroke()

            UIColor(red: 0.22, green: 0.80, blue: 0.98, alpha: 1).setFill()
            g.fillEllipse(in: CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12))

            let stripes: [UIColor] = [
                UIColor(red: 0.22, green: 0.80, blue: 0.98, alpha: 1),
                UIColor(red: 0.11, green: 0.45, blue: 0.92, alpha: 1),
                UIColor(red: 0.96, green: 0.24, blue: 0.27, alpha: 1)
            ]
            for (idx, color) in stripes.enumerated() {
                let sx = CGFloat(42 + idx * 12)
                let p = UIBezierPath()
                p.move(to: CGPoint(x: sx + 4, y: 94))
                p.addLine(to: CGPoint(x: sx + 12, y: 94))
                p.addLine(to: CGPoint(x: sx + 8, y: 104))
                p.addLine(to: CGPoint(x: sx, y: 104))
                p.close()
                color.setFill(); p.fill()
            }
        }
        return image.pngData()
    }()

    /// The car button on the CarPlay home screen: 120 px, a white car on the app's blue.
    private static let carButtonIcon: Data? = {
        let size = CGSize(width: 120, height: 120)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors = [UIColor(red: 0.18, green: 0.55, blue: 1, alpha: 1).cgColor, UIColor(red: 0.04, green: 0.32, blue: 0.86, alpha: 1).cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            let symbol = UIImage(systemName: "car.side.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 58, weight: .semibold))?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            if let symbol {
                symbol.draw(in: CGRect(x: (size.width - symbol.size.width) / 2, y: (size.height - symbol.size.height) / 2,
                                       width: symbol.size.width, height: symbol.size.height))
            }
        }
        return image.pngData()
    }()
    private func resumeLocalVideo() {
        guard running else { return }
        videoSurface.resumeAfterBackground(skippedFrames: skippedLocalVideo)
        skippedLocalVideo = false
    }
    @objc private func foregrounded() {
        scheduleVehiclePresetUpdateCheck()
        refreshNetworkAddresses()
        guard !standaloneDashboardRunning else { return }
        guard running else {
            if !waitingForNetwork { modeChanged() }
            return
        }
    }
    @objc private func backgrounded() {
        if outputMode == .yadea, !standaloneDashboardRunning { didAutoConnect = false }
        yadeaBluetooth.stop()
        receiverBrowser.stop()
        guard running else { return }
        // willResignActive may have failed to start it (e.g. the session was busy); try once more
        // before deciding the session cannot survive in the background.
        if keepAliveSwitch.isOn, !keepAlive.isRunning, keepAlive.start() { log(CWL("后台保持在进入后台时重试成功")) }
        if rideDashboard?.isUpdatingLocationInBackground == true {
            log("App 已进入后台，骑行表盘继续通过后台定位更新")
        } else if keepAlive.isRunning {
            log(CWL("App 已进入后台，CarPlay 继续运行"))
        } else if pictureInPicture.canKeepSessionInBackground {
            log(CWL("App 已进入后台，由画中画保持运行"))
        } else {
            log(CWL("App 已进入后台且没有画中画或后台保持，iOS 会挂起 App，已停止 CarPlay"))
            stop()
        }
    }
    @objc private func copyLog() { UIPasteboard.general.string = lines.joined(separator: "\n") }

    private func openLogFile(suffix: String) throws -> (url: URL, handle: FileHandle) {
        try FileManager.default.createDirectory(at: sessionLogDirectory, withIntermediateDirectories: true)
        let start = sessionLogTimestamp.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = sessionLogDirectory.appendingPathComponent("\(start)-\(UUID().uuidString.prefix(8)).\(suffix)")
        try Data().write(to: url, options: .withoutOverwriting)
        return (url, try FileHandle(forWritingTo: url))
    }

    private func beginSessionLog(_ mode: String) {
        do {
            sessionLog = try openLogFile(suffix: "running")
            log("会话开始 · \(mode)")
        } catch {
            log("无法建立会话日志 · \(error.localizedDescription)")
        }
    }

    private func finishSessionLog() {
        defer { finishingSessionLog = false }
        guard let record = sessionLog else { return }
        log("会话结束")
        guard sessionLog != nil else { return }
        sessionLog = nil
        do {
            try record.handle.close()
            try FileManager.default.moveItem(at: record.url, to: record.url.deletingPathExtension().appendingPathExtension("log"))
        } catch {
            log("无法归档会话日志 · \(error.localizedDescription)")
        }
    }

    private func log(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let line = "\(timestamp)  \(message)"
        let isSession = sessionLog != nil
        if let record = sessionLog ?? appDiagnosticLog {
            do {
                let archivedLine = "\(sessionLogTimestamp.string(from: Date()))  \(message)\n"
                try record.handle.write(contentsOf: Data(archivedLine.utf8))
            } catch {
                try? record.handle.close()
                if isSession { sessionLog = nil } else { appDiagnosticLog = nil }
                lines.append("日志写入中断 · \(error.localizedDescription)")
            }
        }
        lines.append(line); if lines.count > 200 { lines.removeFirst(lines.count - 200) }
        if logView.window != nil {
            logView.text = lines.joined(separator: "\n")
            if !logView.text.isEmpty { logView.scrollRangeToVisible(NSRange(location: logView.text.utf16.count - 1, length: 1)) }
        }
        if tabLogView.window != nil {
            tabLogView.text = lines.joined(separator: "\n")
            if !tabLogView.text.isEmpty { tabLogView.scrollRangeToVisible(NSRange(location: tabLogView.text.utf16.count - 1, length: 1)) }
        }
        NSLog("[YadaFlow] %@", message)
    }
}

// MARK: - Settings pages

extension ReceiverViewController {
    /// Initial values and change handlers for every setting control. The controls live on the
    /// settings pages; the rest of this controller reads them directly.
    fileprivate func configureSettingsControls() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "didApplyLeftHandDefaultV2") {
            defaults.set(false, forKey: "rightHandDrive"); defaults.set(true, forKey: "didApplyLeftHandDefaultV2")
        }
        if !defaults.bool(forKey: "didApplyBrowserDefaultV3") {
            defaults.set(true, forKey: "videoOutputEnabled"); defaults.set(60, forKey: "displayMaxFPS")
            defaults.set(true, forKey: "didApplyBrowserDefaultV3")
        }
        driveControl.selectedSegmentIndex = defaults.bool(forKey: "rightHandDrive") ? 1 : 0
        driveControl.addTarget(self, action: #selector(driveChanged), for: .valueChanged)
        orientationControl.selectedSegmentIndex = defaults.bool(forKey: "portraitDisplay") ? 1 : 0
        orientationControl.addTarget(self, action: #selector(orientationChanged), for: .valueChanged)
        resolutionControl.selectedSegmentIndex = min(ReceiverConfiguration.resolutions.count - 1, max(0,
            defaults.object(forKey: "displayResolutionIndex") as? Int ?? ReceiverConfiguration.defaultResolutionIndex))
        aspectRatioControl.selectedSegmentIndex = ReceiverConfiguration.aspectRatios.firstIndex {
            $0.title == defaults.string(forKey: "displayAspectRatio")
        }.map { $0 + 1 } ?? 0
        sizeModeControl.selectedSegmentIndex = defaults.object(forKey: "displaySizeMode") as? Int ?? 0
        frameRateControl.selectedSegmentIndex = [0: 0, 30: 1, 60: 2][defaults.object(forKey: "displayMaxFPS") as? Int ?? 60] ?? 2
        codecControl.selectedSegmentIndex = ["auto": 0, "h264": 1, "h265": 2][defaults.string(forKey: "videoCodec") ?? "h264"] ?? 1
        let savedWidth = defaults.object(forKey: "widthPhysicalMM") as? Int ?? CarPlayInfo.defaultWidthPhysicalMM
        iconSizeControl.selectedSegmentIndex = ReceiverConfiguration.iconSizes.firstIndex { $0.widthMM == savedWidth } ?? 1
        performanceControl.selectedSegmentIndex = BrowserPerformance.allCases.firstIndex(of:
            BrowserPerformance(rawValue: defaults.string(forKey: "browserPerformance") ?? "") ?? .auto) ?? 0
        autoRestartSwitch.isOn = defaults.object(forKey: "autoRestart") as? Bool ?? false
        showTouchesSwitch.isOn = defaults.bool(forKey: "showTouches")
        carButtonSwitch.isOn = defaults.object(forKey: "carButton") as? Bool ?? true
        let displayControls: [UIControl] = [resolutionControl, aspectRatioControl, sizeModeControl, frameRateControl, codecControl, iconSizeControl,
                                            performanceControl, autoRestartSwitch, showTouchesSwitch, carButtonSwitch]
        displayControls.forEach { $0.addTarget(self, action: #selector(displaySettingChanged), for: .valueChanged) }
        appearanceControl.selectedSegmentIndex = defaults.integer(forKey: "carPlayAppearance")
        appearanceControl.addTarget(self, action: #selector(appearanceChanged), for: .valueChanged)
        passwordField.isSecureTextEntry = true
        httpsMode.selectedSegmentIndex = HTTPSConfiguration.mode.rawValue
        httpsMode.addTarget(self, action: #selector(httpsModeChanged), for: .valueChanged)
        httpsDomainField.text = HTTPSConfiguration.domain
        httpsDomainField.keyboardType = .URL
        httpsTokenField.isSecureTextEntry = true
        httpsStatus.text = CWL("修改地址或证书后，重新启动 CarPlay 生效。")
        httpsTokenField.text = (try? HTTPSConfiguration.secret("duckToken")).flatMap { String(data: $0, encoding: .utf8) }
        httpsDomainField.addTarget(self, action: #selector(saveHTTPSFields), for: .editingDidEnd)
        httpsTokenField.addTarget(self, action: #selector(saveHTTPSFields), for: .editingDidEnd)
        passwordField.textContentType = .password
        ipField.keyboardType = .decimalPad
        let legacyPiPEnabled = defaults.object(forKey: "pictureInPictureEnabled") as? Bool ?? true
        pictureInPictureTiming.selectedSegmentIndex = defaults.object(forKey: "pictureInPictureTiming") as? Int ?? (legacyPiPEnabled ? 1 : 0)
        pictureInPictureTiming.addTarget(self, action: #selector(pictureInPictureTimingChanged), for: .valueChanged)
        keepAliveSwitch.isOn = defaults.object(forKey: "backgroundKeepAlive") as? Bool ?? true
        keepAliveSwitch.addTarget(self, action: #selector(keepAliveChanged), for: .valueChanged)
        automaticVehiclePresetUpdate.isOn = defaults.object(forKey: Self.vehiclePresetAutoUpdateKey) as? Bool ?? true
        automaticVehiclePresetUpdate.addTarget(self, action: #selector(vehiclePresetUpdateSwitchChanged), for: .valueChanged)
        reloadVehiclePresets()
        if let presetID = defaults.string(forKey: Self.selectedVehiclePresetKey) {
            outputModeControl.selectedSegmentIndex = vehiclePresets.firstIndex { $0.id == presetID }
                .map { Self.builtInOutputs.count + $0 } ?? 1
        } else {
            let savedOutput = defaults.object(forKey: "headUnitOutputV2") as? Int
            outputModeControl.selectedSegmentIndex = savedOutput == HeadUnitOutput.browser.rawValue ? 1 : 0
        }
        refreshHomeOutputSelection()
        homeOutputModeControl.addTarget(self, action: #selector(homeOutputModeChanged), for: .valueChanged)
        outputModeControl.addTarget(self, action: #selector(outputModeChanged), for: .valueChanged)
        defaults.set(importedVehicle == nil ? outputMode.rawValue : HeadUnitOutput.browser.rawValue,
                     forKey: "headUnitOutputV2")
        for (field, key) in [(zeehoAddressField, "zeehoAddress"), (zeehoSEPlusAddressField, "zeehoSEPlusAddress")] {
            field.text = defaults.string(forKey: key) ?? "192.168.0.1"
            field.keyboardType = .decimalPad
            field.addTarget(self, action: #selector(saveHeadUnitOutput), for: .editingDidEnd)
        }
        zeehoSEPlusAutomaticSwitch.isOn = defaults.object(forKey: "zeehoSEPlusAutomaticAddress") as? Bool ?? true
        zeehoSEPlusAutomaticSwitch.addTarget(self, action: #selector(zeehoAutomaticAddressChanged), for: .valueChanged)
        zeeho62AutomaticSwitch.isOn = defaults.object(forKey: "zeeho62AutomaticAddress") as? Bool ?? true
        zeeho62AutomaticSwitch.addTarget(self, action: #selector(zeehoAutomaticAddressChanged), for: .valueChanged)
        let savedZeehoFrameRate = ZeehoFrameRate(rawValue: defaults.integer(forKey: "zeehoSEPlusFrameRate")) ?? .fps30
        zeehoSEPlusFrameRateControl.selectedSegmentIndex = ZeehoFrameRate.allCases.firstIndex(of: savedZeehoFrameRate) ?? 1
        zeehoSEPlusFrameRateControl.addTarget(self, action: #selector(zeehoFrameRateChanged), for: .valueChanged)
        zeehoSEPlusCanvasControl.selectedSegmentIndex = (ZeehoCanvas(rawValue: defaults.integer(forKey: "zeehoSEPlusCanvas")) ?? .wide).rawValue
        zeehoSEPlusCanvasControl.addTarget(self, action: #selector(zeehoVideoSettingsChanged), for: .valueChanged)
        zeehoSEPlusVideoModeControl.selectedSegmentIndex = (ZeehoVideoMode(rawValue: defaults.integer(forKey: "zeehoSEPlusVideoMode")) ?? .transcode).rawValue
        zeehoSEPlusVideoModeControl.addTarget(self, action: #selector(zeehoVideoSettingsChanged), for: .valueChanged)
        cfmotoAddressField.text = defaults.string(forKey: "cfmotoAddress") ?? "192.168.0.1"
        cfmotoAddressField.keyboardType = .decimalPad
        cfmotoAddressField.addTarget(self, action: #selector(saveHeadUnitOutput), for: .editingDidEnd)
        configureYadeaControls()
        ninebotAddressField.text = defaults.string(forKey: "ninebotAddress") ?? "192.168.1.1"
        ninebotAddressField.keyboardType = .decimalPad
        ninebotAddressField.addTarget(self, action: #selector(saveHeadUnitOutput), for: .editingDidEnd)
        ninebot43AddressField.text = defaults.string(forKey: "ninebot43Address") ?? "192.168.169.1"
        ninebot43AddressField.keyboardType = .decimalPad
        ninebot43AddressField.addTarget(self, action: #selector(saveHeadUnitOutput), for: .editingDidEnd)
        tailingAddressField.text = defaults.string(forKey: "tailingAddress") ?? "192.168.1.1"
        tailingAddressField.keyboardType = .decimalPad
        tailingAddressField.addTarget(self, action: #selector(saveHeadUnitOutput), for: .editingDidEnd)
        carLifeAddressField.text = defaults.string(forKey: "carLifeAddress")
        carLifeAddressField.keyboardType = .decimalPad
        carLifeAddressField.addTarget(self, action: #selector(saveHeadUnitOutput), for: .editingDidEnd)
        updateCarLifeStatus(CWL("等待启动 CarPlay。"))
        updateAirPlayStatus(CWL("等待启动 CarPlay。"))
        videoOutputSwitch.isOn = defaults.object(forKey: "videoOutputEnabled") as? Bool ?? true
        videoOutputSwitch.addTarget(self, action: #selector(videoOutputToggled), for: .valueChanged)
        videoOutputPortField.text = String(defaults.object(forKey: "videoOutputPort") as? Int ?? 9888)
        secureVideoOutputPortField.text = (defaults.object(forKey: "secureVideoOutputPort") as? Int).map { String($0) }
        for (field, label) in [(videoOutputPortField, CWL("HTTP 端口")), (secureVideoOutputPortField, CWL("HTTPS 端口"))] {
            field.keyboardType = .numberPad
            field.accessibilityLabel = label
            field.addTarget(self, action: #selector(videoOutputSettingChanged), for: .editingChanged)
            field.addTarget(self, action: #selector(saveBrowserPorts), for: .editingDidEnd)
            let toolbar = UIToolbar()
            toolbar.items = [.flexibleSpace(), UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak field] _ in
                field?.resignFirstResponder()
            })]
            toolbar.sizeToFit()
            field.inputAccessoryView = toolbar
        }
        nameField.addTarget(self, action: #selector(receiverNameChanged), for: .editingDidEnd)
        channelField.keyboardType = .numberPad
        [nameField, ipField, ssidField, passwordField, channelField, carLifeAddressField, tailingAddressField, ninebotAddressField, ninebot43AddressField, zeehoAddressField, zeehoSEPlusAddressField, cfmotoAddressField, videoOutputPortField, secureVideoOutputPortField, httpsDomainField, httpsTokenField].forEach {
            $0.returnKeyType = .done
            $0.addTarget($0, action: #selector(UIResponder.resignFirstResponder), for: .editingDidEndOnExit)
            if $0.inputAccessoryView == nil {
                let field = $0
                let toolbar = UIToolbar()
                toolbar.items = [.flexibleSpace(), UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak field] _ in
                    field?.resignFirstResponder()
                })]
                toolbar.sizeToFit()
                field.inputAccessoryView = toolbar
            }
        }
    }

    @objc private func homeOutputModeChanged() {
        let index = homeOutputModeControl.selectedSegmentIndex
        guard Self.builtInOutputs.indices.contains(index) else { return }
        outputModeControl.selectedSegmentIndex = index
        outputModeChanged()
    }

    @objc private func outputModeChanged() {
        refreshHomeOutputSelection()
        saveHeadUnitOutput()
        setEditing(!running && !waitingForNetwork)
        reloadVisibleSettings()
    }

    @objc private func saveHeadUnitOutput() {
        let defaults = UserDefaults.standard
        defaults.set(importedVehicle?.id, forKey: Self.selectedVehiclePresetKey)
        defaults.set(importedVehicle == nil ? outputMode.rawValue : HeadUnitOutput.browser.rawValue,
                     forKey: "headUnitOutputV2")
        UserDefaults.standard.set(carLifeAddressField.text ?? "", forKey: "carLifeAddress")
        UserDefaults.standard.set(zeehoAddressField.text ?? "", forKey: "zeehoAddress")
        UserDefaults.standard.set(zeehoSEPlusAddressField.text ?? "", forKey: "zeehoSEPlusAddress")
        UserDefaults.standard.set(cfmotoAddressField.text ?? "", forKey: "cfmotoAddress")
        UserDefaults.standard.set(yadeaAddressField.text ?? "", forKey: "yadeaAddress")
        for (action, field) in yadeaKeyFields {
            UserDefaults.standard.set((field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines), forKey: action.storageKey)
        }
        UserDefaults.standard.set(ninebotAddressField.text ?? "", forKey: "ninebotAddress")
        UserDefaults.standard.set(ninebot43AddressField.text ?? "", forKey: "ninebot43Address")
        UserDefaults.standard.set(tailingAddressField.text ?? "", forKey: "tailingAddress")
        refreshVideoOutputSummary()
    }

    // MARK: - 车型预设

    private var canEditVehiclePresets: Bool { !running && !waitingForNetwork && !standaloneDashboardRunning }

    private func refreshHomeOutputSelection() {
        if let preset = importedVehicle {
            if homeOutputModeControl.numberOfSegments == Self.builtInOutputs.count {
                homeOutputModeControl.insertSegment(withTitle: preset.displayName,
                                                    at: Self.builtInOutputs.count, animated: false)
            } else {
                homeOutputModeControl.setTitle(preset.displayName, forSegmentAt: Self.builtInOutputs.count)
            }
            homeOutputModeControl.selectedSegmentIndex = Self.builtInOutputs.count
        } else {
            if homeOutputModeControl.numberOfSegments > Self.builtInOutputs.count {
                homeOutputModeControl.removeSegment(at: Self.builtInOutputs.count, animated: false)
            }
            homeOutputModeControl.selectedSegmentIndex = outputModeControl.selectedSegmentIndex
        }
    }

    private func reloadVehiclePresets() {
        let selected = importedVehicle?.id
        do {
            vehiclePresets = try vehiclePresetStore.load()
        } catch {
            log("车型预设读取失败：\(error.localizedDescription)")
        }
        let builtInCount = Self.builtInOutputs.count
        outputModeControl.replaceItems(Self.builtInOutputTitles + vehiclePresets.map(\.preset.displayName))
        var groups: [ChoiceMenu.Group] = []
        var packageIndexes: [String: Int] = [:]
        for (index, entry) in vehiclePresets.enumerated() {
            let menuIndex = builtInCount + index
            if let title = entry.groupName {
                let groupKey = (entry.source?.lowercased() ?? "") + "#" + entry.assetID
                if let groupIndex = packageIndexes[groupKey] {
                    let group = groups[groupIndex]
                    groups[groupIndex] = .init(title: group.title, indices: group.indices + [menuIndex])
                } else {
                    packageIndexes[groupKey] = groups.count
                    groups.append(.init(title: title, indices: [menuIndex]))
                }
            } else {
                groups.append(.init(title: "", indices: [menuIndex]))
            }
        }
        outputModeControl.leadingGroups = groups
        if let selected {
            outputModeControl.selectedSegmentIndex = vehiclePresets.firstIndex(where: { $0.id == selected })
                .map { Self.builtInOutputs.count + $0 } ?? 1
        }
    }

    private func vehiclePresetsPage() -> SettingsPageController {
        page(CWL("快速更新")) { [unowned self] in
            guard canEditVehiclePresets else {
                return [SettingsSection(footer: CWL("停止连接后可以管理车型预设。"), [])]
            }
            var actions: [SettingsRow] = [
                .control(CWL("自动更新车型预设"), automaticVehiclePresetUpdate),
                .action(CWL("从文件导入"), icon: ("folder", .systemBlue)) { [weak self] in
                    guard let self else { return }
                    let type = UTType(importedAs: "com.xmz28.carwithin.vehicle-preset", conformingTo: .json)
                    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [type], asCopy: true)
                    picker.delegate = self
                    self.vehiclePresetPicker = picker
                    (self.settingsNavigation?.topViewController ?? self).present(picker, animated: true)
                },
                .action(CWL("输入 GitHub 链接"), icon: ("link", .systemBlue)) { [weak self] in
                    self?.promptForVehiclePresetLink()
                }
            ]
            #if !targetEnvironment(macCatalyst)
            if DataScannerViewController.isSupported {
                actions.append(.action(CWL("扫描预设二维码"), icon: ("qrcode.viewfinder", .systemBlue)) { [weak self] in
                    self?.scanVehiclePresetLink()
                })
            }
            #endif
            let rows: [SettingsRow] = vehiclePresets.map { entry in
                var row = SettingsRow.action(entry.preset.displayName) { [weak self] in
                    self?.manageVehiclePreset(entry)
                }
                row.subtitle = {
                    [entry.groupName, "v\(entry.preset.revision)", entry.source ?? CWL("本地文件")]
                        .compactMap { $0 }.joined(separator: " · ")
                }
                row.onDelete = { [weak self] in self?.deleteVehiclePreset(entry.id) }
                return row
            }
            return [SettingsSection(actions), SettingsSection(CWL("已导入车型"), rows)]
        }
    }

    private func manageVehiclePreset(_ entry: VehiclePresetStore.Entry) {
        let prompt = UIAlertController(title: entry.preset.displayName,
                                       message: entry.source ?? CWL("本地文件"), preferredStyle: .alert)
        if let source = entry.source {
            prompt.addAction(UIAlertAction(title: CWL("检查预设更新"), style: .default) { [weak self] _ in
                self?.downloadVehiclePreset(source, updating: entry)
            })
        }
        prompt.addAction(UIAlertAction(title: CWL("取消"), style: .cancel))
        (settingsNavigation?.topViewController ?? self).present(prompt, animated: true)
    }

    private func deleteVehiclePreset(_ id: String) {
        guard canEditVehiclePresets else { return }
        do {
            try vehiclePresetStore.remove(id)
            reloadVehiclePresets()
            outputModeChanged()
        } catch { alert(CWL("删除失败"), error.localizedDescription) }
    }

    private func importVehiclePresetFile(_ url: URL) {
        guard canEditVehiclePresets else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            guard url.pathExtension.lowercased() == "cwprofile" else { throw VehiclePreset.Failure.invalid }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: VehiclePreset.maximumBytes + 1) ?? Data()
            confirmVehiclePreset(try VehiclePresetPackage.decode(data), source: nil)
        } catch { alert(CWL("无法导入"), error.localizedDescription) }
    }

    private func promptForVehiclePresetLink() {
        let prompt = UIAlertController(title: CWL("输入 GitHub 链接"), message: nil, preferredStyle: .alert)
        prompt.addTextField { $0.placeholder = "github.com/owner/repo"; $0.keyboardType = .URL; $0.autocapitalizationType = .none }
        prompt.addAction(UIAlertAction(title: CWL("继续"), style: .default) { [weak self, weak prompt] _ in
            if let link = prompt?.textFields?.first?.text { self?.downloadVehiclePreset(link) }
        })
        prompt.addAction(UIAlertAction(title: CWL("取消"), style: .cancel))
        (settingsNavigation?.topViewController ?? self).present(prompt, animated: true)
    }

    #if !targetEnvironment(macCatalyst)
    private func scanVehiclePresetLink() {
        Task { @MainActor [weak self] in
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard let self, self.canEditVehiclePresets else { return }
            guard granted, DataScannerViewController.isAvailable else {
                self.alert(CWL("相机不可用"), CWL("可以直接输入 GitHub 链接。"))
                return
            }
            let scanner = VehiclePresetQRScanner(onLink: { [weak self] in
                self?.downloadVehiclePreset($0)
            }, onUnavailable: { [weak self] in
                self?.alert(CWL("相机不可用"), CWL("可以直接输入 GitHub 链接。"))
            })
            (self.settingsNavigation?.topViewController ?? self).present(UINavigationController(rootViewController: scanner), animated: true)
        }
    }
    #endif

    private func downloadVehiclePreset(_ link: String, updating entry: VehiclePresetStore.Entry? = nil) {
        Task { @MainActor [weak self] in
            do {
                let candidates = try await VehiclePresetDownload.candidates(link, matching: entry?.assetID)
                guard let self, self.canEditVehiclePresets else { return }
                guard let first = candidates.first else {
                    self.alert(CWL("无法下载预设"), CWL("该仓库的正式发布中没有可用的车型预设。"))
                    return
                }
                if candidates.count == 1 {
                    self.downloadVehiclePreset(first, updating: entry)
                } else {
                    let picker = UIAlertController(title: CWL("选择车型预设"), message: nil, preferredStyle: .alert)
                    for candidate in candidates {
                        picker.addAction(UIAlertAction(title: candidate.asset.name, style: .default) { [weak self] _ in
                            self?.downloadVehiclePreset(candidate)
                        })
                    }
                    picker.addAction(UIAlertAction(title: CWL("取消"), style: .cancel))
                    (self.settingsNavigation?.topViewController ?? self).present(picker, animated: true)
                }
            } catch { self?.alert(CWL("无法下载预设"), error.localizedDescription) }
        }
    }

    private func downloadVehiclePreset(_ candidate: VehiclePresetDownload.Candidate, updating entry: VehiclePresetStore.Entry? = nil) {
        Task { @MainActor [weak self] in
            do {
                let package = try await VehiclePresetDownload.download(candidate)
                guard let self, self.canEditVehiclePresets else { return }
                if let entry {
                    guard let next = package.profiles.first(where: { $0.id == entry.id }) else {
                        throw VehiclePreset.Failure.incompatible
                    }
                    if next.revision <= entry.preset.revision {
                        self.alert(CWL("车型预设"), CWL("当前预设已是最新版本。"))
                        return
                    }
                }
                self.confirmVehiclePreset(package, source: candidate.source, updating: entry.map { [$0.id] })
            } catch { self?.alert(CWL("无法下载预设"), error.localizedDescription) }
        }
    }

    private func confirmVehiclePreset(_ package: VehiclePresetPackage, source: String?, updating ids: Set<String>? = nil) {
        guard canEditVehiclePresets else { return }
        let profiles = package.profiles.filter { ids?.contains($0.id) ?? true }
        let sources = Set(profiles.compactMap { source ?? $0.updateRepository })
        let lines = profiles.map { preset in
            let controlProtocol = preset.protocolRules?.udpControl == true ? "UDP" : "TCP"
            let address = [preset.address, preset.controlPort.map { "\(controlProtocol) \($0)" }, preset.videoPort.map { "UDP \($0)" }]
                .compactMap { $0 }.joined(separator: " · ")
            let canvas = preset.declaredSourceCanvas
            return "\(preset.displayName) · v\(preset.revision)\n\(address) · \(canvas.width)×\(canvas.height)"
        }
        let details = lines + (sources.isEmpty ? [CWL("本地文件")] : sources.sorted())
        let prompt = UIAlertController(title: package.title, message: details.joined(separator: "\n"), preferredStyle: .alert)
        prompt.addAction(UIAlertAction(title: ids == nil ? CWL("导入") : CWL("更新"), style: .default) { [weak self] _ in
            guard let self, self.canEditVehiclePresets else { return }
            do {
                try self.vehiclePresetStore.install(package, source: source, updating: ids)
                self.reloadVehiclePresets()
                self.outputModeChanged()
            } catch { self.alert(CWL("无法导入"), error.localizedDescription) }
        })
        prompt.addAction(UIAlertAction(title: CWL("取消"), style: .cancel))
        (settingsNavigation?.topViewController ?? self).present(prompt, animated: true)
    }

    @objc private func vehiclePresetUpdateSwitchChanged() {
        UserDefaults.standard.set(automaticVehiclePresetUpdate.isOn, forKey: Self.vehiclePresetAutoUpdateKey)
        if automaticVehiclePresetUpdate.isOn {
            checkForVehiclePresetUpdates()
        } else {
            vehiclePresetUpdateTask?.cancel()
        }
    }

    private func scheduleVehiclePresetUpdateCheck() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.checkForVehiclePresetUpdates()
        }
    }

    private func checkForVehiclePresetUpdates() {
        guard automaticVehiclePresetUpdate.isOn, canEditVehiclePresets,
              UIApplication.shared.applicationState == .active, vehiclePresetUpdateTask == nil else { return }
        let defaults = UserDefaults.standard
        let dates = defaults.dictionary(forKey: Self.vehiclePresetCheckDatesKey) as? [String: Date] ?? [:]
        let entries = vehiclePresets.filter { $0.source != nil }
        guard !entries.isEmpty else { return }
        vehiclePresetUpdateTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.vehiclePresetUpdateTask = nil }
            var checked = dates
            var changed = false
            for entry in entries {
                guard !Task.isCancelled, self.automaticVehiclePresetUpdate.isOn,
                      self.canEditVehiclePresets,
                      UIApplication.shared.applicationState == .active else { break }
                guard let source = entry.source else { continue }
                let key = source.lowercased() + "#" + entry.assetID
                guard checked[key].map({ Date().timeIntervalSince($0) >= 86_400 }) ?? true else { continue }
                do {
                    let candidates = try await VehiclePresetDownload.candidates(source, matching: entry.assetID)
                    if let candidate = candidates.first {
                        let package = try await VehiclePresetDownload.download(candidate)
                        guard !Task.isCancelled, self.automaticVehiclePresetUpdate.isOn,
                              self.canEditVehiclePresets,
                              UIApplication.shared.applicationState == .active else { break }
                        let ids = Set(self.vehiclePresets.filter {
                            $0.assetID == entry.assetID && $0.source?.lowercased() == source.lowercased()
                        }.map(\.id))
                        changed = try self.vehiclePresetStore.install(package, source: candidate.source, updating: ids, automatically: true) || changed
                    }
                    checked[key] = Date()
                } catch {
                    if !Task.isCancelled {
                        checked[key] = Date().addingTimeInterval(-82_800)
                        self.log("车型预设自动更新失败：\(error.localizedDescription)")
                    }
                }
            }
            defaults.set(checked, forKey: Self.vehiclePresetCheckDatesKey)
            if changed {
                self.reloadVehiclePresets()
                if self.canEditVehiclePresets { self.outputModeChanged() }
            }
        }
    }


    // MARK: - 雅迪

    private func configureYadeaControls() {
        let defaults = UserDefaults.standard
        yadeaAddressField.text = defaults.string(forKey: "yadeaAddress") ?? ""
        let savedProfile = YadeaInstrumentProfile(rawValue: defaults.integer(forKey: YadeaInstrumentProfile.storageKey)) ?? .fiveInch
        yadeaSizeControl.selectedSegmentIndex = YadeaInstrumentProfile.settingsOrder.firstIndex(of: savedProfile) ?? UISegmentedControl.noSegment
        yadeaSizeControl.accessibilityLabel = "仪表型号与尺寸"
        yadeaSizeControl.addTarget(self, action: #selector(yadeaSizeChanged), for: .valueChanged)
        yadeaFiveInch480Switch.isOn = defaults.bool(forKey: "yadeaFiveInch480")
        yadeaFiveInch480Switch.addTarget(self, action: #selector(yadeaFiveInch480Changed), for: .valueChanged)
        yadeaCalibrationSwitch.isEnabled = false
        yadeaCalibrationSwitch.addTarget(self, action: #selector(yadeaCalibrationChanged), for: .valueChanged)
        refreshYadeaSizeLabel()
        yadeaAddressField.keyboardType = .decimalPad
        yadeaAddressField.addTarget(self, action: #selector(saveHeadUnitOutput), for: .editingDidEnd)
        yadeaDashboardStyleControl.selectedSegmentIndex = DashboardStyle.saved.segmentIndex
        yadeaDashboardStyleControl.addTarget(self, action: #selector(yadeaDashboardStyleChanged), for: .valueChanged)
        yadeaDashboardThemeControl.selectedSegmentIndex = DashboardThemeMode.saved.rawValue
        yadeaDashboardThemeControl.addTarget(self, action: #selector(yadeaDashboardThemeChanged), for: .valueChanged)

        autoConnectSwitch.isOn = defaults.object(forKey: "autoConnect") as? Bool ?? true
        autoConnectSwitch.addTarget(self, action: #selector(autoConnectChanged), for: .valueChanged)

        yadeaScaleSlider.minimumValue = Float(YadeaFraming.scaleRange.lowerBound)
        yadeaScaleSlider.maximumValue = Float(YadeaFraming.scaleRange.upperBound)
        let savedScale = defaults.object(forKey: "yadeaScalePercent") as? Int ?? 100
        yadeaScaleSlider.value = Float(min(max(savedScale, YadeaFraming.scaleRange.lowerBound),
                                          YadeaFraming.scaleRange.upperBound))
        yadeaScaleSlider.addTarget(self, action: #selector(yadeaFramingChanged), for: .valueChanged)

        yadeaVerticalSlider.minimumValue = Float(YadeaFraming.verticalRange.lowerBound)
        yadeaVerticalSlider.maximumValue = Float(YadeaFraming.verticalRange.upperBound)
        let savedVertical = defaults.object(forKey: "yadeaVerticalPercent") as? Int ?? 0
        yadeaVerticalSlider.value = Float(min(max(savedVertical, YadeaFraming.verticalRange.lowerBound),
                                              YadeaFraming.verticalRange.upperBound))
        yadeaVerticalSlider.addTarget(self, action: #selector(yadeaFramingChanged), for: .valueChanged)

        for action in YadeaKeyAction.allCases {
            let field = UITextField()
            field.text = defaults.string(forKey: action.storageKey) ?? ""
            field.placeholder = CWL("如 1A 01")
            field.autocorrectionType = .no
            field.autocapitalizationType = .allCharacters
            field.spellCheckingType = .no
            field.smartQuotesType = .no
            field.smartDashesType = .no
            field.keyboardType = .asciiCapable
            field.accessibilityLabel = action.title
            field.addTarget(self, action: #selector(saveHeadUnitOutput), for: .editingDidEnd)
            yadeaKeyFields[action] = field
        }
        for field in [yadeaAddressField] + Array(yadeaKeyFields.values) {
            field.returnKeyType = .done
            field.addTarget(field, action: #selector(UIResponder.resignFirstResponder), for: .editingDidEndOnExit)
            if field.inputAccessoryView == nil {
                let toolbar = UIToolbar()
                toolbar.items = [.flexibleSpace(), UIBarButtonItem(systemItem: .done,
                    primaryAction: UIAction { [weak field] _ in field?.resignFirstResponder() })]
                toolbar.sizeToFit()
                field.inputAccessoryView = toolbar
            }
        }
        refreshYadeaFramingLabels()
    }
    private func refreshYadeaFramingLabels() {
        yadeaScaleLabel.text = "\(yadeaScalePercent)%"
        let vertical = yadeaVerticalPercent
        yadeaVerticalLabel.text = vertical == 0 ? CWL("居中")
            : vertical < 0 ? CWL("偏上 {1}", [String(describing: -vertical)])
            : CWL("偏下 {1}", [String(describing: vertical)])
    }
    @objc private func yadeaDashboardThemeChanged() {
        let mode = DashboardThemeMode(rawValue: yadeaDashboardThemeControl.selectedSegmentIndex) ?? .auto
        mode.save()
        rideDashboard?.setThemeMode(mode, persist: false, showHUD: false)
    }

    @objc private func yadeaDashboardStyleChanged() {
        let style = DashboardStyle.fromSegmentIndex(yadeaDashboardStyleControl.selectedSegmentIndex)
        style.save()
        rideDashboard?.setStyle(style, persist: false, showHUD: false)
    }

    private var yadeaSourceHeight: Int {
        selectedYadeaProfile.sourceHeight(useFiveInch480: yadeaFiveInch480Switch.isOn)
    }

    @objc private func yadeaFiveInch480Changed() {
        UserDefaults.standard.set(yadeaFiveInch480Switch.isOn, forKey: "yadeaFiveInch480")
        refreshYadeaSizeLabel()
        refreshVideoOutputSummary()
    }

    private func refreshYadeaSizeLabel() {
        let profile = selectedYadeaProfile
        yadeaSizeStatus.text = "CarPlay 请求：\(profile.width)×\(yadeaSourceHeight) · JPEG"
        homeOutputModeControl.setTitle("雅迪 \(profile.title)", forSegmentAt: 0)
    }

    @objc private func yadeaSizeChanged() {
        UserDefaults.standard.set(selectedYadeaProfile.rawValue, forKey: YadeaInstrumentProfile.storageKey)
        refreshYadeaSizeLabel()
        yadeaOutputSettingsPage?.reload()
    }

    @objc private func yadeaCalibrationChanged() {
        guard running, outputMode == .yadea else { return }
        receiver.setYadeaCalibrationEnabled(yadeaCalibrationSwitch.isOn)
        yadeaOutputSettingsPage?.reload()
    }

    private func yadeaDisplayAreaPage() -> SettingsPageController {
        let profile = selectedYadeaProfile
        let editor = YadeaDisplayAreaEditor(profile: profile, area: .saved(for: profile))
        editor.onPreview = { [weak self] area in
            guard let self, self.running, self.outputMode == .yadea, self.yadeaCalibrationSwitch.isOn else { return }
            self.receiver.setYadeaDisplayArea(area)
        }
        let controls = editor.labels.indices.map {
            yadeaSliderRow(editor.labels[$0], slider: editor.sliders[$0], value: editor.values[$0])
        }
        let controller = page("显示区域 · \(profile.title)") { [weak self] in
            [SettingsSection("有效显示区域", footer: "单位为像素。打开动态校准测试图时，拖动可在仪表上预览。", [.view(editor.preview)] + controls),
             SettingsSection(footer: "各尺寸单独保存。直接返回会取消尚未应用的更改。", [
                .action("恢复默认") { editor.restoreDefault() },
                .action("应用") {
                    guard let self else { return }
                    editor.area.save(for: profile)
                    if self.running && self.outputMode == .yadea { self.receiver.setYadeaDisplayArea(editor.area) }
                    self.yadeaOutputSettingsPage?.navigationController?.popViewController(animated: true)
                }
             ])]
        }
        controller.onLeave = { [weak self] in
            guard let self, self.running, self.outputMode == .yadea, self.yadeaCalibrationSwitch.isOn else { return }
            self.receiver.setYadeaDisplayArea(.saved(for: profile))
        }
        return controller
    }

    @objc private func yadeaFramingChanged() {
        refreshYadeaFramingLabels()
        UserDefaults.standard.set(yadeaScalePercent, forKey: "yadeaScalePercent")
        UserDefaults.standard.set(yadeaVerticalPercent, forKey: "yadeaVerticalPercent")
        receiver.updateYadeaFraming(scalePercent: yadeaScalePercent, verticalPercent: yadeaVerticalPercent)
        if !running { refreshVideoOutputSummary() }
    }
    /// 「标题 ——— 滑块 ——— 数值」形式的整行控件。
    private func yadeaSliderRow(_ title: String, slider: UISlider, value: UILabel) -> SettingsRow {
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        value.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        value.textColor = .secondaryLabel
        value.textAlignment = .right
        value.setContentHuggingPriority(.required, for: .horizontal)
        value.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [label, slider, value])
        row.spacing = 12
        row.alignment = .center
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        return .view(row)
    }

    @objc private func zeehoFrameRateChanged() {
        guard !running else { return }
        UserDefaults.standard.set(selectedZeehoFrameRate.rawValue, forKey: "zeehoSEPlusFrameRate")
        refreshVideoOutputSummary()
        reloadVisibleSettings()
    }
    @objc private func zeehoVideoSettingsChanged() {
        guard !running else { return }
        UserDefaults.standard.set(selectedZeehoCanvas.rawValue, forKey: "zeehoSEPlusCanvas")
        UserDefaults.standard.set(zeehoSEPlusVideoModeControl.selectedSegmentIndex, forKey: "zeehoSEPlusVideoMode")
        updateVideoAspect()
        refreshVideoOutputSummary()
        reloadVisibleSettings()
    }
    @objc private func zeehoAutomaticAddressChanged() {
        UserDefaults.standard.set(zeehoSEPlusAutomaticSwitch.isOn, forKey: "zeehoSEPlusAutomaticAddress")
        UserDefaults.standard.set(zeeho62AutomaticSwitch.isOn, forKey: "zeeho62AutomaticAddress")
        refreshVideoOutputSummary()
        reloadVisibleSettings()
    }
    @objc private func audioSettingChanged() {
        UserDefaults.standard.set(selectedSoundOutput.rawValue, forKey: "soundOutput")
    }
    @objc private func receiverNameChanged() {
        guard !running else { return }
        UserDefaults.standard.set(nameField.text ?? "YadaFlow", forKey: "receiverName")
    }

    /// Shows settings and, when needed, takes the user to the relevant connection settings.
    // MARK: - 底部功能栏

    /// 三栏页签：连接 / 设置 / 日志。
    private func buildTabBar(_ connect: UIScrollView) {
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        tabBar.backgroundColor = .systemBackground

        let hairline = UIView()
        hairline.backgroundColor = .separator
        hairline.translatesAutoresizingMaskIntoConstraints = false
        tabBar.addSubview(hairline)

        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false
        tabBar.addSubview(row)

        let items: [(String, String)] = [
            ("dot.radiowaves.left.and.right", CWL("连接")),
            ("gearshape", CWL("设置")),
            ("doc.text", CWL("日志"))
        ]
        for (index, item) in items.enumerated() {
            var configuration = UIButton.Configuration.plain()
            configuration.image = UIImage(systemName: item.0)
            configuration.title = item.1
            configuration.imagePlacement = .top
            configuration.imagePadding = 3
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 4, bottom: 4, trailing: 4)
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = UIFont.systemFont(ofSize: 10.5, weight: .medium)
                return outgoing
            }
            let button = UIButton(configuration: configuration)
            button.tag = index
            button.addAction(UIAction { [weak self] _ in self?.selectTab(index) }, for: .touchUpInside)
            row.addArrangedSubview(button)
            tabButtons.append(button)
        }

        bottomActionBar.translatesAutoresizingMaskIntoConstraints = false
        bottomActionBar.backgroundColor = RideInk.background
        let ctaHairline = UIView()
        ctaHairline.backgroundColor = .separator
        ctaHairline.translatesAutoresizingMaskIntoConstraints = false
        bottomActionBar.addSubview(ctaHairline)
        startButton.translatesAutoresizingMaskIntoConstraints = false
        bottomActionBar.addSubview(startButton)
        view.addSubview(bottomActionBar)

        [settingsHost, logHost].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            $0.backgroundColor = .systemGroupedBackground
            $0.isHidden = true
            view.addSubview($0)
        }
        view.addSubview(tabBar)

        NSLayoutConstraint.activate([
            tabBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tabBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tabBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -50),
            hairline.topAnchor.constraint(equalTo: tabBar.topAnchor),
            hairline.leadingAnchor.constraint(equalTo: tabBar.leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: tabBar.trailingAnchor),
            hairline.heightAnchor.constraint(equalToConstant: 0.5),
            row.topAnchor.constraint(equalTo: tabBar.topAnchor),
            row.leadingAnchor.constraint(equalTo: tabBar.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: tabBar.trailingAnchor),
            row.heightAnchor.constraint(equalToConstant: 50),
            bottomActionBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomActionBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomActionBar.bottomAnchor.constraint(equalTo: tabBar.topAnchor),
            ctaHairline.topAnchor.constraint(equalTo: bottomActionBar.topAnchor),
            ctaHairline.leadingAnchor.constraint(equalTo: bottomActionBar.leadingAnchor),
            ctaHairline.trailingAnchor.constraint(equalTo: bottomActionBar.trailingAnchor),
            ctaHairline.heightAnchor.constraint(equalToConstant: 0.5),
            startButton.topAnchor.constraint(equalTo: bottomActionBar.topAnchor, constant: 10),
            startButton.bottomAnchor.constraint(equalTo: bottomActionBar.bottomAnchor, constant: -12),
            startButton.leadingAnchor.constraint(equalTo: bottomActionBar.leadingAnchor, constant: 16),
            startButton.trailingAnchor.constraint(equalTo: bottomActionBar.trailingAnchor, constant: -16),
            connect.bottomAnchor.constraint(equalTo: bottomActionBar.topAnchor),
            settingsHost.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            settingsHost.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            settingsHost.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            settingsHost.bottomAnchor.constraint(equalTo: tabBar.topAnchor),
            logHost.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            logHost.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            logHost.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            logHost.bottomAnchor.constraint(equalTo: tabBar.topAnchor)
        ])

        // 日志页：顶部标题栏 + 整页只读文本，和首页日志共用一份内容。
        let logHeader = UIView()
        logHeader.translatesAutoresizingMaskIntoConstraints = false
        let logTitle = UILabel()
        logTitle.text = CWL("运行日志")
        logTitle.font = .systemFont(ofSize: 17, weight: .semibold)
        logTitle.translatesAutoresizingMaskIntoConstraints = false
        let logClear = UIButton(type: .system)
        logClear.setTitle(CWL("清空"), for: .normal)
        logClear.titleLabel?.font = .systemFont(ofSize: 15)
        logClear.translatesAutoresizingMaskIntoConstraints = false
        logClear.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.lines.removeAll()
            self.tabLogView.text = ""
            self.logView.text = ""
        }, for: .touchUpInside)
        let history = UIButton(type: .system)
        history.setTitle("会话记录", for: .normal)
        history.translatesAutoresizingMaskIntoConstraints = false
        history.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let navigation = UINavigationController(rootViewController: self.sessionLogsPage())
            navigation.topViewController?.navigationItem.leftBarButtonItem = UIBarButtonItem(
                systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
            self.present(navigation, animated: true)
        }, for: .touchUpInside)
        logHeader.addSubview(logTitle)
        logHeader.addSubview(logClear)
        logHeader.addSubview(history)
        logHost.addSubview(logHeader)

        tabLogView.translatesAutoresizingMaskIntoConstraints = false
        tabLogView.isEditable = false
        tabLogView.alwaysBounceVertical = true
        tabLogView.backgroundColor = .systemGroupedBackground
        tabLogView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        tabLogView.textColor = .label
        tabLogView.textContainerInset = UIEdgeInsets(top: 16, left: 14, bottom: 24, right: 14)
        tabLogView.text = lines.joined(separator: "\n")
        logHost.addSubview(tabLogView)
        NSLayoutConstraint.activate([
            logHeader.topAnchor.constraint(equalTo: logHost.topAnchor),
            logHeader.leadingAnchor.constraint(equalTo: logHost.leadingAnchor),
            logHeader.trailingAnchor.constraint(equalTo: logHost.trailingAnchor),
            logHeader.heightAnchor.constraint(equalToConstant: 46),
            logTitle.leadingAnchor.constraint(equalTo: logHeader.leadingAnchor, constant: 18),
            logTitle.centerYAnchor.constraint(equalTo: logHeader.centerYAnchor),
            logClear.trailingAnchor.constraint(equalTo: logHeader.trailingAnchor, constant: -18),
            logClear.centerYAnchor.constraint(equalTo: logHeader.centerYAnchor),
            history.trailingAnchor.constraint(equalTo: logClear.leadingAnchor, constant: -16),
            history.centerYAnchor.constraint(equalTo: logHeader.centerYAnchor),
            tabLogView.topAnchor.constraint(equalTo: logHeader.bottomAnchor),
            tabLogView.bottomAnchor.constraint(equalTo: logHost.bottomAnchor),
            tabLogView.leadingAnchor.constraint(equalTo: logHost.leadingAnchor),
            tabLogView.trailingAnchor.constraint(equalTo: logHost.trailingAnchor)
        ])

        selectTab(0)
    }

    /// 切换页签，同时把设置页按需内嵌进来。
    private func selectTab(_ index: Int) {
        if index != 0 { stopRideBootPreview() }
        if index == 0 { refreshHomeReadinessUI() }
        let leavingSettings = selectedTab == 1 && index != 1
        selectedTab = index
        view.backgroundColor = index == 0 ? RideInk.background : .systemGroupedBackground
        tabBar.backgroundColor = index == 0 ? RideInk.pair(0xfcfdff, 0x111822) : .systemBackground
        if index == 1 { ensureSettingsEmbedded() }
        connectScroll.isHidden = index != 0
        bottomActionBar.isHidden = index != 0
        settingsHost.isHidden = index != 1
        logHost.isHidden = index != 2
        let selectedSymbols = ["dot.radiowaves.left.and.right", "gearshape.fill", "doc.text.fill"]
        let normalSymbols = ["dot.radiowaves.left.and.right", "gearshape", "doc.text"]
        for (position, button) in tabButtons.enumerated() {
            let on = position == index
            let weight: UIImage.SymbolWeight = (position == 0 && on) ? .semibold : .regular
            let cfg = UIImage.SymbolConfiguration(pointSize: 17, weight: weight)
            button.configuration?.image = UIImage(systemName: on ? selectedSymbols[position] : normalSymbols[position], withConfiguration: cfg)
            button.configuration?.baseForegroundColor = index == 0
                ? (on ? RideInk.accent : RideInk.note) : (on ? .label : .tertiaryLabel)
        }
        if index != 1 { view.endEditing(true) }
        navigationController?.setNavigationBarHidden(index != 0, animated: false)
        if index == 2 {
            tabLogView.text = lines.joined(separator: "\n")
            let end = tabLogView.text.utf16.count
            if end > 0 { tabLogView.scrollRangeToVisible(NSRange(location: end - 1, length: 1)) }
        }
        if leavingSettings { settingsDismissed() }
    }

    /// 把设置页作为子控制器嵌进第二个页签。
    private func ensureSettingsEmbedded() {
        guard embeddedSettings == nil else { return }
        let root = rootSettingsPage()
        let navigation = UINavigationController(rootViewController: root)
        navigation.navigationBar.prefersLargeTitles = false
        navigation.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(navigation)
        settingsHost.addSubview(navigation.view)
        NSLayoutConstraint.activate([
            navigation.view.topAnchor.constraint(equalTo: settingsHost.topAnchor),
            navigation.view.bottomAnchor.constraint(equalTo: settingsHost.bottomAnchor),
            navigation.view.leadingAnchor.constraint(equalTo: settingsHost.leadingAnchor),
            navigation.view.trailingAnchor.constraint(equalTo: settingsHost.trailingAnchor)
        ])
        navigation.didMove(toParent: self)
        embeddedSettings = navigation
        settingsNavigation = navigation
    }

    func revealSettings(wifi: Bool = false, output: Bool = false) {
        view.endEditing(true)
        ensureSettingsEmbedded()
        selectTab(1)
        guard let navigation = embeddedSettings else { return }
        if wifi, activeWiFiForm == nil {
            navigation.popToRootViewController(animated: false)
            navigation.pushViewController(wifiPage(), animated: true)
            return
        }
        if output {
            navigation.popToRootViewController(animated: false)
            navigation.pushViewController(headUnitPage(), animated: false)
        }
    }

    fileprivate func settingsDismissed() {
        view.endEditing(true)
        UserDefaults.standard.set(nameField.text ?? "YadaFlow", forKey: "receiverName")
        saveHeadUnitOutput()
        refreshNetworkSummary(); refreshVideoOutputSummary(); updateVideoAspect()
        updatePictureInPicturePolicy()
    }

    private var editingLockedFooter: String? { running ? CWL("CarPlay 运行中，停止后才能修改这些设置。") : nil }
    private func onOff(_ toggle: UISwitch) -> () -> String? { { toggle.isOn ? CWL("开") : CWL("关") } }
    private func page(_ title: String, _ build: @escaping () -> [SettingsSection]) -> SettingsPageController {
        SettingsPageController(title: title, build: build)
    }
    private func alert(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: CWL("好"), style: .default))
        let presenter: UIViewController = selectedTab == 1 ? (settingsNavigation ?? self) : self
        presenter.present(alert, animated: true)
    }

    private func aboutLinks() -> [SettingsRow] {
        [
            .externalLink(CWL("GitHub 项目"), icon: ("chevron.left.forwardslash.chevron.right", .systemIndigo)) {
                UIApplication.shared.open(Self.projectURL)
            },
            .externalLink(CWL("作者主页"), icon: ("music.note", .systemPink)) {
                UIApplication.shared.open(Self.authorURL)
            },
            .page("请喝咖啡", icon: ("heart.fill", .systemOrange)) { YadeaTipViewController() },
        ]
    }

    private func usagePage() -> SettingsPageController {
        page(CWL("使用教程")) {
            [
                SettingsSection(CWL("1. 先连 Wi-Fi"), [
                    .guide(CWL("让 iPhone 加入 Wi-Fi"), icon: ("wifi", .systemBlue),
                           CWL("在 iPhone 的 Wi-Fi 设置中加入雅迪仪表热点。")),
                    .guide(CWL("选择同名预设"), icon: ("list.bullet", .systemBlue),
                           CWL("回到 App，打开「设置 › 我的车辆」，添加或选择刚连接的仪表网络。"))
                ]),
                SettingsSection(CWL("2. 启动雅迪投屏"), [
                    .guide(CWL("雅迪仪表"), icon: ("display", .systemIndigo),
                           CWL("在首页选择车型和尺寸，在仪表上打开投屏，点击「开始投屏」。连接后可打开骑行表盘。")),
                    .guide(CWL("网页浏览器（HTTP CarPlay）"), icon: ("globe", .systemTeal),
                           CWL("在「设置 › 高级设置 › 输出方式」选择浏览器，确保接收设备与 iPhone 连同一 Wi-Fi，启动 CarPlay 后在浏览器打开首页「更多连接选项」显示的 HTTP 地址（默认端口 9888）即可观看并触控。"))
                ]),
                SettingsSection("3. 骑行与后台", [
                    .guide("骑行导航", icon: ("location", .systemBlue),
                           "打开骑行表盘，点「骑行导航」搜索目的地。Apple 地图无需 Key。选择高德时需配置自己的 Web 服务 Key。"),
                    .guide("锁屏与画中画", icon: ("pip", .systemIndigo),
                           "在 iPhone 设置 › 通用 › CarPlay 中允许锁定时使用。画中画自动开启还需在系统画中画设置中启用。后台会增加耗电，地图超出缓存范围时显示路线示意。"),
                    .guide("更新车型", icon: ("arrow.down.circle", .systemBlue),
                           "停止连接后，在首页「快速更新」导入车型文件或选择 GitHub 链接。")
                ]),
                SettingsSection(CWL("4. 常见问题"), [
                    .guide(CWL("卡在正在连接"), icon: ("arrow.clockwise", .systemOrange),
                           CWL("核对 iPhone 连的 Wi-Fi 和预设是否同名。仍连不上，关开一次 Wi-Fi，回到 App 重新启动。")),
                    .guide(CWL("仪表没有画面"), icon: ("display", .systemPurple),
                           CWL("确认仪表已打开投屏，并在「输出设置」核对仪表 IP。先结束其他投屏。")),
                    .guide(CWL("音乐组件仅支持 Apple Music"), icon: ("music.note", .systemPink),
                           CWL("受 iOS 系统沙盒限制，仪表音乐组件仅支持同步 Apple Music（系统自带音乐）的歌名、封面与进度，暂不支持读取网易云音乐、QQ 音乐等第三方音乐 App。使用其他音乐软件时，可在「设置 › 表盘与外观 › 仪表小组件布局」中将该卡槽替换为导航、功率弧表、BMS 或加速计时器。"))
                ])
            ]
        }
    }

    private func httpsHelpPage() -> SettingsPageController {
        page(CWL("HTTPS 低延迟")) {
            [
                SettingsSection(CWL("从 HTTP 接收页开始"), footer: CWL("在接收设备上打开 HTTP 接收页，点「配置 HTTPS」，再按页面步骤为该设备安装证书。"), []),
                SettingsSection(CWL("iPhone 和 iPad"), footer: CWL("下载描述文件后，在系统设置安装，再前往「通用 › 关于本机 › 证书信任设置」开启完全信任，最后打开 HTTPS 地址。"), []),
                SettingsSection("Android", footer: CWL("下载 Android 证书，按接收页指引在系统设置中安装为 CA 证书，再打开 HTTPS 地址。系统菜单名称随品牌而异。"), [])
            ]
        }
    }

    private var installedAppVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "YadeaDisplayVersion") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "0"
    }

    // MARK: Root

    fileprivate func rootSettingsPage() -> SettingsPageController {
        page("设置") { [unowned self] in
            var connection: [SettingsRow] = [
                .page("我的车辆", icon: ("car.fill", .systemBlue), detail: { [unowned self] in
                    self.rememberedVehicleName ?? WiFiPresetStore.selected()?.ssid
                }) { [unowned self] in self.myVehiclesPage() },
                .control("自动连接", icon: ("bolt.car", .systemBlue), autoConnectSwitch),
                .page(CarWithinLanguage.isEnglish ? "Shortcuts" : "快捷指令", icon: ("link", .systemBlue)) { [unowned self] in
                    self.rideShortcutsSettingsPage()
                }
            ]
            connection.append(.page(CWL("蓝牙重连"), icon: ("antenna.radiowaves.left.and.right", .systemBlue), detail: { [unowned self] in
                self.yadeaBluetooth.savedDevice?.name ?? CWL("未选择")
            }) { [unowned self] in self.yadeaBluetoothPage() })
            return [
                SettingsSection("车辆与连接", connection),
                SettingsSection("骑行体验", [
                    .page("表盘与外观", icon: ("speedometer", .systemBlue)) { [unowned self] in self.rideAppearancePage() },
                    .page("导航设置", icon: ("location.fill", .systemIndigo)) { [unowned self] in self.navFirstPage() },
                    .page("电池与 BMS", icon: ("battery.100", .systemGreen)) { [unowned self] in self.antBMS.settingsPage() },
                    .page("音乐组件", icon: ("music.note", .systemPink)) { [unowned self] in self.rideMusicPage() }
                ]),
                SettingsSection("投屏设置", [
                    .page("画面与音质", icon: ("rectangle.on.rectangle", .systemGreen)) { [unowned self] in self.projectionMediaPage() },
                    .control("锁屏后台运行", icon: ("lock.fill", .systemPurple), keepAliveSwitch),
                    .control("画中画", icon: ("pip.fill", .systemIndigo), pictureInPictureTiming)
                ]),
                SettingsSection("支持与帮助", [
                    .page("使用教程", icon: ("book.fill", .systemOrange)) { [unowned self] in self.usagePage() },
                    .page("高级设置", icon: ("slider.horizontal.3", .systemGray)) { [unowned self] in self.advancedProjectionPage() },
                    .page("关于 YadaFlow", icon: ("info.circle.fill", .systemGray)) { [unowned self] in self.aboutPage() }
                ])
            ]
        }
    }

    private func rideShortcutsSettingsPage() -> SettingsPageController {
        let english = CarWithinLanguage.isEnglish
        let link = "yadaflow://start"
        let name = english ? "Shortcuts" : "快捷指令"

        func shortcutsURL(_ destination: String) {
            guard let url = URL(string: destination) else { return }
            UIApplication.shared.open(url, options: [:]) { [weak self] opened in
                if !opened {
                    self?.alert(name, english ? "Open Apple Shortcuts on your iPhone to continue." : "请在 iPhone 上手动打开苹果「快捷指令」继续设置。")
                }
            }
        }

        return page(name) { [unowned self] in
            let hasSavedHotspot = WiFiPresetStore.selected() != nil
            let selectedWiFiText: String
            if hasSavedHotspot {
                selectedWiFiText = english ? "Choose your own instrument Wi-Fi only. Don’t choose Any Network."
                                           : "只选你自己的车机 Wi-Fi，不要选「任何网络」。"
            } else {
                selectedWiFiText = english ? "No instrument hotspot is saved. Select or save your hotspot under My Vehicles first."
                                           : "还没保存仪表热点。先到「我的车辆」选择或保存车机 Wi-Fi。"
            }
            var wifiRows: [SettingsRow] = [
                .guide(english ? "1. Trigger: join the instrument Wi-Fi" : "1. 触发条件：加入车机 Wi-Fi",
                       icon: ("wifi", .systemBlue), selectedWiFiText),
                .guide(english ? "2. Action: Open URLs" : "2. 动作：打开 URL",
                       icon: ("link", .systemIndigo),
                       english ? "In Shortcuts → Automation → + → Wi-Fi, choose the saved network, pick Run Immediately, then add Open URLs and paste the start link."
                               : "在苹果「快捷指令 → 自动化 → ＋ → Wi-Fi」选热点，设为「立即运行」，添加「打开 URL」并粘贴启动链接。")
            ]
            if !hasSavedHotspot {
                wifiRows.append(.page(english ? "Go to My Vehicles" : "前往我的车辆", icon: ("car.fill", .systemBlue)) { [unowned self] in
                    self.myVehiclesPage()
                })
            } else {
                wifiRows.append(.externalLink(english ? "Open Shortcuts to set it up" : "去「快捷指令」设置自动化",
                                             icon: ("arrow.up.forward.app", .systemBlue)) {
                    shortcutsURL("shortcuts://")
                })
            }
            return [
                SettingsSection(english ? "Start when Wi-Fi connects" : "连上车机 Wi-Fi 后自动启动",
                    footer: english ? "Set up the automation in Apple Shortcuts. This page does not create or enable it."
                                    : "需要在苹果「快捷指令」里手动建自动化。这个页面不会替你启用。", wifiRows),
                SettingsSection(english ? "Run manually" : "手动一键启动",
                    footer: english ? "Join your instrument Wi-Fi before running this shortcut. It does not join Wi-Fi for you."
                                    : "先连上仪表 Wi-Fi，再运行快捷指令。它不会替 iPhone 连接热点。", [
                    .action(english ? "Copy start link" : "复制启动链接", icon: ("doc.on.doc", .systemBlue)) { [unowned self] in
                        UIPasteboard.general.string = link
                        self.alert(name, english ? "Copied: " + link : "已复制：" + link)
                    },
                    .externalLink(english ? "Create a manual shortcut" : "新建手动快捷指令",
                                  icon: ("plus.app", .systemBlue)) { shortcutsURL("shortcuts://create-shortcut") },
                    .guide(english ? "Add the Open URLs action" : "添加「打开 URL」",
                           icon: ("link", .systemIndigo), link)
                ]),
                SettingsSection(english ? "Test it before riding" : "停车验证", [
                    .guide(english ? "First test with the phone unlocked" : "先在解锁状态下测试",
                           icon: ("checkmark.circle", .systemTeal),
                           english ? "Disconnect and rejoin the instrument hotspot and check that YadaFlow opens. An existing Wi-Fi connection does not trigger it again."
                                   : "断开后重新加入仪表热点，看 YadaFlow 是否打开。手机已经连着时，不会重复触发。"),
                    .guide(english ? "If it doesn’t open while locked" : "锁屏没打开怎么办",
                           icon: ("lock", .systemOrange),
                           english ? "Locked-screen behavior can vary. If it doesn’t open, unlock and use the manual shortcut."
                                   : "锁屏能否唤起 App 要实测。没打开就解锁，改用手动快捷指令。")
                ])
            ]
        }
    }

    private func myVehiclesPage() -> SettingsPageController {
        page("我的车辆") { [unowned self] in
            var connection: [SettingsRow] = []
            if needsNetworkDetails {
                connection.append(.page(CWL("添加仪表网络"), icon: ("wifi", .systemBlue), detail: { [unowned self] in
                    self.running || self.waitingForNetwork ? nil : CWL("Wi-Fi")
                }) { [unowned self] in self.wifiForm(adding: true) })
            }
            connection.append(.page(CWL("选择网络"), icon: ("list.bullet", .systemBlue), detail: { WiFiPresetStore.selected()?.ssid ?? CWL("未选择") }) { [unowned self] in self.presetsPage() })
            connection.append(.page(CWL("已记住的车机"), icon: ("checkmark.shield.fill", .systemGreen), detail: { [unowned self] in
                self.rememberedVehicleName ?? CWL("尚未连接")
            }) { [unowned self] in self.rememberedVehiclePage() })

            return [SettingsSection("连接管理", connection)]
        }
    }

    private func rideAppearancePage() -> SettingsPageController {
        page("表盘与外观") { [unowned self] in
            [SettingsSection("骑行表盘", [
                .control("表盘主题", yadeaDashboardStyleControl),
                .control("表盘配色", yadeaDashboardThemeControl),
                .page("仪表小组件布局") { [unowned self] in self.yadeaSideWidgetsPage() }
            ]), SettingsSection("应用与 CarPlay", [.control("外观", appearanceControl)])]
        }
    }

    private func rideMusicPage() -> SettingsPageController {
        page("音乐组件") { [unowned self] in
            [SettingsSection(footer: "支持 Apple Music 歌名、封面和播放进度。请在对应表盘的组件布局中选择音乐。", [
                .page("M Power 组件") { [unowned self] in self.yadeaSideWidgetsPage() },
                .page("领航组件") { [unowned self] in self.navFirstPage() }
            ])]
        }
    }

    private func projectionMediaPage() -> SettingsPageController {
        page("画面与音质") { [unowned self] in
            var outputRows: [SettingsRow] = []
            outputRows.append(.page(CWL("画面"), icon: ("rectangle.on.rectangle", .systemGreen), detail: { [unowned self] in
                if self.outputMode == .zeehoSEPlus { return CWL("跟随仪表上报尺寸") }
                return self.outputMode.usesInstrumentWiFi ? CWL("仪表固定尺寸") : self.followsCarScreen ? CWL("跟随车机") : self.resolutionControl.selectedTitle.components(separatedBy: "（").first
            }) { [unowned self] in self.displayPage() })
            outputRows.append(.page(CWL("声音"), icon: ("speaker.wave.2.fill", .systemOrange), detail: { [unowned self] in
                switch self.soundOutput {
                case .carWithin: return CWL("接收设备播放")
                case .phone: return CWL("iPhone 输出")
                case .browser: return CWL("Wi-Fi 伴音")
                }
            }) { [unowned self] in self.soundPage() })
            return [SettingsSection("投屏", outputRows)]
        }
    }

    private func advancedProjectionPage() -> SettingsPageController {
        page("高级设置") { [unowned self] in
            var outputRows: [SettingsRow] = [
                .control(CWL("输出方式"), icon: ("network", .systemBlue), outputModeControl),
                .page(CWL("输出设置"), icon: ("slider.horizontal.3", .systemGray)) { [unowned self] in self.headUnitPage() },
            ]
            if outputMode == .browser {
                outputRows.append(.page(CWL("HTTPS 设置"), icon: ("lock.shield", .systemBlue)) { [unowned self] in self.httpsSettingsPage() })
            }
            outputRows.append(.control(CWL("驾驶位"), icon: ("steeringwheel", .systemTeal), driveControl))
            outputRows.append(.page(CWL("车辆"), icon: ("car.fill", .systemTeal)) { [unowned self] in self.vehiclePage() })

            return [
                SettingsSection("输出", outputRows),
                SettingsSection("维护", [
                    .page("诊断", icon: ("stethoscope", .systemTeal)) { [unowned self] in self.diagnosticsPage() }
                ])
            ]
        }
    }

    /// 设置页顶部的当前配置摘要。
    private func summaryCardView() -> UIView {
        let card = UIView()
        let icon = UIImageView(image: UIImage(systemName: "car.side.fill"))
        icon.tintColor = .label
        icon.contentMode = .scaleAspectFit
        icon.widthAnchor.constraint(equalToConstant: 30).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 30).isActive = true
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let title = UILabel()
        title.text = currentOutputTitle
        title.font = .preferredFont(forTextStyle: .headline)
        title.adjustsFontForContentSizeCategory = true
        let plan = planDisplay(for: targetScreen)
        let detail = UILabel()
        detail.text = "\(plan.width)×\(plan.height) · " + (outputMode.usesInstrumentWiFi ? CWL("仪表固定尺寸") : CWL("跟随车机"))
        detail.font = .preferredFont(forTextStyle: .caption1)
        detail.textColor = .secondaryLabel
        detail.adjustsFontForContentSizeCategory = true
        let text = UIStackView(arrangedSubviews: [title, detail])
        text.axis = .vertical; text.spacing = 2
        let dot = UIView()
        dot.backgroundColor = rememberedVehicleName == nil ? .tertiaryLabel : ((UserDefaults.standard.object(forKey: "autoConnect") as? Bool) ?? true ? .systemGreen : .tertiaryLabel)
        dot.layer.cornerRadius = 3
        dot.widthAnchor.constraint(equalToConstant: 6).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 6).isActive = true
        dot.setContentHuggingPriority(.required, for: .horizontal)
        let note = UILabel()
        let auto = (UserDefaults.standard.object(forKey: "autoConnect") as? Bool) ?? true
        if let name = rememberedVehicleName {
            note.text = CWL("已记住 {1} · {2}", [name, auto ? CWL("开机自动连接") : CWL("仅手动启动")])
        } else {
            note.text = CWL("还没有连接记录，第一次出画面后自动记住")
        }
        note.font = .preferredFont(forTextStyle: .caption2)
        note.textColor = .secondaryLabel
        note.numberOfLines = 0
        note.adjustsFontForContentSizeCategory = true
        let noteRow = UIStackView(arrangedSubviews: [dot, note])
        noteRow.axis = .horizontal; noteRow.alignment = .top; noteRow.spacing = 6
        let top = UIStackView(arrangedSubviews: [icon, text])
        top.axis = .horizontal; top.alignment = .center; top.spacing = 12
        let cardStack = UIStackView(arrangedSubviews: [top, noteRow])
        cardStack.axis = .vertical; cardStack.spacing = 11
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(cardStack)
        NSLayoutConstraint.activate([
            cardStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 4),
            cardStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -4),
            cardStack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            cardStack.trailingAnchor.constraint(equalTo: card.trailingAnchor)
        ])
        return card
    }

    private func yadeaBluetoothPage() -> SettingsPageController {
        let controller = page(CWL("雅迪蓝牙重连")) { [unowned self] in
            var controls: [SettingsRow] = [
                .info(CWL("已保存的蓝牙设备"), self.yadeaBluetooth.savedDevice?.name ?? CWL("尚未选择设备"))
            ]
            if let status = self.yadeaBluetooth.status {
                controls.append(.info(CWL("连接状态"), status))
            }
            if !self.running {
                if self.yadeaBluetooth.scanning {
                    controls.append(.action(CWL("停止扫描")) { [unowned self] in self.yadeaBluetooth.stopScan() })
                } else {
                    controls.append(.action(CWL("扫描附近蓝牙设备"), icon: ("magnifyingglass", .systemBlue)) { [unowned self] in
                        self.yadeaBluetooth.scan()
                    })
                }
                if self.yadeaBluetooth.savedDevice != nil {
                    controls.append(.action(CWL("忘记蓝牙设备"), destructive: true) { [unowned self] in self.yadeaBluetooth.forget() })
                }
            }
            var sections = [SettingsSection(footer: CWL("车辆通电后，选择你自己的仪表设备。连接成功会记住设备，开启「开机自动连接」后，打开 App 会尝试重连。投屏需要先加入仪表 Wi-Fi。"), controls)]
            if !self.running, !self.yadeaBluetooth.devices.isEmpty {
                let rows = self.yadeaBluetooth.devices.map { device in
                    SettingsRow.action(device.name, detail: { String(device.id.uuidString.suffix(4)) }) { [unowned self] in
                        self.yadeaBluetooth.choose(device)
                    }
                }
                sections.append(SettingsSection(CWL("附近的低功耗蓝牙设备"), rows))
            }
            return sections
        }
        controller.onLeave = { [weak self] in
            self?.yadeaBluetooth.stopScan()
        }
        return controller
    }

    fileprivate func rememberedVehiclePage() -> SettingsPageController {
        page(CWL("已记住的车机")) { [unowned self] in
            guard let name = self.rememberedVehicleName else {
                return [SettingsSection(footer: CWL("还没有连接记录。第一次启动并出画面后会记住当前车机。"), [])]
            }
            return [
                SettingsSection([
                    .info(CWL("车机"), name),
                    .info(CWL("上次连接"), self.lastConnectedText ?? CWL("暂无记录")),
                    .info(CWL("当前输出"), self.currentOutputTitle)
                ]),
                SettingsSection(footer: CWL("忘记后会清除连接记录，下次需要手动启动。"), [
                    .action(CWL("忘记这台车机"), destructive: true) { [unowned self] in self.forgetVehicle() }
                ])
            ]
        }
    }

    // MARK: CarPlay 画面

    fileprivate func displayPage() -> SettingsPageController {
        page(CWL("画面")) { [unowned self] in
            if let cfmoto = cfmotoProfile {
                let name = outputMode == .cfmoto5 ? "春风 5 寸" : "春风 6.2 寸"
                return [
                    SettingsSection(name, [.info(CWL("仪表画面"), "\(cfmoto.width)×\(cfmoto.height) · H.264 · PXC(TCP) · \(cfmoto.fps) FPS")]),
                    SettingsSection(CWL("图标"), [.control(CWL("CarPlay 图标大小"), icon: ("square.grid.2x2.fill", .systemPurple), iconSizeControl)])
                ]
            }
            if let profile = outputMode.zeehoProfile {
                let size = profile != .zeeho62 ? "跟随仪表上报尺寸" : profile.preferredSize.description
                return [
                    SettingsSection(outputMode.title, [.info(CWL("仪表画面"), "\(size) · H.264 · 目标 \(selectedZeehoFrameRate.rawValue) FPS")]),
                    SettingsSection(CWL("图标"), [.control(CWL("CarPlay 图标大小"), icon: ("square.grid.2x2.fill", .systemPurple), iconSizeControl)])
                ]
            }
            if let preset = importedVehicle {
                let canvas = preset.declaredSourceCanvas
                return [
                    SettingsSection(preset.displayName, [.info(CWL("本机 CarPlay"), "\(canvas.width)×\(canvas.height) · H.264 · 30 FPS")]),
                    SettingsSection(CWL("图标"), [.control(CWL("CarPlay 图标大小"), icon: ("square.grid.2x2.fill", .systemPurple), iconSizeControl)])
                ]
            }
            if let mode = outputMode.ninebotMode {
                let format: String
                switch mode {
                case .fiveInch: format = CWL("848×480 · H.264 · 最高 30 FPS")
                case .sevenInch: format = CWL("1024×600 · H.264 · 最高 25 FPS")
                case .fourThreeInch: format = CWL("480×272 · JPEG · 最高 10 FPS")
                }
                return [
                    SettingsSection(outputMode.title, [
                        .info(CWL("仪表画面"), format)
                    ]),
                    SettingsSection(CWL("图标"), [.control(CWL("CarPlay 图标大小"), icon: ("square.grid.2x2.fill", .systemPurple), iconSizeControl)])
                ]
            }
            if outputMode == .tailing {
                return [
                    SettingsSection(CWL("台铃 4.3 寸"), footer: CWL("选择台铃输出时自动使用匹配的画面参数；切回其他输出后恢复原设置。"), [
                        .info(CWL("仪表画面"), CWL("480×272 · JPEG · 最高 20 FPS")),
                        .info(CWL("本机 CarPlay"), "960×544 · H.264 · 30 FPS")
                    ]),
                    SettingsSection(CWL("图标"), [.control(CWL("CarPlay 图标大小"), icon: ("square.grid.2x2.fill", .systemPurple), iconSizeControl)])
                ]
            }
            var size: [SettingsRow] = [.control(CWL("画面尺寸"), icon: ("aspectratio.fill", .systemGreen), sizeModeControl)]
            if followsCarScreen {
                size.append(.page(CWL("车机屏幕"), icon: ("display", .systemGreen), detail: { [unowned self] in
                    self.targetScreen?.title ?? CWL("尚未记录")
                }) { [unowned self] in self.screensPage() })
            }
            size.append(.control(followsCarScreen ? CWL("最高分辨率") : CWL("分辨率"), icon: ("arrow.up.left.and.arrow.down.right", .systemGreen), resolutionControl))
            if !followsCarScreen {
                size.append(.control(CWL("画面比例"), icon: ("aspectratio", .systemGreen), aspectRatioControl))
            }
            if UIDevice.current.userInterfaceIdiom == .pad, modeControl.selectedSegmentIndex != 2 {
                size.append(.control(CWL("CarPlay 方向"), icon: ("rotate.right.fill", .systemGreen), orientationControl))
            }
            let plan = planDisplay(for: targetScreen)
            return [
                SettingsSection(footer: (followsCarScreen
                    ? CWL("启动时先用勾选的屏幕或最近一次设置。第一个网页接管后，窗口尺寸变化会在 YadaFlow 回到前台时应用。更大的窗口按最高分辨率等比缩小。")
                    : CWL("选择比例后按分辨率档位计算尺寸，短边至少 320 像素，实际值见下方。2K/4K 会增加发热和带宽。"))
                    + (!followsCarScreen && outputMode != .browser ? CWL("\n此输出受 1920×1080 限制，较长的竖屏比例以实际尺寸为准。") : "")
                    + CWL("\n下次启动：{1}×{2} · {3} FPS · {4}", [String(describing: plan.width), String(describing: plan.height), String(describing: plan.fps), String(describing: plan.codec.displayName)]), size),
                SettingsSection(footer: CWL("自动帧率根据主网页选择 30 或 60 FPS。支持 H.265 的主网页会优先使用 H.265。"), [
                    .control(CWL("视频编码"), icon: ("film.fill", .systemGreen), codecControl),
                    .control(CWL("帧率"), icon: ("gauge.with.dots.needle.67percent", .systemGreen), frameRateControl)
                ]),
                SettingsSection(footer: CWL("浏览器画面持续卡顿时，自动以更轻的画面重启 CarPlay（先降到 30 FPS，再降到 720P），每次连接最多两次。"), [
                    .control(CWL("自动重启"), icon: ("arrow.clockwise", .systemGreen), autoRestartSwitch)
                ]),
                SettingsSection(CWL("图标"), footer: CWL("图标越小，一页放下的越多。可以在「车机屏幕」为不同屏幕保存图标大小。"), [
                    .control(CWL("CarPlay 图标大小"), icon: ("square.grid.2x2.fill", .systemPurple), iconSizeControl)
                ]),
                SettingsSection(footer: editingLockedFooter, [])
            ].filter { !$0.rows.isEmpty || $0.footer != nil }
        }
    }

    /// Third level: screens CWL("跟随车机") has recorded. Tap to tick, swipe to delete.
    fileprivate func screensPage() -> SettingsPageController {
        page(CWL("车机屏幕")) { [unowned self] in
            let screens = CarScreenStore.screens()
            guard !screens.isEmpty else {
                return [SettingsSection(footer: CWL("启动 CarPlay 后，在车机浏览器打开接收页，屏幕会自动记录在这里。"), [])]
            }
            var rows: [SettingsRow] = screens.map { screen in
                var row = SettingsRow.action(screen.title) { CarScreenStore.setDefault(screen.key) }
                row.subtitle = { screen.subtitle }
                row.checked = { CarScreenStore.defaultKeyValue == screen.key }
                row.onDelete = { [unowned self] in
                    CarScreenStore.remove(screen.key)
                    if self.reportedScreen?.key == screen.key { self.reportedScreen = nil }
                }
                return row
            }
            var latest = SettingsRow.action(CWL("不勾选，使用最近一次")) { CarScreenStore.setDefault(nil) }
            latest.checked = { CarScreenStore.defaultKeyValue == nil }
            rows.append(latest)
            let iconRows = screens.map { screen in
                SettingsRow.page(screen.title, detail: {
                    ReceiverConfiguration.iconSizes.first { $0.widthMM == screen.iconWidthMM }?.title ?? CWL("跟随默认")
                }) { [unowned self] in
                    self.screenIconSizePage(key: screen.key, title: screen.title)
                }
            }
            return [
                SettingsSection(footer: CWL("启动时使用勾选的屏幕。左滑可删除。"), rows),
                SettingsSection(CWL("按屏幕设置图标大小"), iconRows)
            ]
        }
    }

    private func screenIconSizePage(key: String, title: String) -> SettingsPageController {
        page(title) {
            guard let screen = CarScreenStore.screens().first(where: { $0.key == key }) else { return [] }
            let choices: [(title: String, width: Int?)] =
                [(CWL("跟随默认"), nil)] + ReceiverConfiguration.iconSizes.map { ($0.title, Optional($0.widthMM)) }
            let rows = choices.map { choice in
                var row = SettingsRow.action(choice.title) { CarScreenStore.setIconWidth(choice.width, for: key) }
                row.checked = { screen.iconWidthMM == choice.width }
                return row
            }
            return [SettingsSection(footer: CWL("设置会在下次使用这块屏幕时应用。"), rows)]
        }
    }

    // MARK: 声音 / 车辆

    fileprivate func soundPage() -> SettingsPageController {
        page(CWL("声音")) { [unowned self] in
            guard outputMode == .browser else {
                let phone = SoundOutput.phone
                return [SettingsSection(footer: phone.explanation + " 停止 CarPlay 后普通音乐仍无声时，先在这里或控制中心选中耳机，并检查媒体音量。", [
                    .info(CWL("声音输出"), CWL("由 iPhone 输出")),
                    .info("当前声音路由", audioRouteDescription),
                    .control("选择耳机或扬声器", icon: ("headphones", .systemOrange), audioRoutePicker)
                ])]
            }
            let choices = SoundOutput.allCases.filter { output in
                switch output {
                case .carWithin: return receivesAudioFromAnotherDevice
                case .phone: return true
                case .browser: return videoOutputSwitch.isOn
                }
            }
            let rows = choices.map { output in
                let icons = ["speaker.wave.2.fill", "iphone", "wifi"]
                var row = SettingsRow.action(output.title, icon: (icons[output.rawValue], .systemOrange)) { [unowned self] in
                    guard !self.running else {
                        self.alert(CWL("请先停止 CarPlay"), CWL("停止后即可修改声音输出。"))
                        return
                    }
                    self.selectedSoundOutput = output
                    self.audioSettingChanged()
                }
                row.subtitle = { output.explanation }
                row.checked = { [unowned self] in self.soundOutput == output }
                return row
            }
            let footer = videoOutputSwitch.isOn
                ? CWL("更改在下次启动 CarPlay 时生效。使用 Wi-Fi 伴音时，通话和 Siri 留在 iPhone。")
                : CWL("打开局域网接收页后可使用 Wi-Fi 伴音。更改在下次启动 CarPlay 时生效。")
            return [SettingsSection(footer: footer, rows)]
        }
    }

    fileprivate func vehiclePage() -> SettingsPageController {
        page(CWL("车辆")) { [unowned self] in
            var sections: [SettingsSection] = []
            if modeControl.selectedSegmentIndex != 2 {
                sections.append(SettingsSection(footer: CWL("车辆名称显示在 iPhone 的 CarPlay 车辆列表中。"), [
                    .field(CWL("车辆名称"), nameField, placeholder: "YadaFlow")
                ]))
            }
            var button: [SettingsRow] = [.control(CWL("显示车辆按钮"), icon: ("car.side.fill", .systemTeal), carButtonSwitch)]
            if let data = customVehicleIcon ?? Self.carButtonIcon, let image = UIImage(data: data) {
                let thumbnail = UIImageView(image: image)
                thumbnail.layer.cornerRadius = 8
                thumbnail.clipsToBounds = true
                thumbnail.widthAnchor.constraint(equalToConstant: 36).isActive = true
                thumbnail.heightAnchor.constraint(equalToConstant: 36).isActive = true
                let preview = UILabel()
                preview.text = customVehicleIcon == nil ? CWL("当前图标 · 默认") : CWL("当前图标 · 自选图片")
                preview.font = .preferredFont(forTextStyle: .body)
                let row = UIStackView(arrangedSubviews: [thumbnail, preview])
                row.spacing = 12; row.alignment = .center
                button.append(.view(row))
            }
            if importingVehicleIcon {
                button.append(.info(CWL("正在读取照片…"), ""))
            } else if !running {
                button.append(.action(CWL("从照片选择图标"), icon: ("photo", .systemBlue)) { [unowned self] in
                    self.pickVehicleIcon()
                })
                if customVehicleIcon != nil {
                    button.append(.action(CWL("恢复默认图标")) { [unowned self] in
                        UserDefaults.standard.removeObject(forKey: Self.customVehicleIconKey)
                        self.reloadVisibleSettings()
                    })
                }
            }
            let footer = running ? CWL("停止 CarPlay 后可更换图标。") : CWL("图片会居中裁成正方形，下次启动 CarPlay 时生效。")
            sections.append(SettingsSection(CWL("CarPlay 车辆按钮"), footer: footer, button))
            return sections
        }
    }

    private func pickVehicleIcon() {
        guard !running, !importingVehicleIcon else { return }
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        (settingsNavigation ?? self).present(picker, animated: true)
    }

    private static func vehicleIconPNG(at url: URL) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 512,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        let size = CGSize(width: 120, height: 120)
        let image = UIImage(cgImage: thumbnail)
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        let width = image.size.width * scale
        let height = image.size.height * scale
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            image.draw(in: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height))
        }
    }

    // MARK: - 首页状态机与重构视图辅助

    private func configureTopNavigationBar() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = RideInk.background
        appearance.shadowColor = .clear
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        let brandIcon = UIImageView(image: UIImage(named: "YadaFlowYIcon"))
        brandIcon.contentMode = .scaleAspectFill
        brandIcon.layer.cornerRadius = 9
        brandIcon.layer.cornerCurve = .continuous
        brandIcon.clipsToBounds = true
        brandIcon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            brandIcon.widthAnchor.constraint(equalToConstant: 32),
            brandIcon.heightAnchor.constraint(equalToConstant: 32)
        ])

        let brandLabel = UILabel()
        brandLabel.text = "YadaFlow"
        brandLabel.font = .systemFont(ofSize: 22, weight: .bold)
        brandLabel.textColor = RideInk.ink

        let brandStack = UIStackView(arrangedSubviews: [brandIcon, brandLabel])
        brandStack.axis = .horizontal
        brandStack.alignment = .center
        brandStack.spacing = 8
        navigationItem.leftBarButtonItem = UIBarButtonItem(customView: brandStack)

        navStatusDot.translatesAutoresizingMaskIntoConstraints = false
        navStatusDot.layer.cornerRadius = 3
        navStatusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        navStatusLabel.translatesAutoresizingMaskIntoConstraints = false

        let pillStack = UIStackView(arrangedSubviews: [navStatusDot, navStatusLabel])
        pillStack.axis = .horizontal
        pillStack.alignment = .center
        pillStack.spacing = 6
        pillStack.translatesAutoresizingMaskIntoConstraints = false

        navStatusPill.layer.cornerRadius = 12
        navStatusPill.layer.cornerCurve = .continuous
        navStatusPill.addSubview(pillStack)
        NSLayoutConstraint.activate([
            navStatusDot.widthAnchor.constraint(equalToConstant: 6),
            navStatusDot.heightAnchor.constraint(equalToConstant: 6),
            pillStack.topAnchor.constraint(equalTo: navStatusPill.topAnchor, constant: 5),
            pillStack.bottomAnchor.constraint(equalTo: navStatusPill.bottomAnchor, constant: -5),
            pillStack.leadingAnchor.constraint(equalTo: navStatusPill.leadingAnchor, constant: 10),
            pillStack.trailingAnchor.constraint(equalTo: navStatusPill.trailingAnchor, constant: -10)
        ])
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: navStatusPill)
    }

    private func makeHomeSectionHeader(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .secondaryLabel
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func configureContextBar() {
        contextBar.translatesAutoresizingMaskIntoConstraints = false
        contextBar.backgroundColor = .secondarySystemGroupedBackground
        contextBar.layer.cornerRadius = 14
        contextBar.layer.cornerCurve = .continuous
        contextBar.addTarget(self, action: #selector(contextBarTapped), for: .touchUpInside)

        contextIcon.contentMode = .scaleAspectFit
        contextIcon.translatesAutoresizingMaskIntoConstraints = false
        contextLabel.font = .systemFont(ofSize: 13.5, weight: .medium)
        contextLabel.numberOfLines = 1
        contextLabel.lineBreakMode = .byTruncatingTail
        contextActionLabel.font = .systemFont(ofSize: 13.5, weight: .semibold)
        contextActionLabel.setContentHuggingPriority(.required, for: .horizontal)
        contextActionLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [contextIcon, contextLabel, contextActionLabel])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        contextBar.addSubview(row)
        NSLayoutConstraint.activate([
            contextBar.heightAnchor.constraint(greaterThanOrEqualToConstant: 46),
            contextIcon.widthAnchor.constraint(equalToConstant: 18),
            contextIcon.heightAnchor.constraint(equalToConstant: 18),
            row.topAnchor.constraint(equalTo: contextBar.topAnchor, constant: 12),
            row.bottomAnchor.constraint(equalTo: contextBar.bottomAnchor, constant: -12),
            row.leadingAnchor.constraint(equalTo: contextBar.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: contextBar.trailingAnchor, constant: -14)
        ])
    }

    @objc private func contextBarTapped() {
        guard !running && !waitingForNetwork && !standaloneDashboardRunning else { return }
        presentWiFiPresetSheet()
    }

    private func currentHomeReadinessState() -> HomeReadinessState {
        if standaloneDashboardRunning { return .running(CWL("表盘投屏中")) }
        if running { return .running(CWL("投屏中")) }
        if waitingForNetwork { return .connecting(CWL("连接中…")) }
        return hasValidWifiPreset ? .ready : .needsWifiPreset
    }

    private func refreshHomeReadinessUI() {
        let readiness = currentHomeReadinessState()
        let locked = running || waitingForNetwork || standaloneDashboardRunning
        homeOutputModeControl.isEnabled = !locked
        contextBar.isEnabled = !locked
        carPlayDashboardHint.isHidden = !supportsCarPlayDashboard || !carButtonSwitch.isOn
        rideDashboardButton.isHidden = !running || standaloneDashboardRunning || !supportsCarPlayDashboard
        refreshRideHome()
        rideDashboardButton.isEnabled = !waitingForNetwork
        rideDashboardButton.configuration?.title = running ? CWL("打开骑行表盘") : CWL("投屏骑行表盘")

        // 1. Top status capsule
        switch readiness {
        case .needsWifiPreset:
            navStatusDot.backgroundColor = .systemOrange
            navStatusLabel.text = CWL("需配置 Wi-Fi")
            navStatusLabel.textColor = .systemOrange
            navStatusPill.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.14)
        case .ready:
            navStatusDot.backgroundColor = RideInk.green
            navStatusLabel.text = CWL("准备就绪")
            navStatusLabel.textColor = RideInk.green
            navStatusPill.backgroundColor = RideInk.greenFill
        case .connecting(let detail):
            navStatusDot.backgroundColor = .systemBlue
            navStatusLabel.text = detail
            navStatusLabel.textColor = .systemBlue
            navStatusPill.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.14)
        case .running(let detail):
            navStatusDot.backgroundColor = .systemGreen
            navStatusLabel.text = detail
            navStatusLabel.textColor = .systemGreen
            navStatusPill.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.16)
        }
        navStatusPill.sizeToFit()

        // 2. Dynamic 1-row context bar
        if hasValidWifiPreset {
            let ssid = (ssidField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            contextBar.backgroundColor = .secondarySystemGroupedBackground
            contextBar.layer.borderWidth = 0
            contextIcon.image = UIImage(systemName: "wifi")
            contextIcon.tintColor = .systemGreen
            contextLabel.text = CWL("Wi-Fi 预设：{1}", [ssid])
            contextLabel.textColor = .label
            contextActionLabel.text = CWL("切换 ›")
            contextActionLabel.textColor = .systemBlue
        } else {
            contextBar.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.12)
            contextBar.layer.borderWidth = 1
            contextBar.layer.borderColor = UIColor.systemOrange.withAlphaComponent(0.35).cgColor
            contextIcon.image = UIImage(systemName: "wifi.exclamationmark") ?? UIImage(systemName: "wifi")
            contextIcon.tintColor = .systemOrange
            contextLabel.text = CWL("未配置 Wi-Fi 预设")
            contextLabel.textColor = .systemOrange
            contextActionLabel.text = CWL("去填写 ›")
            contextActionLabel.textColor = .systemOrange
        }

        browserModeExplanation.text = CWL("同一局域网的浏览器可打开下方地址，本机 CarPlay 需先选用 Wi-Fi 预设。")

        // Keep the CTA and status capsule on the same snapshot. Never mix setTitle with configuration.
        var config = UIButton.Configuration.filled()
        config.cornerStyle = .large
        config.imagePadding = 8
        config.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 20, bottom: 14, trailing: 20)
        switch readiness {
        case .needsWifiPreset:
            config = UIButton.Configuration.tinted()
            config.cornerStyle = .large
            config.imagePadding = 8
            config.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 20, bottom: 14, trailing: 20)
            config.title = CWL("去配置 Wi-Fi 预设")
            config.image = UIImage(systemName: "slider.horizontal.3")
            config.baseBackgroundColor = .systemOrange
            config.baseForegroundColor = .systemOrange
            startButton.isEnabled = true
        case .ready:
            config.title = CWL("开始投屏")
            config.image = UIImage(systemName: "airplayvideo")
            config.baseBackgroundColor = .systemBlue
            config.baseForegroundColor = .white
            if identity != nil {
                config.cornerStyle = .fixed
                config.background.cornerRadius = 15
                config.background.customView = RideBand(marker: false)
                config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { input in
                    var result = input
                    result.font = UIFontMetrics(forTextStyle: .headline).scaledFont(
                        for: .systemFont(ofSize: 17, weight: .semibold), maximumPointSize: 23)
                    return result
                }
            }
            startButton.isEnabled = identity != nil
        case .connecting:
            config.title = CWL("取消连接")
            config.image = UIImage(systemName: "stop.fill")
            config.baseBackgroundColor = .secondarySystemFill
            config.baseForegroundColor = .label
            startButton.isEnabled = true
        case .running:
            if standaloneDashboardRunning {
                config.title = CWL("停止表盘投屏")
            } else {
                switch modeControl.selectedSegmentIndex {
                case 2: config.title = CWL("停止 iPad 连接")
                case 0: config.title = CWL("停止接收")
                default: config.title = CWL("停止投屏")
                }
            }
            config.image = UIImage(systemName: "stop.fill")
            config.baseBackgroundColor = .systemRed
            config.baseForegroundColor = .white
            startButton.isEnabled = true
        }
        startButton.configuration = config
    }

    private func presentWiFiPresetSheet() {
        let controller = wifiForm(adding: WiFiPresetStore.selected() == nil, saveOnLeave: false)
        let navigation = UINavigationController(rootViewController: controller)
        controller.navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: CWL("取消"),
            style: .plain,
            target: nil,
            action: nil
        )
        controller.navigationItem.leftBarButtonItem?.primaryAction = UIAction { [weak self, weak navigation] _ in
            navigation?.dismiss(animated: true) { [weak self] in
                self?.refreshHomeReadinessUI()
            }
        }
        controller.navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: CWL("保存并选用"),
            style: .done,
            target: nil,
            action: nil
        )
        controller.navigationItem.rightBarButtonItem?.primaryAction = UIAction { [weak self, weak navigation] _ in
            guard let self, let controller = navigation?.topViewController as? SettingsPageController else { return }
            controller.view.endEditing(true)
            let hasName = !(self.ssidField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            guard hasName, self.saveCurrentWiFiPreset() else {
                self.passwordStatus.text = self.passwordStatus.text ?? CWL("请填写有效的 Wi-Fi 名称（SSID）。")
                controller.reload()
                return
            }
            self.activeWiFiForm = nil
            self.refreshNetworkSummary()
            navigation?.dismiss(animated: true) { [weak self] in
                self?.refreshHomeReadinessUI()
            }
        }
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(navigation, animated: true)
    }

    // MARK: Wi-Fi

    fileprivate func wifiPage() -> SettingsPageController { wifiForm(adding: false) }

    private func wifiForm(adding: Bool, saveOnLeave: Bool = true) -> SettingsPageController {
        let editable = !running && !waitingForNetwork
        let form = UUID()
        let previous = (ssidField.text, passwordField.text, channelField.text,
                        openNetworkSwitch.isOn, passwordLoadedForSSID, passwordStatus.text)
        let isAdding = adding && editable
        if isAdding {
            ssidField.text = ""; passwordField.text = ""; channelField.text = "36"
            openNetworkSwitch.isOn = false; passwordLoadedForSSID = nil; passwordStatus.text = nil
        }
        activeWiFiForm = form
        let title = isAdding ? CWL("添加 Wi-Fi") : editable ? CWL("编辑 Wi-Fi") : CWL("Wi-Fi 与网络")
        let controller = page(title) { [unowned self] in
            var current: [SettingsRow] = []
            if canDetectWiFiName && editable {
                current.append(.action(CWL("读取当前 Wi-Fi"), icon: ("antenna.radiowaves.left.and.right", .systemBlue)) { [unowned self] in
                    guard !self.running else { return }
                    self.detectNetwork()
                })
            }
            var fields: [SettingsRow] = []
            if modeControl.selectedSegmentIndex == 0 {
                fields.append(.field(CWL("本机 IP 地址"), ipField))
            }
            fields += [
                .field(CWL("Wi-Fi 名称"), ssidField),
                .field(CWL("密码"), passwordField, placeholder: CWL("开放网络留空")),
                .control(CWL("开放网络（无密码）"), openNetworkSwitch),
                .field(CWL("兼容信道"), channelField, placeholder: "36")
            ]
            var sections: [SettingsSection] = []
            if !current.isEmpty { sections.append(SettingsSection(current)) }
            let defaultFooter = canDetectWiFiName
                ? CWL("返回自动保存。同名网络会更新原预设，兼容信道通常保持 36。")
                : CWL("由于 iOS 自签权限限制，App 无法自动读取当前 Wi-Fi 名称。请手动填写手机当前所连 Wi-Fi 的名称与密码，保存后下次可直接选用。")
            sections.append(SettingsSection(footer: editingLockedFooter ?? defaultFooter, fields))
            if editable, passwordStatus.text?.isEmpty == false { sections.append(SettingsSection([.note(passwordStatus)])) }
            return sections
        }
        controller.onLeave = { [weak self] in
            guard let self, self.activeWiFiForm == form else { return }
            self.activeWiFiForm = nil
            self.awaitingNetworkPermission = false
            guard editable, !self.running, !self.waitingForNetwork else { return }
            let hasName = !(self.ssidField.text ?? "").isEmpty
            if saveOnLeave, hasName, self.saveCurrentWiFiPreset() {
                self.refreshNetworkSummary()
                if WiFiCredentials.isTemporary(for: self.ssidField.text ?? "") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                        self?.alert(CWL("Wi-Fi 密码仅本次使用"), WiFiCredentials.temporaryNotice)
                    }
                }
                return
            }
            let reason = saveOnLeave && hasName ? self.passwordStatus.text : nil
            (self.ssidField.text, self.passwordField.text, self.channelField.text,
             self.openNetworkSwitch.isOn, self.passwordLoadedForSSID, self.passwordStatus.text) = previous
            self.refreshNetworkSummary()
            if let reason {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                    self?.alert(CWL("Wi-Fi 未保存"), reason)
                }
            }
        }
        return controller
    }

    /// Select, edit or remove a saved Wi-Fi preset.
    fileprivate func presetsPage() -> SettingsPageController {
        page(CWL("Wi-Fi 预设")) { [unowned self] in
            let presets = WiFiPresetStore.presets()
            let editable = !running && !waitingForNetwork
            guard !presets.isEmpty else {
                return [SettingsSection(footer: editable ? CWL("添加预设后，切换网络时可直接选用。") : editingLockedFooter, editable ? [
                    .page(CWL("添加 Wi-Fi"), icon: ("plus", .systemBlue)) { [unowned self] in self.wifiForm(adding: true) }
                ] : [])]
            }
            let rows = presets.map { preset in
                var row = SettingsRow.action(preset.ssid) { [unowned self] in if editable { self.applyWiFiPreset(preset) } }
                if preset.isOpen { row.subtitle = { CWL("开放网络") } }
                row.checked = { WiFiPresetStore.selected()?.ssid == preset.ssid }
                row.onDelete = { [unowned self] in
                    guard !self.running else { return }
                    do { try WiFiCredentials.forget(preset.ssid) }
                    catch { self.alert(CWL("删除失败"), CWL("无法删除保存的密码，请重试。")); return }
                    WiFiPresetStore.remove(preset.ssid)
                    if self.ssidField.text == preset.ssid {
                        if let next = WiFiPresetStore.selected() { self.applyWiFiPreset(next) }
                        else {
                            self.ssidField.text = ""; self.passwordField.text = ""
                            self.passwordLoadedForSSID = nil; self.openNetworkSwitch.isOn = false
                            self.refreshNetworkSummary()
                        }
                    }
                }
                if !editable { row.onDelete = nil }
                return row
            }
            var sections = [SettingsSection(footer: editable ? CWL("轻点选用，左滑后确认删除。") : editingLockedFooter, rows)]
            if editable {
                sections.append(SettingsSection([.page(CWL("编辑当前预设"), icon: ("pencil", .systemBlue)) { [unowned self] in self.wifiPage() }]))
            }
            return sections
        }
    }

    // MARK: 输出方式

    fileprivate func headUnitPage() -> SettingsPageController {
        log("准备打开输出设置 · \(currentOutputTitle)")
        let controller = page(CWL("输出设置")) { [unowned self] in
            if let preset = importedVehicle {
                return [SettingsSection(preset.displayName, [
                    .info(CWL("仪表 IP 地址"), preset.address),
                    .note(declaredOutputStatus)
                ])]
            }
            switch outputMode {
            case .browser: return browserOutputSections()
            case .carLife: return carLifeOutputSections()
            case .airPlay: return []
            case .declaredProtocol: return []
            case .tailing: return tailingOutputSections()
            case .zeeho, .zeehoSEPlus, .zeehoAE2:
                let name = outputMode == .zeehoAE2 ? "极核 AE2 Pro 5 寸" : outputMode == .zeehoSEPlus ? "极核 AE4 SE+ 升级版 5/5.5 寸" : CWL("极核 AE4 MAX2+ 6.2 寸")
                var rows: [SettingsRow] = []
                rows.append(.control("自动查找仪表 IP", icon: ("network", .systemBlue), outputMode == .zeehoSEPlus ? zeehoSEPlusAutomaticSwitch : zeeho62AutomaticSwitch))
                if outputMode == .zeehoSEPlus {
                    rows.append(.control("仪表目标帧率", icon: ("gauge.with.dots.needle.67percent", .systemGreen), zeehoSEPlusFrameRateControl))
                    rows.append(.control("CarPlay 画面", icon: ("aspectratio", .systemGreen), zeehoSEPlusCanvasControl))
                    rows.append(.control("视频发送方式", icon: ("film", .systemIndigo), zeehoSEPlusVideoModeControl))
                    rows.append(.info("当前发送方式", selectedZeehoVideoMode.title))
                    rows.append(.info(CWL("使用说明"), "全宽适合本机 1600×770 仪表。直传兼容性待实测，黑屏时改回兼容转码。25 FPS 自动使用转码。锁屏时暂停手机预览，后台保持需开启。"))
                }
                if usesAutomaticZeehoAddress {
                    rows.append(.info("仪表 IP", "连接时自动匹配，结果见日志"))
                } else {
                    rows.append(.field(CWL("仪表 IP 地址"), activeZeehoAddressField, placeholder: "192.168.0.1"))
                }
                rows.append(.note(zeehoStatus))
                return [SettingsSection(name, footer: CWL("让 iPhone 加入仪表 Wi-Fi，选择同名预设。结束其他投屏，打开仪表投屏后启动 CarPlay。声音由 iPhone 或蓝牙输出。"), rows)]
            case .cfmoto5, .cfmoto62:
                return [SettingsSection(outputMode.title, footer: "iPhone 加入春风仪表 Wi-Fi 并开启仪表投屏，TCP 10920/10921/10922，探测 10930。留空 IP 时尝试同网段 .1，失败请填写实际仪表 IP。", [
                    .field(CWL("仪表 IP 地址"), cfmotoAddressField, placeholder: "留空尝试 .1"),
                    .note(cfmotoStatus)
                ])]
            case .yadea:
                var statusRows: [SettingsRow] = [
                    yadeaAddressRow,
                    .note(yadeaSizeStatus),
                    .control("动态校准测试图", icon: ("scope", .systemBlue), yadeaCalibrationSwitch),
                ]
                if !running || yadeaCalibrationSwitch.isOn {
                    statusRows.insert(.page("显示区域裁剪", icon: ("crop", .systemBlue)) { [unowned self] in
                        self.yadeaDisplayAreaPage()
                    }, at: 3)
                }
                statusRows.append(.guide(CWL("自动连接怎么用"), icon: ("arrow.triangle.2.circlepath", .systemBlue),
                    CWL("开启后，打开 App 就会按上次的输出方式自动启动。仪表断电或切换 Wi-Fi 后，App 会尝试回连。要在连上仪表热点后自动打开 YadaFlow，请在「快捷指令 → 自动化 → Wi-Fi」选择仪表热点，添加「URL」，填入 yadaflow://start，再添加「打开 URL」。")))
                var sizeRows: [SettingsRow] = [.view(yadeaSizeControl)]
                if selectedYadeaProfile == .fiveInch {
                    sizeRows.append(.control(CWL("CarPlay 全屏 800×480"), icon: ("rectangle.expand.vertical", .systemBlue), yadeaFiveInch480Switch))
                }
                let sizeHint = selectedYadeaProfile == .fiveInch
                    ? CWL("默认 800×384。若仪表协商为 800×480，停止投屏后开启全屏，缩放设为 100%。")
                    : CWL("4.3 寸 480×272 · 6 寸 960×384 · 7 寸星舰 1024×448。以上为测试档，连接后优先使用仪表回报尺寸。")
                return [
                    SettingsSection("仪表型号与尺寸", footer: sizeHint, sizeRows),
                    SettingsSection(CWL("雅迪仪表"), footer: CWL("让 iPhone 加入仪表 Wi-Fi，在仪表上打开投屏后启动 CarPlay。留空 IP 时自动取同网段网关 .1；仪表只认自己的地址时请手动填写。"), statusRows),
                    SettingsSection(CWL("铺满全屏"), footer: CWL("上下有留白或裁切时，可拖动「上下位置」移动画面。画面高度刚好填满时无法上下移动。"), yadeaFramingRows),
                ]
            case .ninebot, .ninebotSeven, .ninebot43:
                let fiveInch = outputMode == .ninebot
                let startup = fiveInch
                    ? CWL("iPhone 连上仪表 Wi-Fi，选择对应预设，在 YadaFlow 启动 CarPlay。")
                    : Self.ninebotOfficialInstructions
                let keepOfficialApp = fiveInch
                    ? CWL("没有画面时，保持 YadaFlow 运行，再到九号出行开启投屏导航。仪表出画后，可尝试从多任务界面划掉九号出行；若仪表随之退出投屏，则该型号需要保留官方会话。")
                    : CWL("九号出行必须保留在后台，不能从多任务界面划掉。切换 App 前请打开「锁屏与后台继续运行」。")
                var instructions: [SettingsRow] = [
                    .guide(CWL("启动顺序"), icon: ("play.circle", .systemBlue), startup),
                    .guide(fiveInch ? CWL("没有画面时") : CWL("九号出行需保留后台"),
                           icon: ("info.circle", .systemBlue), keepOfficialApp)
                ]
                if fiveInch {
                    instructions.append(.guide(CWL("端口被占用"), icon: ("exclamationmark.triangle", .systemOrange),
                        CWL("若提示 UDP 5012 被占用，先停止 YadaFlow，退出九号出行投屏导航及其他投屏 App，再按上面的顺序重试。")))
                }
                return [
                    SettingsSection(outputMode.title, [
                        .field(CWL("仪表 IP 地址"), activeNinebotAddressField, placeholder: outputMode == .ninebot43 ? "192.168.169.1" : "192.168.1.1"),
                        .note(ninebotStatus)
                    ]),
                    SettingsSection(CWL("使用说明"), instructions)
                ]
            }
        }
        controller.onAppear = { [weak self] in self?.log("输出设置已请求显示") }
        controller.onDisplayed = { [weak self] in self?.log("输出设置已显示") }
        controller.onLeave = { [weak self] in self?.log("离开输出设置") }
        if outputMode == .yadea { yadeaOutputSettingsPage = controller }
        return controller
    }

    private func prepareExternalOutput(configuration: ReceiverConfiguration) {
        if configuration.zeehoAddress != nil { updateZeehoStatus(CWL("正在连接极核仪表…")) }
        if configuration.cfmotoProfile != nil { updateCfmotoStatus("正在推流到春风仪表…") }
        if configuration.yadeaAddress != nil { updateYadeaStatus(CWL("正在连接雅迪仪表…")) }
        if configuration.ninebotAddress != nil { updateNinebotStatus(CWL("正在连接九号仪表…")) }
        if configuration.declaredProtocolOutput != nil { declaredOutputStatus.text = CWL("正在连接仪表…") }
        if configuration.tailingAddress != nil { updateTailingStatus(CWL("正在连接台铃仪表…")) }
        if configuration.carLifeEnabled {
            updateCarLifeStatus(CWL("正在等待车机连接…"))
        }
        guard let id = configuration.airPlayStreamID, let port = configuration.videoOutputPort else { return }
        airPlayStreamID = id
        airPlayStreamURL = URL(string: "http://\(configuration.address):\(port)/airplay/\(id.uuidString)/master.m3u8")
        updateAirPlayStatus(CWL("正在准备直播画面…"))
    }

    private var airPlaySourceIsStale: Bool {
        guard let last = airPlayLastVideoAt else { return false }
        return ProcessInfo.processInfo.systemUptime - last >= 10
    }

    private func retryAirPlayTransport() {
        guard running, outputMode == .airPlay else { return }
        if airPlaySourceIsStale {
            // Reloading old HLS segments cannot restore the CarPlay producer.
            restartCarPlay(reason: CWL("AirPlay 长时间未收到新画面，重新建立 CarPlay 会话"))
        } else {
            startAirPlayTransport()
        }
    }

    private func startAirPlayTransport() {
        guard airPlayReady, let url = airPlayStreamURL else { return }
        let player: AVPlayer
        if let existing = airPlayPlayer {
            player = existing
        } else {
            // Local video stays on the CarPlay surface. Each session owns its player.
            player = AVPlayer()
            player.allowsExternalPlayback = true
            player.usesExternalPlaybackWhileExternalScreenIsActive = true
            airPlayRouteObservation = player.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { [weak self] in self?.refreshAirPlayPlaybackStatus() }
            }
            airPlayPlayer = player
        }
        // Replacing an item must also discard observations of that item's wait state.
        airPlayItemObservation = nil
        airPlayTimeObservation = nil
        airPlayWaitingSince = nil
        let item = AVPlayerItem(url: url)
        if airPlayHealthTimer == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refreshAirPlayPlaybackStatus() }
            RunLoop.main.add(timer, forMode: .common)
            airPlayHealthTimer = timer
        }
        #if DEBUG
        airPlayDiagnostic = ""
        log(CWL("AirPlay HLS 已就绪：{1}", [String(describing: url.absoluteString)]))
        #endif
        airPlayTimeObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in self?.refreshAirPlayPlaybackStatus() }
        }
        airPlayItemObservation = item.observe(\.status, options: [.new]) { [weak self, weak item] _, _ in
            DispatchQueue.main.async { [weak self, weak item] in
                guard let self, let item, self.airPlayPlayer?.currentItem === item else { return }
                self.refreshAirPlayPlaybackStatus()
            }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        refreshAirPlayPlaybackStatus()
    }

    @objc private func airPlayAudioRouteChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshAirPlayPlaybackStatus()
            self.log("当前声音路由：\(self.audioRouteDescription)")
            self.reloadVisibleSettings()
        }
    }

    private func refreshAirPlayPlaybackStatus() {
        guard running, outputMode == .airPlay, airPlayReady, let player = airPlayPlayer,
              let item = player.currentItem else { return }
        #if DEBUG
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs.map { "\($0.portType.rawValue)/\($0.portName)" }.joined(separator: ", ")
        let error = item.error as NSError?
        let errorDetail = error.map { "\($0.domain)(\($0.code)) \($0.localizedDescription)" } ?? "–"
        let diagnostic = CWL("AirPlay 播放器：item={1} time={2} 外部视频={3} 路由={4} 等待={5} 错误={6}", [String(describing: item.status.rawValue), String(describing: player.timeControlStatus.rawValue), String(describing: player.isExternalPlaybackActive), String(describing: outputs), String(describing: player.reasonForWaitingToPlay?.rawValue ?? "–"), String(describing: errorDetail)])
        if diagnostic != airPlayDiagnostic { airPlayDiagnostic = diagnostic; log(diagnostic) }
        #endif
        let now = ProcessInfo.processInfo.systemUptime
        if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
            if airPlayWaitingSince == nil { airPlayWaitingSince = now }
        } else { airPlayWaitingSince = nil }
        let prolongedWait = airPlayWaitingSince.map { now - $0 >= 10 } ?? false
        let sourceStale = airPlaySourceIsStale
        if sourceStale != airPlaySourceWasStale {
            airPlaySourceWasStale = sourceStale
            log(sourceStale ? CWL("已超过 10 秒未收到新画面，可重试连接 CarPlay。") : CWL("AirPlay 已恢复接收新画面。"))
        }
        let paused = item.status == .readyToPlay && player.timeControlStatus == .paused
        airPlayRetryButton.isHidden = item.status != .failed && !sourceStale && !prolongedWait && !paused
        if sourceStale {
            updateAirPlayStatus(CWL("已超过 10 秒未收到新画面，可重试连接 CarPlay。"))
            return
        }
        if item.status == .failed {
            updateAirPlayStatus(CWL("AirPlay 画面加载失败，可以重试。"))
            return
        }
        if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
            updateAirPlayStatus(prolongedWait ? CWL("AirPlay 缓冲时间较长，可以重试。") : CWL("AirPlay 正在缓冲画面…"))
            return
        }
        if paused {
            updateAirPlayStatus(CWL("AirPlay 已暂停，可以重试。"))
            return
        }
        let defaults = UserDefaults.standard
        if player.isExternalPlaybackActive {
            let route = AVAudioSession.sharedInstance().currentRoute.outputs.first { $0.portType == .airPlay }
            if let name = route?.portName, !name.isEmpty {
                defaults.set(name, forKey: Self.lastAirPlayDeviceKey)
                updateAirPlayStatus(CWL("正在投放到 {1}", [String(describing: name)]))
            } else {
                updateAirPlayStatus(CWL("正在通过 AirPlay 投放"))
            }
        } else if let previous = defaults.string(forKey: Self.lastAirPlayDeviceKey) {
            updateAirPlayStatus(CWL("上次设备：{1}", [String(describing: previous)]))
        } else {
            updateAirPlayStatus(CWL("画面已就绪，可选择设备。"))
        }
    }

    private func tailingOutputSections() -> [SettingsSection] {
        [
            SettingsSection(CWL("台铃 4.3 寸"), footer: CWL("适用于 TL-DASH-V2 仪表。iPhone 加入仪表 Wi-Fi，在「设置 › 我的车辆」填写该网络信息；开启仪表投屏后启动 CarPlay。请先退出其他投屏 App。"), [
                .field(CWL("仪表 IP 地址"), tailingAddressField, placeholder: "192.168.1.1")
            ]),
            SettingsSection(footer: CWL("仪表输出固定为 480×272、JPEG，最高 20 FPS。本机 CarPlay 使用 H.264、960×544、30 FPS。声音由 iPhone／蓝牙输出；仪表不回传触控。"), [.note(tailingStatus)])
        ]
    }

    private func carLifeOutputSections() -> [SettingsSection] {
        [
            SettingsSection("CarLife", footer: CWL("车机与 iPhone 连同一个 Wi-Fi，打开车机上的 CarLife 后启动 CarPlay。使用 H.264，最高 1080p、30 FPS。"), [
                .field(CWL("车机 IP 地址"), carLifeAddressField, placeholder: CWL("留空自动发现"))
            ]),
            SettingsSection(CWL("连接状态"), footer: CWL("CarLife 传输画面和触控，声音走 iPhone 与车机的蓝牙。"), [.note(carLifeStatus)])
        ]
    }

    private func browserOutputSections() -> [SettingsSection] {
        let browser = SettingsSection(footer: videoOutputSwitch.isOn ? nil : CWL("开启后，同一局域网的浏览器可以查看并触控 CarPlay。"), [
            .control(CWL("局域网接收页"), icon: ("globe", .systemTeal), videoOutputSwitch)
        ])
        guard videoOutputSwitch.isOn else { return [browser] }
        return [
            browser,
            SettingsSection(CWL("HTTP · 兼容模式"), footer: CWL("接收网页右上角的「显示尺寸」可选择预设或自定义宽高。"), [
                .field(CWL("HTTP 端口"), videoOutputPortField),
                browserAddressRow(secure: false),
                .action(CWL("在本机浏览器打开")) { [unowned self] in
                    guard self.running, let url = self.localBrowserURL else {
                        self.alert(CWL("请先启动 CarPlay"), CWL("启动后就可以在本机浏览器查看画面。"))
                        return
                    }
                    UIApplication.shared.open(url)
                }
            ]),
            SettingsSection(CWL("高级"), footer: CWL("浏览器性能默认自动。低延迟频繁跳帧时会回到兼容模式。"), [
                .control(CWL("浏览器性能"), icon: ("speedometer", .systemBlue), performanceControl),
                .control(CWL("显示触摸点"), icon: ("hand.tap.fill", .systemOrange), showTouchesSwitch)
            ])
        ]
    }

    @objc private func httpsModeChanged() {
        guard !running else { httpsMode.selectedSegmentIndex = HTTPSConfiguration.mode.rawValue; return }
        HTTPSConfiguration.mode = HTTPSConfiguration.Mode(rawValue: httpsMode.selectedSegmentIndex) ?? .local
        refreshVideoOutputSummary(); reloadVisibleSettings()
    }

    @objc private func saveHTTPSFields() {
        guard !running else { return }
        let input = httpsDomainField.text ?? ""
        if let domain = HTTPSConfiguration.normalizedDomain(input) {
            HTTPSConfiguration.domain = domain
        } else if input.isEmpty { HTTPSConfiguration.domain = "" }
        else { httpsStatus.text = CWL("域名格式应为 name.duckdns.org，不包含协议或端口。"); return }
        do {
            try HTTPSConfiguration.saveSecret(Data((httpsTokenField.text ?? "").utf8), name: "duckToken")
            httpsStatus.text = CWL("配置已保存，停止并重新启动 CarPlay 后使用新证书或地址。")
        } catch { httpsStatus.text = CWL("无法安全保存 Token，请重试。") }
        refreshVideoOutputSummary()
    }

    fileprivate func httpsSettingsPage() -> SettingsPageController {
        let controller = page(CWL("HTTPS 设置")) { [unowned self] in
            self.httpsMode.isEnabled = !self.running
            self.httpsDomainField.isEnabled = !self.running
            self.httpsTokenField.isEnabled = !self.running
            var sections = [SettingsSection(CWL("地址与证书"), footer: self.editingLockedFooter ?? CWL("本地 IP 和 sslip.io 使用这台设备的本地根证书。DuckDNS 可使用自行申请的公开 CA 证书。"), [
                .control(CWL("地址方案"), icon: ("globe", .systemTeal), self.httpsMode),
                .field(CWL("HTTPS 端口"), self.secureVideoOutputPortField), self.browserAddressRow(secure: true)
            ])]
            switch HTTPSConfiguration.mode {
            case .local:
                sections.append(SettingsSection(footer: CWL("在接收设备的 HTTP 页面点「配置 HTTPS」，安装并信任本机根证书。"), [
                    .page(CWL("证书安装说明"), icon: ("doc.text", .systemBlue)) { [unowned self] in self.httpsHelpPage() }
                ]))
            case .sslip:
                sections.append(SettingsSection(footer: CWL("地址根据手机当前 IP 自动生成，无需账号；DNS 解析需要网络。仍需在接收设备信任本机根证书。只改变域名，不保证绕过特斯拉的私网限制。"), [
                    .page(CWL("证书安装说明"), icon: ("doc.text", .systemBlue)) { [unowned self] in self.httpsHelpPage() }
                ]))
            case .duckDNS:
                sections.append(SettingsSection("DuckDNS", footer: CWL("先在 duckdns.org 注册自己的域名。Token 可修改账号中的域名，请像密码一样保管；仅保存在本机 Keychain。此处将域名指向当前局域网地址，不开放公网端口。"), [
                    .externalLink(CWL("注册或管理域名"), icon: ("link", .systemBlue)) { UIApplication.shared.open(URL(string: "https://www.duckdns.org")!) },
                    .field(CWL("域名"), self.httpsDomainField, placeholder: "name.duckdns.org"),
                    .field("Token", self.httpsTokenField),
                    .action(CWL("更新到当前 IP")) { [unowned self] in self.updateDuckDNS() }
                ]))
                sections.append(SettingsSection(CWL("受信任证书"), footer: CWL("使用 ACME DNS-01 等方式在外部申请该域名的公开证书，导出包含私钥与完整证书链的 P12 后导入。当前不自动签发或续期；到期后需重新导入。仅在本机受信任不能保证车机信任；域名和证书也不能保证绕过车机的私网限制。"), [
                    .action(CWL("导入 P12 证书")) { [unowned self] in self.chooseHTTPSCertificate() },
                    .info(CWL("证书文件"), (try? HTTPSConfiguration.secret("certificate")) == nil ? CWL("尚未导入") : CWL("已保存，启动时校验"))
                ]))
            }
            sections.append(SettingsSection([.note(self.httpsStatus), .note(self.portStatus)]))
            return sections
        }
        controller.onLeave = { [weak self] in self?.saveHTTPSFields() }
        return controller
    }

    private func updateDuckDNS() {
        guard !running, let address = browserAddress else { httpsStatus.text = CWL("请先停止 CarPlay，并连接 Wi-Fi。"); return }
        saveHTTPSFields()
        guard HTTPSConfiguration.normalizedDomain(httpsDomainField.text ?? "") != nil else { return }
        httpsStatus.text = CWL("正在更新解析…")
        Task { [weak self] in
            do { try await HTTPSConfiguration.updateDNS(address: address); self?.httpsStatus.text = CWL("解析已更新到 {1}，DNS 缓存生效可能需要稍等。", [String(describing: address)]) }
            catch { self?.httpsStatus.text = error.localizedDescription }
        }
    }

    private func chooseHTTPSCertificate() {
        guard !running else { return }
        saveHTTPSFields()
        guard HTTPSConfiguration.normalizedDomain(httpsDomainField.text ?? "") != nil else { httpsStatus.text = CWL("请先填写有效域名。"); return }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType(filenameExtension: "p12") ?? .data, UTType(filenameExtension: "pfx") ?? .data], asCopy: true)
        picker.delegate = self
        (settingsNavigation ?? self).present(picker, animated: true)
    }

    private func browserAddressRow(secure: Bool) -> SettingsRow {
        let address = { [unowned self] in secure ? self.secureBrowserURL : self.browserURL }
        var row = SettingsRow.action(secure ? CWL("复制 HTTPS 地址") : CWL("复制 HTTP 地址")) { [unowned self] in
            self.copySettingsAddress(address())
        }
        row.subtitle = { address() ?? CWL("地址暂不可用") }
        return row
    }

    private func copySettingsAddress(_ url: String?) {
        guard let url else {
            alert(CWL("无法复制地址"), browserPortError ?? CWL("请先连接 Wi-Fi。"))
            return
        }
        UIPasteboard.general.string = url
        alert(CWL("已复制"), url)
    }

    // MARK: 日志 / 诊断 / 关于

    private func sessionLogsPage() -> SettingsPageController {
        page("会话记录") { [unowned self] in
            let files = (try? FileManager.default.contentsOfDirectory(
                at: sessionLogDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            let records = files.filter { ["log", "running", "diagnostic"].contains($0.pathExtension) }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
            let rows: [SettingsRow] = records.map { url in
                let title = String(url.deletingPathExtension().lastPathComponent.dropLast(9))
                let state: String
                switch url.pathExtension {
                case "diagnostic": state = "App 诊断"
                case "log": state = "已结束"
                default: state = url == sessionLog?.url ? "进行中" : "意外中断"
                }
                return .page("\(title) · \(state)", icon: ("doc.text", .systemBlue)) { [unowned self] in
                    self.sessionLogDetail(url, title: title)
                }
            }
            if rows.isEmpty {
                return [SettingsSection(footer: "App 诊断和 CarPlay 会话日志将出现在这里。", [])]
            }
            let stamp = self.sessionLogTimestamp.string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let exportRow = SettingsRow.action("打包导出全部日志 (.zip)", icon: ("square.and.arrow.up", .systemGreen)) { [unowned self] in
                self.exportLogsAsZip(urls: records, archiveName: "YadeaLogs-\(stamp)")
            }
            let exportByDateRow = SettingsRow.page("按日期选取导出 (.zip)", icon: ("calendar", .systemOrange)) { [unowned self] in
                self.sessionLogsByDatePage(records: records)
            }
            return [
                SettingsSection([exportRow, exportByDateRow]),
                SettingsSection(footer: "点击单条记录可查看或单独导出压缩包。", rows)
            ]
        }
    }

    private func datePickerRow(_ title: String, picker: UIDatePicker) -> SettingsRow {
        let badge = UIView()
        badge.backgroundColor = .systemOrange
        badge.layer.cornerRadius = 7
        badge.layer.cornerCurve = .continuous
        badge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: 29),
            badge.heightAnchor.constraint(equalToConstant: 29)
        ])
        let icon = UIImageView(image: UIImage(systemName: "calendar", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)))
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(icon)
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: badge.centerYAnchor)
        ])

        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 1
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        picker.setContentHuggingPriority(.required, for: .horizontal)
        picker.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [badge, label, spacer, picker])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        row.layoutMargins = UIEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        row.isLayoutMarginsRelativeArrangement = true
        return .view(row)
    }

    private func rideTrackSettingsPage() -> SettingsPageController {
        page("F1 设置") {
            let saved = TrackV4Config.saved
            let modes = TrackBootMode.allCases
            let boot = ChoiceMenu(items: modes.map(\.shortTitle))
            boot.selectedSegmentIndex = modes.firstIndex(of: saved.bootMode) ?? 0
            boot.addAction(UIAction { [weak boot] _ in
                guard let index = boot?.selectedSegmentIndex, modes.indices.contains(index) else { return }
                var next = TrackV4Config.saved
                next.bootMode = modes[index]
                next.save()
            }, for: .valueChanged)

            let effects = UISwitch()
            effects.isOn = saved.performanceMode
            effects.addAction(UIAction { [weak effects] _ in
                guard let effects else { return }
                var next = TrackV4Config.saved
                next.performanceMode = effects.isOn
                next.save()
            }, for: .valueChanged)

            return [SettingsSection("F1 竞速仪表", footer: "自动保存，下次打开 F1 时生效。", [
                .control("开机动画", boot),
                .control("流光与动效", effects)
            ])]
        }
    }

    // MARK: - Phone-only street-map settings

    private var phoneStreetAvailable: Bool { !running && !waitingForNetwork && !standaloneDashboardRunning }

    private func phoneStreetSection() -> SettingsSection {
        let state = AmapRideKey.configurationState
        let status: String
        switch state {
        case .empty: status = "未设置"
        case .saved: status = "•••• · 已保存 · 未验证"
        case .unavailable: status = "钥匙串暂不可用"
        }
        var rows: [SettingsRow] = [
            .info("本机状态", status),
            .page("申请教程", icon: ("list.bullet.rectangle", .systemBlue)) { [unowned self] in
                self.phoneStreetKeyGuidePage()
            }
        ]
        if phoneStreetAvailable {
            if state != .unavailable {
                rows.append(.action(state == .saved ? "替换 Key" : "添加 Key", icon: ("key.fill", .systemBlue)) { [weak self] in
                    self?.editPhoneStreetKey(clear: false)
                })
                if state == .saved {
                    rows.append(.action("清除本机 Key", destructive: true) { [weak self] in
                        self?.editPhoneStreetKey(clear: true)
                    })
                }
            }
            rows.append(.page("手机预览 · 离线示意", icon: ("map.fill", .systemTeal)) { [unowned self] in
                self.phoneStreetPreviewPage()
            })
        }
        let note = phoneStreetAvailable
            ? "和原有高德路线设置共用本机钥匙串。保存时不联网验证。要使用，请在骑行导航中选择「切换到高德」；搜索或算路时会发送当前位置和目的地。离线示意不需要 Key，不用于投屏。"
            : "请先停止投屏或连接，再在手机上管理 Key 和查看离线示意。"
        return SettingsSection("高德 Web 服务 Key", footer: phoneStreetFeedback ?? note, rows)
    }

    private func phoneStreetKeyGuidePage() -> SettingsPageController {
        page("高德 Key 申请教程") {
            [
                SettingsSection("5 步申请", [
                    .guide("1. 登录开放平台", icon: ("person.crop.circle", .systemBlue),
                           "打开高德开放平台，登录后按页面提示完成个人开发者认证。"),
                    .guide("2. 打开「我的应用」", icon: ("square.grid.2x2", .systemBlue),
                           "在控制台进入「应用管理 › 我的应用」。"),
                    .guide("3. 创建新应用", icon: ("plus.square", .systemBlue),
                           "选择「创建新应用」，例如命名为 YadaFlow。"),
                    .guide("4. 平台选「Web 服务」", icon: ("key.fill", .systemOrange),
                           "在应用里点「添加 Key」，选择「Web 服务」。不要选 iOS、Android 或 Web 端（JS API）。"),
                    .guide("5. 复制 Key 并保存", icon: ("doc.on.doc", .systemBlue),
                           "从 Key 一栏复制 32 位字符串，回到「高德 Web 服务 Key」，点「添加 Key」并保存。不要填安全密钥。")
                ]),
                SettingsSection([
                    .externalLink("打开高德开放平台申请指南", icon: ("safari", .systemTeal)) {
                        guard let url = URL(string: "https://lbs.amap.com/api/webservice/gettingstarted") else { return }
                        UIApplication.shared.open(url)
                    },
                    .guide("保存不等于已验证", icon: ("info.circle", .systemIndigo),
                           "本页只保存 Key，不联网验证。主动选择高德搜索或算路时才调用已有服务；本版本不使用高德街道底图投屏。")
                ])
            ]
        }
    }

    private func editPhoneStreetKey(clear: Bool) {
        guard phoneStreetAvailable, let top = settingsNavigation?.topViewController,
              top.presentedViewController == nil else { return }
        let prompt = UIAlertController(title: clear ? "清除本机 Key？" : "高德 Web 服务 Key",
            message: clear ? "清除骑行导航和本页共用的本机 Key。之后仍可使用 Apple 地图。"
                           : "只填写 32 位 Web 服务 Key，不要粘贴网址或安全密钥。保存只存本机，不发出请求。",
            preferredStyle: .alert)
        prompt.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak prompt] _ in
            prompt?.textFields?.first?.text = nil
        })
        let commit = UIAlertAction(title: clear ? "清除" : "保存", style: clear ? .destructive : .default) {
            [weak self, weak prompt] _ in
            let field = prompt?.textFields?.first
            let value = field?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            field?.text = nil
            guard let self, self.phoneStreetAvailable else { return }
            let ok: Bool
            do {
                if clear {
                    try AmapRideKey.clear()
                } else if AmapRideKey.acceptableConfiguration(value) {
                    try AmapRideKey.save(value)
                } else {
                    throw AmapRideError.storage
                }
                ok = true
            } catch {
                ok = false
            }
            if ok { UserDefaults.standard.set(false, forKey: "navigationUseAmap") }
            self.phoneStreetFeedback = ok ? nil : "操作未完成，请解锁手机并检查本机钥匙串后重试。"
            self.reloadVisibleSettings()
        }
        if !clear {
            commit.isEnabled = false
            prompt.addTextField { field in
                field.placeholder = "Web 服务 Key"
                field.isSecureTextEntry = true
                field.autocorrectionType = .no
                field.spellCheckingType = .no
                field.autocapitalizationType = .none
                field.smartDashesType = .no
                field.smartQuotesType = .no
                field.keyboardType = .asciiCapable
                field.addAction(UIAction { [weak field, weak commit] _ in
                    let value = field?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    commit?.isEnabled = AmapRideKey.acceptableConfiguration(value)
                }, for: .editingChanged)
            }
        }
        prompt.addAction(commit)
        top.present(prompt, animated: true)
    }

    @MainActor
    private final class PhoneStreetFixture: NavStreetMapSource {
        func frame(center: AmapRideCoordinate) async -> UIImage? {
            // No real map data. The intersection aligns with the fixture turn 64 m north.
            guard center.longitude == 0, center.latitude == 0 else { return nil }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            return UIGraphicsImageRenderer(size: CGSize(width: 400, height: 256), format: format).image { context in
                let g = context.cgContext
                g.setFillColor(UIColor(red: 0.09, green: 0.14, blue: 0.20, alpha: 1).cgColor)
                g.fill(CGRect(x: 0, y: 0, width: 400, height: 256))
                let junction = 128 - CGFloat(64 / NavStaticMapPolicy.metersPerPixel(latitude: 0))
                g.setFillColor(UIColor(red: 0.12, green: 0.29, blue: 0.28, alpha: 1).cgColor)
                g.fill(CGRect(x: 77, y: junction + 13, width: 110, height: 58))
                g.setStrokeColor(UIColor(white: 0.85, alpha: 0.24).cgColor)
                for x: CGFloat in [64, 200, 309, 376] {
                    g.setLineWidth(x == 200 ? 17 : 8)
                    g.move(to: CGPoint(x: x, y: 0))
                    g.addLine(to: CGPoint(x: x, y: 220))
                    g.strokePath()
                }
                for y: CGFloat in [junction, 158, 210] {
                    g.setLineWidth(y == junction ? 17 : 8)
                    g.move(to: CGPoint(x: 0, y: y))
                    g.addLine(to: CGPoint(x: 400, y: y))
                    g.strokePath()
                }
                ("YadaFlow   /   虚构街区 · 非真实地图" as NSString).draw(at: CGPoint(x: 12, y: 226),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: UIColor.white])
            }
        }
    }

    private func phoneStreetPreviewPage() -> SettingsPageController {
        let picture = UIImageView()
        picture.contentMode = .scaleAspectFit
        picture.clipsToBounds = true
        picture.backgroundColor = .black
        picture.layer.cornerRadius = 8
        picture.heightAnchor.constraint(equalTo: picture.widthAnchor, multiplier: 384.0 / 800).isActive = true
        picture.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        picture.accessibilityLabel = "五寸领航演示，虚构街区，示例路线在六十四米后右转"
        picture.isAccessibilityElement = true
        let preview = page("手机预览 · 离线示意") {
            [SettingsSection("5 寸领航 · 虚构路线", footer: "全部为本地示例。不使用 Key、真实位置或地图服务，不会投屏。", [.view(picture)])]
        }
        let renderer = AeroNavDashboardRenderer(streetMapSource: PhoneStreetFixture())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let output = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 384), format: format)
        let route = AmapRideMapSnapshot(origin: AmapRideCoordinate(longitude: 0, latitude: 0), remainingSeconds: 120,
            passedPoints: [CGPoint(x: 0, y: -50), .zero],
            upcomingPoints: [.zero, CGPoint(x: 0, y: 64), CGPoint(x: 120, y: 64)],
            nextTurnPoint: CGPoint(x: 0, y: 64), nextManeuverMeters: 64, routeHeadingDegrees: 0,
            secondaryTurn: nil, remainingMeters: 520, totalMeters: 570)
        let cue = AmapRideCue(symbol: "arrow.turn.up.right", title: "右转", distance: "64 m", detail: "示例路")
        let refresh: () -> Void = { [weak self, weak picture, weak renderer] in
            guard self?.phoneStreetAvailable == true, let renderer, let picture, picture.window != nil else { return }
            let frame = AeroNavDashboardRenderer.Frame(profile: .fiveInch, config: NavFirstConfig(),
                light: false, time: ProcessInfo.processInfo.systemUptime,
                speed: nil, needle: nil, actual: nil, limit: 60, parked: false,
                fix: CLLocation(latitude: 0, longitude: 0), cue: cue, route: route, clock: "--:--",
                heading: nil, distance: 0, elapsed: 0, maximum: 0, sprint: nil, forwardG: 0,
                bms: nil, whPerKm: nil, media: nil)
            picture.image = output.image { context in
                context.cgContext.translateBy(x: 0, y: -48)
                renderer.draw(in: context.cgContext, frame: frame)
            }
        }
        preview.onDisplayed = {
            renderer.streetFrameReady = refresh
            refresh()
        }
        preview.onLeave = {
            renderer.streetFrameReady = nil
            renderer.stop()
        }
        return preview
    }

    private func navFirstPage() -> SettingsPageController {
        page("导航设置") { [unowned self] in
            let config = NavFirstConfig.saved
            func menu(_ titles: [String], _ selected: Int?, change: @escaping (inout NavFirstConfig, Int) -> Void) -> ChoiceMenu {
                let control = ChoiceMenu(items: titles)
                control.selectedSegmentIndex = selected ?? 0
                control.addAction(UIAction { [weak self, weak control] _ in
                    guard let index = control?.selectedSegmentIndex, titles.indices.contains(index) else { return }
                    var next = NavFirstConfig.saved
                    change(&next, index)
                    next.save()
                    self?.reloadVisibleSettings()
                }, for: .valueChanged)
                return control
            }
            let modes = NavMapBackgroundMode.allCases
            let kinds = NavWidgetKind.allCases
            let presets: [SettingsRow] = NavWidgetPreset.allCases.map { preset in
                var row = SettingsRow.action(preset.rawValue) { [weak self] in
                    var next = NavFirstConfig.saved
                    (next.slotA, next.slotB) = preset.slots
                    next.save()
                    self?.reloadVisibleSettings()
                }
                row.checked = { NavFirstConfig.saved.preset == preset }
                return row
            }
            let model = self.selectedYadeaProfile
            let area = YadeaDisplayAreaEditor(profile: model, area: model.navArea)
            let sliders = area.labels.indices.map {
                self.yadeaSliderRow(area.labels[$0], slider: area.sliders[$0], value: area.values[$0])
            }
            var sections = [
                SettingsSection("领航", footer: "4.3 寸只显示 A 摘要。选中另一栏的组件会交换位置。", [
                    .control("底图", menu(modes.map(\.title), modes.firstIndex(of: config.mapBgMode)) { $0.mapBgMode = modes[$1] }),
                    .control("左栏 A", menu(kinds.map(\.title), kinds.firstIndex(of: config.slotA)) { $0.select(kinds[$1], forA: true) }),
                    .control("右栏 B", menu(kinds.map(\.title), kinds.firstIndex(of: config.slotB)) { $0.select(kinds[$1], forA: false) })
                ]),
                self.phoneStreetSection(),
                SettingsSection("组件预设", presets)
            ]
            if !self.running {
                sections.append(SettingsSection("显示区域 · \(model.title)", footer: "按尺寸共用裁剪设置。5 寸上下各 48 像素已自动避让，滑块为额外边距。", [.view(area.preview)] + sliders + [
                    .action("应用边距") { [weak self] in
                        guard model.width - area.area.left - area.area.right >= 200,
                              model.height - area.area.top - area.area.bottom >= 140 else {
                            self?.alert("无法应用", "有效显示区域至少为 200 × 140 像素。")
                            return
                        }
                        area.area.save(for: model)
                        self?.reloadVisibleSettings()
                    },
                    .action("恢复领航默认边距") { [weak self] in
                        model.navDefaultArea.save(for: model)
                        self?.reloadVisibleSettings()
                    }
                ]))
                let models: [SettingsRow] = YadeaInstrumentProfile.settingsOrder.map { profile in
                    .action("雅迪 \(profile.navID) 寸") { [weak self] in
                        do { try self?.applyNavPreset(YadeaVehiclePresetBundle(profile, defaults: true)) }
                        catch { self?.alert("无法应用", error.localizedDescription) }
                    }
                }
                sections.append(SettingsSection("内置车型", footer: "套用后切换到领航，恢复该尺寸默认边距、通勤组件和 Apple 地图，关闭 25 km/h 封顶，超速阈值设为 45 km/h。", models))
                sections.append(SettingsSection("领航配置文件", [
                    .action("导入 JSON") { [weak self] in
                        guard let self else { return }
                        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
                        picker.delegate = self
                        self.navPresetPicker = picker
                        (self.settingsNavigation?.topViewController ?? self).present(picker, animated: true)
                    },
                    .action("导出当前配置") { [weak self] in
                        guard let self else { return }
                        do {
                            let preset = YadeaVehiclePresetBundle(model)
                            _ = try preset.validated()
                            let file = FileManager.default.temporaryDirectory.appendingPathComponent("YadaFlow-Nav-\(model.navID).json")
                            let encoder = JSONEncoder()
                            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                            try encoder.encode(preset).write(to: file, options: .atomic)
                            let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
                            (self.settingsNavigation?.topViewController ?? self).present(picker, animated: true)
                        } catch { self.alert("无法导出", error.localizedDescription) }
                    }
                ]))
            }
            return sections
        }
    }

    private func importNavPreset(_ file: URL) {
        do {
            guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 65536 else {
                throw YadeaVehiclePresetBundle.Invalid.schema
            }
            let preset = try JSONDecoder().decode(YadeaVehiclePresetBundle.self, from: Data(contentsOf: file))
            try applyNavPreset(preset)
        } catch is DecodingError {
            alert("导入失败", "请检查领航 JSON 的字段、底图类型与组件名称。原配置已保留。")
        } catch {
            alert("导入失败", error.localizedDescription)
        }
    }

    private func applyNavPreset(_ preset: YadeaVehiclePresetBundle) throws {
        let (model, area) = try preset.validated()
        guard !running, let index = YadeaInstrumentProfile.settingsOrder.firstIndex(of: model) else { return }
        yadeaSizeControl.selectedSegmentIndex = index
        yadeaSizeChanged()
        area.save(for: model)
        UserDefaults.standard.set(preset.speedCap25, forKey: "yadeaDashboardSpeedCap25")
        var track = TrackV4Config.saved
        track.overspeedThreshold = preset.speedLimit
        track.save()
        NavFirstConfig(mapBgMode: preset.mapBgMode, slotA: preset.slotA, slotB: preset.slotB).save()
        yadeaDashboardStyleControl.selectedSegmentIndex = DashboardStyle.navFirst.segmentIndex
        yadeaDashboardStyleChanged()
        reloadVisibleSettings()
        alert("已应用领航配置", preset.name)
    }


    private func yadeaSideWidgetsPage() -> SettingsPageController {
        page("仪表小组件布局") { [unowned self] in
            let config = DashboardSideWidgetsConfig.saved
            func apply(_ mutate: (inout DashboardSideWidgetsConfig) -> Void) {
                var next = DashboardSideWidgetsConfig.saved
                mutate(&next)
                next.save()
                self.rideDashboard?.setSideWidgetsConfig(next, persist: false)
                self.reloadVisibleSettings()
            }
            func makeMenu(items: [String], selected: Int, onChange: @escaping (Int) -> Void) -> ChoiceMenu {
                let menu = ChoiceMenu(items: items)
                menu.selectedSegmentIndex = selected
                menu.addAction(UIAction { [weak menu] _ in
                    guard let idx = menu?.selectedSegmentIndex else { return }
                    onChange(idx)
                }, for: .valueChanged)
                return menu
            }

            let presetRows: [SettingsRow] = DashboardWidgetPreset.allCases.map { preset in
                let presetIcon: (String, UIColor)
                switch preset {
                case .commute: presetIcon = ("sparkles", .systemBlue)
                case .sport: presetIcon = ("flame.fill", .systemRed)
                case .bmsPro: presetIcon = ("bolt.batteryblock.fill", .systemGreen)
                }
                var row = SettingsRow.action(preset.title, icon: presetIcon) {
                    apply { $0 = preset.config }
                }
                row.subtitle = { preset.subtitle }
                row.checked = { DashboardSideWidgetsConfig.saved == preset.config }
                return row
            }

            let modeTitles = DashboardSideLayoutMode.allCases.map(\.title)
            let largeTitles = DashboardLargeWidget.allCases.map(\.title)
            let smallCases = DashboardSmallWidget.allCases
            let smallTitles = smallCases.map(\.title)

            var leftRows: [SettingsRow] = [
                .control("左侧布局", icon: ("rectangle.split.1x2", .systemBlue),
                         makeMenu(items: modeTitles, selected: config.leftMode.rawValue) { idx in
                             apply { $0.leftMode = DashboardSideLayoutMode(rawValue: idx) ?? .single; $0.autoSwitchRightBottomToBMS = false }
                         })
            ]
            if config.leftMode == .single {
                leftRows.append(.control("左侧组件", icon: ("square.fill", .systemIndigo),
                                         makeMenu(items: largeTitles, selected: config.leftLarge.rawValue) { idx in
                                             apply { $0.leftLarge = DashboardLargeWidget(rawValue: idx) ?? .navCard; $0.autoSwitchRightBottomToBMS = false }
                                         }))
            } else {
                leftRows.append(.control("左上组件", icon: ("rectangle.tophalf.filled", .systemIndigo),
                                         makeMenu(items: smallTitles, selected: smallCases.firstIndex(of: config.leftTop) ?? 0) { idx in
                                             apply { $0.leftTop = smallCases.indices.contains(idx) ? smallCases[idx] : .miniTBT; $0.autoSwitchRightBottomToBMS = false }
                                         }))
                leftRows.append(.control("左下组件", icon: ("rectangle.bottomhalf.filled", .systemIndigo),
                                         makeMenu(items: smallTitles, selected: smallCases.firstIndex(of: config.leftBottom) ?? 0) { idx in
                                             apply { $0.leftBottom = smallCases.indices.contains(idx) ? smallCases[idx] : .accelTimer; $0.autoSwitchRightBottomToBMS = false }
                                         }))
            }

            var rightRows: [SettingsRow] = [
                .control("右侧布局", icon: ("rectangle.split.1x2", .systemOrange),
                         makeMenu(items: modeTitles, selected: config.rightMode.rawValue) { idx in
                             apply { $0.rightMode = DashboardSideLayoutMode(rawValue: idx) ?? .single; $0.autoSwitchRightBottomToBMS = false }
                         })
            ]
            if config.rightMode == .single {
                rightRows.append(.control("右侧组件", icon: ("square.fill", .systemTeal),
                                          makeMenu(items: largeTitles, selected: config.rightLarge.rawValue) { idx in
                                              apply { $0.rightLarge = DashboardLargeWidget(rawValue: idx) ?? .powerLoadGauge; $0.autoSwitchRightBottomToBMS = false }
                                          }))
            } else {
                rightRows.append(.control("右上组件", icon: ("rectangle.tophalf.filled", .systemTeal),
                                          makeMenu(items: smallTitles, selected: smallCases.firstIndex(of: config.rightTop) ?? 0) { idx in
                                              apply { $0.rightTop = smallCases.indices.contains(idx) ? smallCases[idx] : .compactMusic; $0.autoSwitchRightBottomToBMS = false }
                                          }))
                rightRows.append(.control("右下组件", icon: ("rectangle.bottomhalf.filled", .systemTeal),
                                          makeMenu(items: smallTitles, selected: smallCases.firstIndex(of: config.rightBottom) ?? 0) { idx in
                                              apply { $0.rightBottom = smallCases.indices.contains(idx) ? smallCases[idx] : .accelTimer; $0.autoSwitchRightBottomToBMS = false }
                                          }))
            }

            return [
                SettingsSection("一键预设方案", footer: "选择预设后会立即生效，也可在下方自由混搭。", presetRows),
                SettingsSection("左侧区域（222 × 252）", footer: "可选择整块大组件，或拆分为上下两个 222 × 121 小组件。", leftRows),
                SettingsSection("右侧区域（222 × 252）", footer: "所有修改实时同步至 M Power 运动表盘。注：音乐组件受 iOS 权限限制仅支持 Apple Music，使用其他音乐 App 建议替换为导航、BMS 或性能组件。", rightRows)
            ]
        }
    }

    private func sessionLogDate(for url: URL) -> Date {
        let stem = url.deletingPathExtension().lastPathComponent
        if stem.count > 9 {
            let raw = String(stem.dropLast(9))
            let parts = raw.split(separator: "T", maxSplits: 1)
            if parts.count == 2 {
                let iso = "\(parts[0])T\(parts[1].replacingOccurrences(of: "-", with: ":"))"
                if let parsed = sessionLogTimestamp.date(from: iso) { return parsed }
            }
        }
        if let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
           let modified = values.contentModificationDate {
            return modified
        }
        return Date()
    }

    private func sessionLogsByDatePage(records: [URL]) -> SettingsPageController {
        let calendar = Calendar.current
        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.dateFormat = "yyyy-MM-dd"

        let datedRecords: [(url: URL, dayStart: Date, dayKey: String)] = records.map { url in
            let date = sessionLogDate(for: url)
            let dayStart = calendar.startOfDay(for: date)
            return (url, dayStart, dayFormatter.string(from: dayStart))
        }
        let earliestDay = datedRecords.map(\.dayStart).min() ?? calendar.startOfDay(for: Date())
        let latestDay = datedRecords.map(\.dayStart).max() ?? calendar.startOfDay(for: Date())

        let startPicker = UIDatePicker()
        startPicker.datePickerMode = .date
        startPicker.preferredDatePickerStyle = .compact
        startPicker.minimumDate = earliestDay
        startPicker.maximumDate = latestDay
        startPicker.date = latestDay
        startPicker.sizeToFit()

        let endPicker = UIDatePicker()
        endPicker.datePickerMode = .date
        endPicker.preferredDatePickerStyle = .compact
        endPicker.minimumDate = earliestDay
        endPicker.maximumDate = latestDay
        endPicker.date = latestDay
        endPicker.sizeToFit()

        let grouped = Dictionary(grouping: datedRecords, by: \.dayKey)
        let sortedDays = grouped.keys.sorted(by: >)

        return page("按日期导出日志") { [unowned self] in
            let dayRows: [SettingsRow] = sortedDays.map { dayKey in
                let urls = (grouped[dayKey] ?? []).map(\.url)
                return .action("\(dayKey)（\(urls.count) 条）", icon: ("calendar.badge.clock", .systemBlue)) { [unowned self] in
                    self.exportLogsAsZip(urls: urls, archiveName: "YadeaLogs-\(dayKey)")
                }
            }
            return [
                SettingsSection("自定义日期范围", footer: "选取起止日期（含当天），打包导出该日期范围内的所有会话与诊断日志。", [
                    self.datePickerRow("开始日期", picker: startPicker),
                    self.datePickerRow("结束日期", picker: endPicker),
                    .action("导出所选日期日志 (.zip)", icon: ("square.and.arrow.up", .systemGreen)) { [unowned self] in
                        let startDay = calendar.startOfDay(for: startPicker.date)
                        let endDay = calendar.startOfDay(for: endPicker.date)
                        let lower = min(startDay, endDay)
                        let upper = max(startDay, endDay)
                        let selected = datedRecords.filter { $0.dayStart >= lower && $0.dayStart <= upper }.map(\.url)
                        guard !selected.isEmpty else {
                            self.alert("所选日期无日志", "该日期范围内没有会话或诊断日志，请调整日期后重试。")
                            return
                        }
                        let lowerText = dayFormatter.string(from: lower)
                        let upperText = dayFormatter.string(from: upper)
                        let name = lowerText == upperText ? "YadeaLogs-\(lowerText)" : "YadeaLogs-\(lowerText)_to_\(upperText)"
                        self.exportLogsAsZip(urls: selected, archiveName: name)
                    }
                ]),
                SettingsSection("按单日快速导出", footer: "点击任意日期可直接打包导出当天的全部日志。", dayRows)
            ]
        }
    }

    private func sessionLogDetail(_ url: URL, title: String) -> SettingsPageController {
        let detail = UITextView()
        detail.isEditable = false
        detail.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        detail.heightAnchor.constraint(equalToConstant: 420).isActive = true
        let contents = (try? String(contentsOf: url, encoding: .utf8)) ?? "日志暂时无法读取。"
        detail.text = contents
        let safeTitle = title.replacingOccurrences(of: ":", with: "-")
        return page(title) { [unowned self] in
            [SettingsSection([
                .view(detail),
                .action("导出压缩包 (.zip)", icon: ("square.and.arrow.up", .systemGreen)) { [unowned self] in
                    self.exportLogsAsZip(urls: [url], archiveName: "YadeaLog-\(safeTitle)")
                },
                .action("复制完整会话", icon: ("doc.on.doc", .systemBlue)) {
                    UIPasteboard.general.string = contents
                }
            ])]
        }
    }

    private func exportLogsAsZip(urls: [URL], archiveName: String) {
        guard !urls.isEmpty else {
            alert("暂无日志", "还没有可导出的会话或诊断日志。")
            return
        }
        let fm = FileManager.default
        let stagingRoot = fm.temporaryDirectory.appendingPathComponent("YadeaLogExport-\(UUID().uuidString)", isDirectory: true)
        let bundleDir = stagingRoot.appendingPathComponent(archiveName, isDirectory: true)
        do {
            try fm.createDirectory(at: bundleDir, withIntermediateDirectories: true)
            for url in urls {
                // A session can finish and be archived after its export page was opened.
                let source = url.pathExtension == "running" && !fm.fileExists(atPath: url.path)
                    ? url.deletingPathExtension().appendingPathExtension("log") : url
                let targetName = source.lastPathComponent.hasSuffix(".txt") ? source.lastPathComponent : "\(source.lastPathComponent).txt"
                let dest = bundleDir.appendingPathComponent(targetName)
                try? fm.removeItem(at: dest)
                try fm.copyItem(at: source, to: dest)
            }
            var coordinatorError: NSError?
            var exportedZip: URL?
            var copyError: Error?
            NSFileCoordinator().coordinate(readingItemAt: bundleDir, options: [.forUploading], error: &coordinatorError) { zippedURL in
                let finalZip = fm.temporaryDirectory.appendingPathComponent("\(archiveName).zip")
                do {
                    try? fm.removeItem(at: finalZip)
                    try fm.copyItem(at: zippedURL, to: finalZip)
                    exportedZip = finalZip
                } catch {
                    copyError = error
                }
            }
            try? fm.removeItem(at: stagingRoot)
            if let error = coordinatorError ?? copyError { throw error }
            guard let zipURL = exportedZip else {
                throw NSError(domain: "CarWithin", code: 1, userInfo: [NSLocalizedDescriptionKey: "未能生成压缩包"])
            }
            let sheet = UIActivityViewController(activityItems: [zipURL], applicationActivities: nil)
            let presenter = presentedViewController ?? settingsNavigation ?? self
            sheet.popoverPresentationController?.sourceView = presenter.view
            sheet.popoverPresentationController?.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
            presenter.present(sheet, animated: true)
        } catch {
            try? fm.removeItem(at: stagingRoot)
            alert("导出失败", error.localizedDescription)
        }
    }

    fileprivate func logPage() -> SettingsPageController {
        let controller = page(CWL("日志")) { [unowned self] in
            [
                SettingsSection(footer: "实时预览最多显示 200 条。完整日志按 CarPlay 会话保存。", [.view(logView)]),
                SettingsSection([.page("会话记录", icon: ("clock.arrow.circlepath", .systemBlue)) { [unowned self] in
                    self.sessionLogsPage()
                }]),
                SettingsSection([.action(CWL("复制日志"), icon: ("doc.on.doc.fill", .systemBlue)) { [unowned self] in
                    self.copyLog(); self.alert(CWL("已复制"), CWL("日志已复制到剪贴板。"))
                }])
            ]
        }
        logView.constraints.filter { $0.firstAttribute == .height }.forEach { $0.constant = 380 }
        controller.onAppear = { [unowned self] in
            self.logView.text = self.lines.joined(separator: "\n")
            if !self.logView.text.isEmpty { self.logView.scrollRangeToVisible(NSRange(location: self.logView.text.utf16.count - 1, length: 1)) }
        }
        return controller
    }

    private func iPadModeSections() -> [SettingsSection] {
        var sections: [SettingsSection] = []
        if UIDevice.current.userInterfaceIdiom == .pad {
            sections.append(SettingsSection(CWL("iPad 模式"), footer: CWL("接收其他 iPhone 的 CarPlay，或把这台设备的 CarPlay 投送到另一台 iPad。"), [.view(modeControl)]))
            if modeControl.selectedSegmentIndex == 0 {
                sections.append(SettingsSection(footer: CWL("用蓝牙通知 iPhone 连接这块接收屏。"), [
                    .control(CWL("蓝牙引导"), icon: ("dot.radiowaves.right", .systemBlue), bluetoothSetupSwitch)
                ]))
            }
        }
        return sections
    }

    private func diagnosticsSection() -> SettingsSection {
        var system = utsname(); uname(&system)
        let model = withUnsafeBytes(of: &system.machine) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        return SettingsSection(CWL("诊断信息"), [
            .page(CWL("日志"), icon: ("doc.text.fill", .systemGray)) { [unowned self] in self.logPage() },
            .info(CWL("浏览器页面"), BrowserReceiverPage.version),
            .info(CWL("设备"), "\(model) · iOS \(UIDevice.current.systemVersion)"),
            .info(CWL("MFi 身份"), identity != nil ? CWL("已载入") : CWL("未载入"))
        ])
    }

    private func diagnosticsPage() -> SettingsPageController {
        page(CWL("诊断")) { [unowned self] in
            [diagnosticsSection()] + iPadModeSections()
        }
    }

    fileprivate func aboutPage() -> SettingsPageController {
        page(CWL("关于 YadaFlow")) { [unowned self] in
            [
                SettingsSection([.view(self.aboutIdentityCard())]),
                SettingsSection(self.aboutLinks())
            ]
        }
    }

    private func aboutIdentityCard() -> UIView {
        let info = Bundle.main.infoDictionary ?? [:]
        let primaryIcon = (info["CFBundleIcons"] as? [String: Any])?["CFBundlePrimaryIcon"] as? [String: Any]
        let iconName = (primaryIcon?["CFBundleIconFiles"] as? [String])?.first
        let image = iconName.flatMap { UIImage(named: $0) } ?? Self.carButtonIcon.flatMap { UIImage(data: $0) }
        let icon = UIImageView(image: image)
        icon.contentMode = .scaleAspectFit
        icon.layer.cornerRadius = 17
        icon.layer.cornerCurve = .continuous
        icon.clipsToBounds = true
        icon.isAccessibilityElement = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 76),
            icon.heightAnchor.constraint(equalTo: icon.widthAnchor)
        ])
        let name = UILabel()
        name.text = "YadaFlow"
        name.font = .preferredFont(forTextStyle: .title2)
        name.adjustsFontForContentSizeCategory = true
        name.accessibilityTraits.insert(.header)
        let version = UILabel()
        version.text = (CarWithinLanguage.isEnglish ? "Version " : "版本 ") + installedAppVersion
        version.font = .preferredFont(forTextStyle: .subheadline)
        version.textColor = .secondaryLabel
        version.adjustsFontForContentSizeCategory = true
        let introduction = UILabel()
        introduction.text = CWL("在 iPhone 上启动 CarPlay，通过浏览器或兼容的 CarLife 车机查看和操控。")
        introduction.font = .preferredFont(forTextStyle: .subheadline)
        introduction.textColor = .secondaryLabel
        introduction.adjustsFontForContentSizeCategory = true
        introduction.textAlignment = .center
        introduction.numberOfLines = 0

        let card = UIStackView(arrangedSubviews: [icon, name, version, introduction])
        card.axis = .vertical
        card.alignment = .center
        card.spacing = 4
        card.setCustomSpacing(12, after: icon)
        card.setCustomSpacing(12, after: version)
        card.isLayoutMarginsRelativeArrangement = true
        card.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 8, bottom: 16, trailing: 8)
        return card
    }

}

extension ReceiverViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if controller === navPresetPicker {
            navPresetPicker = nil
            guard let url = urls.first else { return }
            let apply = { [weak self] in self?.importNavPreset(url) }
            if controller.presentingViewController != nil {
                controller.dismiss(animated: true) { apply() }
            } else {
                DispatchQueue.main.async { apply() }
            }
            return
        }
        if controller === vehiclePresetPicker {
            vehiclePresetPicker = nil
            guard let url = urls.first else { return }
            let presentImport: () -> Void = { [weak self] in self?.importVehiclePresetFile(url) }
            if controller.presentingViewController != nil {
                controller.dismiss(animated: true, completion: presentImport)
            } else {
                DispatchQueue.main.async(execute: presentImport)
            }
            return
        }
        guard let url = urls.first, !running else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 512 * 1024,
              let data = try? Data(contentsOf: url) else { alert(CWL("无法导入"), CWL("请选择不超过 512 KB 的 P12 证书。")); return }
        let prompt = UIAlertController(title: CWL("证书密码"), message: CWL("密码与证书仅保存在本机 Keychain。"), preferredStyle: .alert)
        prompt.addTextField { $0.isSecureTextEntry = true; $0.placeholder = CWL("P12 密码，可为空") }
        prompt.addAction(UIAlertAction(title: CWL("取消"), style: .cancel))
        prompt.addAction(UIAlertAction(title: CWL("导入"), style: .default) { [weak self, weak prompt] _ in
            do {
                try HTTPSConfiguration.importCertificate(data, password: prompt?.textFields?.first?.text ?? "")
                self?.httpsStatus.text = CWL("证书通过本机域名、有效期和信任校验，重新启动 CarPlay 后生效。")
                self?.reloadVisibleSettings()
            } catch { self?.httpsStatus.text = error.localizedDescription }
        })
        let presentPrompt = { [weak self] in
            guard let self else { return }
            (self.settingsNavigation ?? self).present(prompt, animated: true)
        }
        if controller.presentingViewController != nil {
            controller.dismiss(animated: true, completion: presentPrompt)
        } else {
            DispatchQueue.main.async(execute: presentPrompt)
        }
    }
}

#if !targetEnvironment(macCatalyst)
private final class VehiclePresetQRScanner: UIViewController, DataScannerViewControllerDelegate {
    private let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                    isGuidanceEnabled: true)
    private let onLink: (String) -> Void
    private let onUnavailable: () -> Void
    private var finished = false

    init(onLink: @escaping (String) -> Void, onUnavailable: @escaping () -> Void) {
        self.onLink = onLink
        self.onUnavailable = onUnavailable
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = CWL("扫描预设二维码")
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        scanner.delegate = self
        addChild(scanner)
        view.addSubview(scanner.view)
        scanner.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scanner.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scanner.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scanner.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scanner.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        scanner.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !finished else { return }
        do { try scanner.startScanning() }
        catch { finish(onUnavailable) }
    }

    override func viewWillDisappear(_ animated: Bool) {
        scanner.stopScanning()
        super.viewWillDisappear(animated)
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
        for item in addedItems {
            guard case .barcode(let barcode) = item, let text = barcode.payloadStringValue,
                  URL(string: text)?.host?.lowercased() == "github.com"
                    || text.lowercased().hasPrefix("github.com/") else { continue }
            let onLink = onLink
            finish { onLink(text) }
            return
        }
    }

    func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
        finish(onUnavailable)
    }

    @objc private func cancel() { finish() }

    private func finish(_ completion: (() -> Void)? = nil) {
        guard !finished else { return }
        finished = true
        scanner.stopScanning()
        dismiss(animated: true, completion: completion)
    }
}
#endif


extension ReceiverViewController: UIAdaptivePresentationControllerDelegate {
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        settingsDismissed()
    }
}

extension ReceiverViewController: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        guard let provider = results.first?.itemProvider else {
            picker.dismiss(animated: true)
            return
        }
        let identifier = provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .image) == true }
            ?? UTType.image.identifier
        picker.dismiss(animated: true) { [weak self] in
            self?.importVehicleIcon(from: provider, typeIdentifier: identifier)
        }
    }

    private func importVehicleIcon(from provider: NSItemProvider, typeIdentifier: String) {
        importingVehicleIcon = true
        reloadVisibleSettings()
        provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { [weak self] url, _ in
            let png = url.flatMap(Self.vehicleIconPNG(at:))
            DispatchQueue.main.async {
                guard let self else { return }
                self.importingVehicleIcon = false
                defer { self.reloadVisibleSettings() }
                guard let png else {
                    self.alert(CWL("无法读取图片"), CWL("请选择另一张照片再试。"))
                    return
                }
                UserDefaults.standard.set(png, forKey: Self.customVehicleIconKey)
            }
        }
    }
}
