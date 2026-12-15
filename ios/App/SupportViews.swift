import Photos
import UIKit

final class YadeaTipViewController: UITableViewController {
    private static let alipayURL = URL(string: "https://qr.alipay.com/fkx154025up47jvwdhfaoc7")!
    private static let wechatImageName = "yadea-tip-wechat.jpg"
    private static let alipayImageName = "yadea-tip-alipay.jpg"

    private var savingQRCode = false

    init() {
        super.init(style: .insetGrouped)
        title = "请喝咖啡"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 220
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 1 }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.selectionStyle = .none
        if indexPath.section == 0 {
            var content = cell.defaultContentConfiguration()
            content.text = "感谢支持 YadaFlow"
            content.textProperties.font = .preferredFont(forTextStyle: .headline)
            content.textProperties.numberOfLines = 0
            content.secondaryText = "支持完全自愿，点击收款码可放大查看或保存。"
            content.secondaryTextProperties.numberOfLines = 0
            cell.contentConfiguration = content
            return cell
        }

        let cards = UIStackView(arrangedSubviews: [paymentCard(wechat: true), paymentCard(wechat: false)])
        cards.axis = .horizontal
        cards.spacing = 12
        cards.distribution = .fillEqually
        cards.translatesAutoresizingMaskIntoConstraints = false
        cell.backgroundColor = .clear
        cell.contentView.addSubview(cards)
        NSLayoutConstraint.activate([
            cards.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor),
            cards.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor),
            cards.topAnchor.constraint(equalTo: cell.contentView.topAnchor),
            cards.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor)
        ])
        return cell
    }

    private func paymentCard(wechat: Bool) -> UIView {
        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous

        let color: UIColor = wechat ? .systemGreen : .systemBlue
        let titleLabel = UILabel()
        titleLabel.text = wechat ? "微信收款码" : "支付宝收款码"
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        let imageName = wechat ? Self.wechatImageName : Self.alipayImageName
        let imageView = UIImageView(image: UIImage(named: imageName))
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = .white
        imageView.layer.cornerRadius = 12
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor).isActive = true
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = titleLabel.text
        imageView.isUserInteractionEnabled = true
        imageView.tag = wechat ? 1 : 0
        imageView.accessibilityTraits.insert(.button)
        imageView.accessibilityHint = "轻点放大查看或分享收款码"
        imageView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tappedQRCode(_:))))

        var configuration = UIButton.Configuration.tinted()
        configuration.title = wechat ? "保存收款码" : "打开支付宝"
        configuration.image = UIImage(systemName: wechat ? "arrow.down.to.line" : "arrow.up.right")
        configuration.imagePadding = 5
        configuration.baseForegroundColor = color
        configuration.baseBackgroundColor = color
        configuration.cornerStyle = .capsule
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var result = incoming
            result.font = UIFont.preferredFont(forTextStyle: .subheadline)
            return result
        }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            if wechat {
                self?.saveQRCode(named: Self.wechatImageName)
            } else {
                self?.openAlipay()
            }
        })
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        let stack = UIStackView(arrangedSubviews: [titleLabel, imageView, button])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])
        return card
    }

    @objc private func tappedQRCode(_ gesture: UITapGestureRecognizer) {
        let isWechat = gesture.view?.tag == 1
        let titleText = isWechat ? "微信收款码" : "支付宝收款码"
        let imageName = isWechat ? Self.wechatImageName : Self.alipayImageName
        guard let image = UIImage(named: imageName) else {
            showNotice("未找到收款码", "收款码图片未随此构建提供。")
            return
        }
        let page = UIViewController()
        page.title = titleText
        page.view.backgroundColor = .systemBackground
        let preview = UIImageView(image: image)
        preview.contentMode = .scaleAspectFit
        preview.accessibilityLabel = titleText
        preview.isAccessibilityElement = true
        preview.translatesAutoresizingMaskIntoConstraints = false
        page.view.addSubview(preview)
        let margins = page.view.layoutMarginsGuide
        let safeArea = page.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            preview.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            preview.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            preview.topAnchor.constraint(equalTo: safeArea.topAnchor),
            preview.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor)
        ])
        let share = UIAction { [weak page] _ in
            guard let page else { return }
            let sheet = UIActivityViewController(activityItems: [image], applicationActivities: nil)
            sheet.popoverPresentationController?.barButtonItem = page.navigationItem.rightBarButtonItem
            page.present(sheet, animated: true)
        }
        page.navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .action, primaryAction: share)
        navigationController?.pushViewController(page, animated: true)
    }

    private func openAlipay() {
        UIApplication.shared.open(Self.alipayURL) { [weak self] opened in
            guard !opened else { return }
            DispatchQueue.main.async {
                self?.showNotice("未能打开支付宝", "请稍后重试，也可以点击支付宝收款码放大或保存后扫码。")
            }
        }
    }

    private func saveQRCode(named imageName: String) {
        guard !savingQRCode, let image = UIImage(named: imageName) else { return }
        savingQRCode = true
        let finish: (String, String) -> Void = { [weak self] title, message in
            DispatchQueue.main.async {
                self?.savingQRCode = false
                self?.showNotice(title, message)
            }
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                finish("无法保存到相册", "请在系统设置中允许访问照片，或点击二维码图片通过右上角按钮保存。")
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }) { saved, error in
                if saved {
                    finish("已保存到相册", "打开微信扫一扫，从相册选取即可。")
                } else {
                    finish("保存失败", error?.localizedDescription ?? "请稍后重试。")
                }
            }
        }
    }

    private func showNotice(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}
