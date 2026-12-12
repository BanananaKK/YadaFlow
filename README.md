<p align="center">
  <img src="docs/images/yadaflow-app-icon.png" width="112" height="112" alt="YadaFlow App 图标">
</p>

<h1 align="center">YadaFlow</h1>

<p align="center"><strong>雅迪仪表投屏与自定义骑行表盘 · iOS / Android</strong></p>

<p align="center">
  <a href="https://github.com/BanananaKK/YadaFlow/stargazers"><img alt="GitHub Stars" src="https://img.shields.io/github/stars/BanananaKK/YadaFlow?style=flat-square&amp;logo=github&amp;label=Stars&amp;color=F5A623"></a>
  <a href="https://github.com/BanananaKK/YadaFlow/releases/tag/YadaFlow_iOS_1.0.2"><img alt="iOS 16.0+" src="https://img.shields.io/badge/iOS-16.0%2B-147CE5?style=flat-square&amp;logo=apple"></a>
  <a href="https://github.com/BanananaKK/YadaFlow/releases/tag/YadaFlow_Android_1.0.3"><img alt="Android 8.0+" src="https://img.shields.io/badge/Android-8.0%2B-159A65?style=flat-square&amp;logo=android&amp;logoColor=white"></a>
  <a href="#bms"><img alt="蓝牙 BMS 只读" src="https://img.shields.io/badge/BMS-Read%20Only-0891B2?style=flat-square&amp;logo=bluetooth&amp;logoColor=white"></a>
  <a href="#credits"><img alt="AGPL-3.0-only" src="https://img.shields.io/badge/License-AGPL--3.0--only-6955C6?style=flat-square"></a>
</p>

<p align="center">
  <a href="https://github.com/BanananaKK/YadaFlow/releases/download/YadaFlow_iOS_1.0.2/YadaFlow-iOS-1.0.2.ipa"><img alt="下载 iOS 1.0.2 IPA" src="https://img.shields.io/badge/iOS%201.0.2-下载%20IPA-147CE5?style=for-the-badge&amp;logo=apple&amp;logoColor=white"></a>
  <a href="https://github.com/BanananaKK/YadaFlow/releases/download/YadaFlow_Android_1.0.3/YadaFlow-Android-1.0.3.apk"><img alt="下载 Android 1.0.3 APK" src="https://img.shields.io/badge/Android%201.0.3-下载%20APK-159A65?style=for-the-badge&amp;logo=android&amp;logoColor=white"></a>
</p>

<p align="center">
  <a href="https://github.com/BanananaKK/YadaFlow/releases">全部版本</a> ·
  <a href="#start">快速上手</a> ·
  <a href="#displays">仪表适配</a> ·
  <a href="#dashboard">骑行表盘</a> ·
  <a href="#bms">BMS 支持</a> ·
  <a href="#source">源码构建</a> ·
  <a href="#faq">常见问题</a> ·
  <a href="https://github.com/BanananaKK/YadaFlow/issues">反馈问题</a> ·
  <a href="#support">打赏作者</a>
</p>

<a id="start"></a>
## 快速上手

在雅迪仪表上打开投屏，用手机连接仪表热点。连接后，你可以把导航和音乐投到仪表上，也可以单独使用骑行表盘。

