import UIKit
import UniformTypeIdentifiers

// Community packages are configuration only. They cannot supply code, layouts
// that cover safety indicators, or any vehicle/connection settings.
struct YadaCommunityPreset: Codable {
    let schema: Int
    let id: String
    let name: String
    let theme: String
    let sizes: [Int]

    var style: DashboardStyle? {
        switch theme {
        case "mpower": return .mPower
        case "navigation": return .navFirst
        case "f1": return .track
        default: return nil
        }
    }

    var isValid: Bool {
        schema == 1 && (1...64).contains(id.utf8.count) &&
        id.utf8.allSatisfy { (48...57).contains($0) || (97...122).contains($0) || $0 == 45 } &&
        (1...36).contains(name.count) && name == name.trimmingCharacters(in: .whitespacesAndNewlines) &&
        !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } &&
        style != nil && (1...4).contains(sizes.count) && Set(sizes).count == sizes.count &&
        sizes.allSatisfy { (0...3).contains($0) }
    }

    static let examples = [
        Self(schema: 1, id: "yada-mpower", name: "M Power 运动", theme: "mpower", sizes: [0, 1, 2, 3]),
        Self(schema: 1, id: "yada-navigation", name: "领航", theme: "navigation", sizes: [0, 1, 2, 3]),
        Self(schema: 1, id: "yada-f1", name: "F1", theme: "f1", sizes: [0, 1, 2, 3])
    ]
}

extension ReceiverViewController {
    func showCommunityThemes() {
        let page = YadaCommunityThemesController(
            size: { [weak self] in self?.communitySizeIndex ?? 1 },
            dark: { [weak self] in self?.communityUsesDarkAppearance ?? false },
            apply: { [weak self] style in self?.applyCommunityDashboard(style) })
        let navigation = UINavigationController(rootViewController: page)
        navigation.view.tintColor = RideInk.accent
        navigation.overrideUserInterfaceStyle = communityUsesDarkAppearance ? .dark : .light
        present(navigation, animated: true)
    }
}

