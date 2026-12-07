# YadaFlow

YadaFlow 是一款面向雅迪五寸 TFT 仪表的投屏应用。iPhone 可将 CarPlay 的导航和媒体界面投到仪表，Android 手机可投送本机 CarLife 画面。两端都可以单独投送骑行表盘。

## 下载

| 平台 | 发布页 | 安装要求 |
| --- | --- | --- |
| iPhone | [iOS 1.0.1 · IPA](https://github.com/BanananaKK/YadaFlow/releases/tag/YadaFlow_iOS_1.0.1) | iOS 16.0 或更高版本，arm64 |
| Android（正式版） | [Android 1.0.2 · APK](https://github.com/BanananaKK/YadaFlow/releases/tag/YadaFlow_Android_1.0.2) | Android 8.0 或更高版本（5 寸） |
| Android（测试版） | [Android 1.0.2-测试版 · APK](https://github.com/BanananaKK/YadaFlow/releases/tag/YadaFlow_Android_1.0.2-beta) | Android 8.0 或更高版本（新增 6 寸 / 7 寸星舰适配测试） |

在对应发布页的 **Assets** 区域下载安装包。

## iPhone 使用方法

1. 下载 IPA，使用适合你手机的侧载方式安装。
2. 让仪表进入投屏模式，在 iPhone 的 Wi-Fi 设置中加入仪表热点。
3. 打开 YadaFlow，选择「雅迪 5 寸」输出，首次连接时手动启动 CarPlay。

iOS 版支持日间和夜间骑行表盘，可显示车速、里程和骑行时长。你也可以在 App 内调整投屏画面的缩放和上下位置。

## Android 使用方法

1. 下载并安装 APK。
2. 让仪表进入投屏模式，在手机的 Wi-Fi 设置中加入仪表热点。
3. 打开 YadaFlow，用「动态测试图」确认仪表出画，再启动「本机 CarLife」或投送骑行表盘。

本机 CarLife 需要手机自带兼容的车联组件，例如 OPPO Car+。

## 兼容性与反馈

iOS 版曾在雅迪 T35 二代 Y-G（仪表固件 1.43）上验证投屏出画。仪表完全断电后的自动重连表现会随车型和固件而变化。Android 的 CarLife 兼容性取决于手机和系统的车联组件。

如果遇到连不上、黑屏或其他适配问题，欢迎在 [GitHub Issues](https://github.com/BanananaKK/YadaFlow/issues) 反馈。请附上手机型号、系统版本、YadaFlow 版本、仪表型号和问题复现步骤。有仪表固件版本也可以一并附上。

## 项目来源

YadaFlow 基于 [CarWithin](https://github.com/xmz28/CarWithin)，CarWithin 基于 tds-car-kit。项目保留上游署名和 AGPL-3.0-only 许可，第三方组件沿用各自的许可。YadaFlow 独立维护，与雅迪、Apple 无官方关联。

## 打赏作者

如果 YadaFlow 对你有帮助，欢迎点个 Star、反馈使用体验，或自愿打赏支持后续开发与仪表适配。

| 支付宝 | 微信 |
| :---: | :---: |
| <img src="docs/support/yadea-tip-alipay.jpg" alt="支付宝收款码" width="156"> | <img src="docs/support/yadea-tip-wechat.jpg" alt="微信收款码" width="156"> |
| [打开支付宝链接](https://qr.alipay.com/fkx154025up47jvwdhfaoc7) | [查看微信收款码大图](docs/support/yadea-tip-wechat.jpg) |

打赏完全自愿，不影响下载、使用与更新。