| 手机 | 安装包与更新说明 | 系统要求 |
| --- | --- | --- |
| iPhone | [iOS 1.0.2 · IPA](https://github.com/BanananaKK/YadaFlow/releases/tag/YadaFlow_iOS_1.0.2) | iOS 16.0 或更高版本，arm64 |
| Android | [Android 1.0.3 · APK](https://github.com/BanananaKK/YadaFlow/releases/tag/YadaFlow_Android_1.0.3) | Android 8.0 或更高版本 |

### iPhone

1. 下载 IPA，签名后侧载安装。首次打开时，允许访问本地网络。
2. 在 iPhone 的 Wi-Fi 设置里加入仪表热点，回到 YadaFlow 首页保存 Wi-Fi 预设。
3. 选择对应的仪表尺寸，启动本机 CarPlay。只想看车速和行程时，可以直接投送骑行表盘。

### Android

1. 安装 APK，在首页通过 WLAN 直连选择仪表，或使用手机已连接的仪表 Wi-Fi。
2. 用「动态测试图」检查画面边缘，按仪表尺寸调整显示区域。
3. 选择「本机 CarLife」或「M Power 骑行表盘」，点击开始投屏。投屏时选中另一张卡片，点击「立即切换」即可切换画面。

<a id="displays"></a>
## 仪表适配

| 仪表 | 画面尺寸 | 使用说明 |
| --- | --- | --- |
| 4.3 寸 | 480 × 272 | 测试档。iOS 受 CarPlay 最低高度限制，建议先用独立表盘 |
| 5 寸 | 800 × 384 | CarPlay 和 CarLife 均按原生可投区域排版 |
| 6 寸 | 960 × 384 | 测试档，可单独校准显示区域 |
| 7 寸星舰 | 1024 × 448 | 测试档，可单独校准显示区域 |

iOS 版曾在雅迪 T35 二代 Y-G（仪表固件 1.43）上验证投屏出画。不同车型和固件的可投区域可能不同，建议首次连接时先检查四角是否完整。

<a id="dashboard"></a>
## 骑行表盘

M Power 表盘可独立投屏。iPhone 支持日间和夜间模式，可以查看 GPS 车速、本次里程和骑行时长，使用 CarPlay 时也能切回原会话。Android 可在首页调整表盘风格、音乐权限和高德导航配置。

<a id="bms"></a>
## BMS 支持

蓝牙连接只读取设备提供的数据，不修改保护板参数。电量、电压、电流和功率等字段取决于设备型号和固件。

| 平台 | 公开版本的支持范围 |
| --- | --- |
| iOS 1.0.2 | 支持部分蓝牙 BMS，具体型号以 App 内可选协议为准 |
| Android 1.0.3 | 蚂蚁、嘉佰达、极空、彦阳保护板，以及蓝宝、陆行、电岭电量计的兼容型号 |

Android 连接入口为「骑行仪表盘 → 电池 BMS（只读）」。扫描后选择自己的保护板或电量计，收到有效数据后即可在表盘查看读数。

<a id="source"></a>
## 源码构建

[iOS 1.0.2 · Build 37 源码](ios/) 提供 Xcode 工程、测试与许可文件。请在 `ios/` 目录下按[构建说明](ios/SOURCE-BUILD.md)操作。源码不含 MFi 配件认证身份和 Apple 签名材料。

<a id="faq"></a>
## 常见问题

<details>
<summary><strong>手机没有 CarLife，还能使用骑行表盘吗？</strong></summary>

可以。Android 的本机 CarLife 依赖手机自带的兼容车联组件，例如 OPPO Car+。独立骑行表盘不需要启动 CarLife。

</details>

<details>
<summary><strong>仪表断电后无法自动重连怎么办？</strong></summary>

先确认仪表已重新开启投屏，手机已连回仪表热点，再回到 YadaFlow 首页启动投屏。完全断电后的自动重连表现会随车型和固件变化。

</details>

<details>
<summary><strong>黑屏、画面被裁切或电量不显示，怎么反馈？</strong></summary>

请在 [GitHub Issues](https://github.com/BanananaKK/YadaFlow/issues) 提供手机型号、系统版本、YadaFlow 版本、仪表尺寸、固件版本和复现步骤。涉及电池读数时，请一并注明保护板或电量计型号。

</details>

<a id="credits"></a>
## 项目来源

YadaFlow 基于 [CarWithin](https://github.com/xmz28/CarWithin)，CarWithin 基于 tds-car-kit。项目保留上游署名和 AGPL-3.0-only 许可，第三方组件沿用各自的许可。YadaFlow 独立维护，与雅迪、Apple 无官方关联。

<a id="support"></a>
## 打赏作者

如果 YadaFlow 对你有帮助，欢迎点个 Star、反馈使用体验，或自愿打赏支持后续开发与仪表适配。

| 支付宝 | 微信 |
| :---: | :---: |
| <img src="docs/support/yadea-tip-alipay.jpg" alt="支付宝收款码" width="156"> | <img src="docs/support/yadea-tip-wechat.jpg" alt="微信收款码" width="156"> |
| [打开支付宝链接](https://qr.alipay.com/fkx154025up47jvwdhfaoc7) | [查看微信收款码大图](docs/support/yadea-tip-wechat.jpg) |

打赏完全自愿，不影响下载、使用与更新。