@MainActor
enum DashboardHomeArtwork {
    static let dimensions = ["4.3 寸", "5 寸", "6 寸", "7 寸"]
    private static let files = ["43", "5", "6", "7"]
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 24
        return cache
    }()

    static func image(style: DashboardStyle, index: Int, dark: Bool) -> UIImage? {
        guard files.indices.contains(index) else { return nil }
        let prefix: String
        switch style {
        case .mPower: prefix = "mp"
        case .navFirst: prefix = "nav"
        case .track: prefix = "f1"
        case .minimal: return nil
        }
        let resource = prefix + files[index] + (dark ? "night" : "day")
        let key = resource as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let path = Bundle.main.path(forResource: resource, ofType: "webp", inDirectory: "HomeDashboards"),
              let image = UIImage(contentsOfFile: path) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

@MainActor
private final class YadaCommunityThemesController: UITableViewController, UIDocumentPickerDelegate {
    private static let storageKey = "YadaFlow.community.themePresets.v1"
    private static let byteLimit = 16 * 1024
    private let size: () -> Int
    private let dark: () -> Bool
    private typealias Ink = ReceiverViewController.RideInk
    private let apply: (DashboardStyle) -> Void
    private var installed: [YadaCommunityPreset] = []
    private var isDownloading = false

    init(size: @escaping () -> Int, dark: @escaping () -> Bool, apply: @escaping (DashboardStyle) -> Void) {
        self.size = size
        self.dark = dark
        self.apply = apply
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "社区主题"
        tableView.backgroundColor = Ink.background
        tableView.separatorColor = Ink.edge
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closePage))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "导入", style: .plain, target: self, action: #selector(showImports))
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([YadaCommunityPreset].self, from: data) {
            installed = Array(saved.filter { $0.isValid }.prefix(32))
        }
    }

    @objc private func closePage() { dismiss(animated: true) }

    private func save() {
        if let data = try? JSONEncoder().encode(installed) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? installed.count : YadaCommunityPreset.examples.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "已安装" : "内置示例"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? (installed.isEmpty ? "可从文件或 GitHub 导入主题预设。" : "向左滑动可移除预设，不改变当前表盘。")
            : "本版支持配置型主题预设，使用已有表盘渲染器。"
    }

    private func preset(at path: IndexPath) -> YadaCommunityPreset {
        path.section == 0 ? installed[path.row] : YadaCommunityPreset.examples[path.row]
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = preset(at: indexPath)
        let index = size()
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.backgroundColor = Ink.panel
        cell.accessoryType = .disclosureIndicator

        let artwork = UIImageView(image: item.style.flatMap { DashboardHomeArtwork.image(style: $0, index: index, dark: dark()) })
        artwork.contentMode = .scaleAspectFit
        artwork.backgroundColor = Ink.screen
        artwork.clipsToBounds = true
        artwork.layer.cornerRadius = 8
        artwork.setContentHuggingPriority(.required, for: .horizontal)
        artwork.setContentCompressionResistancePriority(.required, for: .horizontal)
        let installedCard = indexPath.section == 0
        if installedCard {
            artwork.heightAnchor.constraint(equalTo: artwork.widthAnchor, multiplier: 0.48).isActive = true
        } else {
            NSLayoutConstraint.activate([
                artwork.widthAnchor.constraint(equalToConstant: 96),
                artwork.heightAnchor.constraint(equalToConstant: 46)
            ])
        }

        let title = UILabel()
        title.text = item.name
        title.font = .preferredFont(forTextStyle: .headline)
        title.adjustsFontForContentSizeCategory = true
        title.textColor = Ink.ink
        title.numberOfLines = 0
        let label = UILabel()
        label.text = item.sizes.contains(index) ? "兼容当前尺寸" : "不兼容当前尺寸"
        label.font = .preferredFont(forTextStyle: .caption1)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = Ink.note
        label.numberOfLines = 0

        let text = UIStackView(arrangedSubviews: [title, label])
        text.axis = .vertical
        text.spacing = 3
        let row = UIStackView(arrangedSubviews: [artwork, text])
        row.axis = installedCard ? .vertical : .horizontal
        row.alignment = installedCard ? .fill : .center
        row.spacing = installedCard ? 7 : 12
        if installedCard { artwork.setContentHuggingPriority(.defaultLow, for: .horizontal) }
        row.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 10),
            row.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -10),
            row.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -6)
        ])
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = [title.text, label.text].compactMap { $0 }.joined(separator: "，")
        cell.accessibilityHint = "查看表盘大图"
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = preset(at: indexPath)
        let index = size()
        guard let style = item.style, DashboardHomeArtwork.dimensions.indices.contains(index) else { return }
        let detail = YadaCommunityArtworkController(item: item, style: style, index: index, dark: dark()) { [weak self] in
            guard let self, self.size() == index, item.sizes.contains(index) else { return }
            self.dismiss(animated: true) { self.apply(style) }
        }
        navigationController?.pushViewController(detail, animated: true)
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        indexPath.section == 0
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete, indexPath.section == 0, installed.indices.contains(indexPath.row) else { return }
        installed.remove(at: indexPath.row)
        save()
        tableView.reloadData()
    }

    private func notice(_ text: String) {
        let alert = UIAlertController(title: "社区主题", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        if view.window != nil, presentedViewController == nil { present(alert, animated: true) }
    }

    @objc private func showImports() {
        let alert = UIAlertController(title: "导入主题预设", message: "导入后可先查看，再手动应用。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "从文件导入", style: .default) { [weak self] _ in
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
            picker.delegate = self
            self?.present(picker, animated: true)
        })
        alert.addAction(UIAlertAction(title: "输入 GitHub 链接", style: .default) { [weak self] _ in self?.showURLInput() })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func showURLInput() {
        let alert = UIAlertController(title: "从 GitHub 导入", message: "粘贴指向具体提交的 JSON 文件链接。", preferredStyle: .alert)
        alert.addTextField {
            $0.placeholder = "https://github.com/…"
            $0.keyboardType = .URL
            $0.autocorrectionType = .no
            $0.autocapitalizationType = .none
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "下载", style: .default) { [weak self, weak alert] _ in
            self?.download(alert?.textFields?.first?.text ?? "")
        })
        present(alert, animated: true)
    }

    nonisolated private static func pinnedURL(_ input: String) -> URL? {
        guard let c = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme == "https", let host = c.host?.lowercased(), c.user == nil, c.password == nil,
              c.port == nil, c.query == nil, c.fragment == nil,
              host == "github.com" || host == "raw.githubusercontent.com" else { return nil }
        var parts = c.path.split(separator: "/").map(String.init)
        guard parts.count >= (host == "github.com" ? 5 : 4),
              parts.allSatisfy({ $0 != "." && $0 != ".." && $0.utf8.allSatisfy {
                  (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45, 46, 95].contains($0)
              } }) else { return nil }
        if host == "github.com" {
            guard parts[2] == "blob" else { return nil }
            parts.remove(at: 2)
        }
        guard parts[2].utf8.count == 40, parts[2].lowercased().utf8.allSatisfy({
            (48...57).contains($0) || (97...102).contains($0)
        }), parts.last?.lowercased().hasSuffix(".json") == true else { return nil }
        return URL(string: "https://raw.githubusercontent.com/" + parts.joined(separator: "/"))
    }

    private func download(_ input: String) {
        guard !isDownloading else { return }
        guard let url = Self.pinnedURL(input) else { notice("仅支持固定到提交的 GitHub JSON 文件链接。"); return }
        isDownloading = true
        navigationItem.rightBarButtonItem?.isEnabled = false
        Task {
            defer {
                isDownloading = false
                navigationItem.rightBarButtonItem?.isEnabled = true
            }
            do {
                let config = URLSessionConfiguration.ephemeral
                config.timeoutIntervalForRequest = 15
                config.timeoutIntervalForResource = 30
                config.httpShouldSetCookies = false
                let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
                defer { session.invalidateAndCancel() }
                let (bytes, response) = try await session.bytes(from: url)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      http.url == url, response.expectedContentLength <= Int64(Self.byteLimit) else {
                    notice("下载失败或预设文件过大。")
                    return
                }
                var data = Data()
                for try await byte in bytes {
                    guard data.count < Self.byteLimit else { notice("预设文件过大。"); return }
                    data.append(byte)
                }
                install(data)
            } catch {
                notice("未能下载预设，请检查链接或网络。")
            }
        }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            install(try handle.read(upToCount: Self.byteLimit + 1) ?? Data())
        } catch {
            notice("未能读取预设文件。")
        }
    }

    private func install(_ data: Data) {
        guard data.count <= Self.byteLimit, let item = try? JSONDecoder().decode(YadaCommunityPreset.self, from: data),
              item.isValid, !item.id.hasPrefix("yada-") else {
            notice("文件不是有效的 YadaFlow 主题预设。")
            return
        }
        if let index = installed.firstIndex(where: { $0.id == item.id }) {
            installed[index] = item
        } else {
            guard installed.count < 32 else { notice("请先移除不用的预设。"); return }
            installed.append(item)
        }
        save()
        tableView.reloadData()
        notice("已导入「\(item.name)」。可在「已安装」中查看大图，未自动切换表盘。")
    }
}

@MainActor
private final class YadaCommunityArtworkController: UIViewController {
    private typealias Ink = ReceiverViewController.RideInk
    private let item: YadaCommunityPreset
    private let style: DashboardStyle
    private let index: Int
    private let dark: Bool
    private let applyAction: () -> Void

    init(item: YadaCommunityPreset, style: DashboardStyle, index: Int, dark: Bool, apply: @escaping () -> Void) {
        self.item = item
        self.style = style
        self.index = index
        self.dark = dark
        applyAction = apply
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { return nil }

    private func label(_ title: String, _ font: UIFont.TextStyle, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: font)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.numberOfLines = 0
        return label
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "表盘预览"
        view.backgroundColor = Ink.background
        let scroll = UIScrollView()
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        [scroll, stack].forEach { $0.translatesAutoresizingMaskIntoConstraints = false }
        view.addSubview(scroll)
        scroll.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        let width = stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            stack.centerXAnchor.constraint(equalTo: scroll.contentLayoutGuide.centerXAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 640), width,
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -20)
        ])
        let heading = label(item.name, .title2, color: Ink.ink)
        heading.accessibilityTraits.insert(.header)
        let dimensions = DashboardHomeArtwork.dimensions[index]
        let appearance = dark ? "夜间" : "日间"
        let fitting = item.sizes.contains(index)
        let subtitle = label("当前：\(dimensions) · \(appearance)", .subheadline, color: Ink.note)
        let artwork = UIImageView(image: DashboardHomeArtwork.image(style: style, index: index, dark: dark))
        artwork.contentMode = .scaleAspectFit
        artwork.backgroundColor = Ink.screen
        artwork.clipsToBounds = true
        artwork.layer.cornerRadius = 11
        artwork.heightAnchor.constraint(equalTo: artwork.widthAnchor, multiplier: 0.48).isActive = true
        artwork.accessibilityLabel = style.shortTitle + "表盘示意图，非实时数据"
        artwork.isAccessibilityElement = true
        let note = label(fitting ? "兼容当前尺寸 · 使用内置 \(style.shortTitle) 表盘" : "当前尺寸不兼容 · 下方不能应用",
                         .footnote, color: fitting ? Ink.green : Ink.note)
        let card = UIStackView(arrangedSubviews: [heading, subtitle, artwork, note])
        card.axis = .vertical
        card.spacing = 9
        card.isLayoutMarginsRelativeArrangement = true
        card.directionalLayoutMargins = .init(top: 14, leading: 12, bottom: 14, trailing: 12)
        card.backgroundColor = Ink.panel
        card.layer.cornerRadius = 19
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 0.75
        card.layer.borderColor = Ink.edge.resolvedColor(with: traitCollection).cgColor
        stack.addArrangedSubview(card)
        let info = UIStackView(arrangedSubviews: [
            label("表盘类型：\(style.shortTitle)", .subheadline, color: Ink.ink),
            label("支持尺寸：" + item.sizes.sorted().map { DashboardHomeArtwork.dimensions[$0] }.joined(separator: "、"),
                  .subheadline, color: Ink.note)
        ])
        info.axis = .vertical
        info.spacing = 8
        info.isLayoutMarginsRelativeArrangement = true
        info.directionalLayoutMargins = .init(top: 12, leading: 12, bottom: 12, trailing: 12)
        info.backgroundColor = Ink.panel
        info.layer.cornerRadius = 15
        info.layer.cornerCurve = .continuous
        stack.addArrangedSubview(info)

        let apply = UIButton(type: .system)
        var config = UIButton.Configuration.filled()
        config.title = "应用到当前仪表"
        config.image = UIImage(systemName: "checkmark")
        config.imagePadding = 7
        config.baseBackgroundColor = Ink.accent
        config.baseForegroundColor = dark ? UIColor.black : UIColor.white
        config.cornerStyle = .large
        apply.configuration = config
        apply.isEnabled = fitting
        apply.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        apply.addAction(UIAction { [weak self] _ in
            guard let self, self.item.sizes.contains(self.index) else { return }
            self.applyAction()
        }, for: .touchUpInside)
        stack.addArrangedSubview(apply)
        stack.addArrangedSubview(label("图片与首页一致，为示意画面。预览不会切换当前表盘。", .footnote, color: Ink.note))
    }
}
