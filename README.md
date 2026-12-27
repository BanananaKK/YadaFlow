<p align="center">
  <img src="docs/images/yadaflow-app-icon.png" width="112" height="112" alt="YadaFlow App 图标">
</p>

<h1 align="center">YadaFlow</h1>

<p align="center"><strong>仪表投屏与自定义骑行表盘 · iOS / Android</strong></p>

<p align="center">
  <a href="https://github.com/BanananaKK/YadaFlow/stargazers"><img alt="GitHub Stars" src="https://img.shields.io/github/stars/BanananaKK/YadaFlow?style=flat-square&amp;logo=github&amp;label=Stars&amp;color=F5A623"></a>
  <a href="https://github.com/BanananaKK/YadaFlow/releases/tag/YadaFlow_iOS_1.0.5"><img alt="iOS 16.0+" src="https://img.shields.io/badge/iOS-16.0%2B-147CE5?style=flat-square&amp;logo=apple"></a>
  <a href="https://github.com/BanananaKK/YadaFlow/releases/tag/YadaFlow_Android_1.0.5"><img alt="Android 8.0+" src="https://img.shields.io/badge/Android-8.0%2B-159A65?style=flat-square&amp;logo=android&amp;logoColor=white"></a>
  <a href="#bms"><img alt="蓝牙 BMS 只读" src="https://img.shields.io/badge/BMS-Read%20Only-0891B2?style=flat-square&amp;logo=bluetooth&amp;logoColor=white"></a>
  <a href="#credits"><img alt="AGPL-3.0-only" src="https://img.shields.io/badge/License-AGPL--3.0--only-6955C6?style=flat-square"></a>
</p>

<p align="center">
  <a href="https://pan.quark.cn/s/af74b12557d2"><img src="https://img.shields.io/badge/夸克网盘-下载-FF6B00?style=for-the-badge" alt="夸克网盘下载"></a>
  <a href="https://pan.baidu.com/s/14yMZzeS1cn-NLVWo1uepGw?pwd=1J58"><img src="https://img.shields.io/badge/百度网盘-1J58-2864F0?style=for-the-badge" alt="百度网盘下载，提取码 1J58"></a>
  <a href="https://github.com/BanananaKK/YadaFlow/releases"><img src="https://img.shields.io/badge/GitHub-历史版本-181717?style=for-the-badge&amp;logo=github" alt="GitHub 全部版本"></a>
</p>

<p align="center">百度网盘提取码 <code>1J58</code> · 网盘内按手机系统选择安装包</p>

<!-- downloads:start -->

| 平台 | 最新版本与更新说明 | GitHub 下载 | 系统要求 |
| --- | --- | --- | --- |
| iOS | [1.0.5](https://github.com/BanananaKK/YadaFlow/releases/tag/YadaFlow_iOS_1.0.5) | [下载 IPA](https://github.com/BanananaKK/YadaFlow/releases/download/YadaFlow_iOS_1.0.5/YadaFlow-iOS-1.0.5.ipa) | iOS 16.0+ · arm64 |
| Android | [1.0.5](https://github.com/BanananaKK/YadaFlow/releases/tag/YadaFlow_Android_1.0.5) | [下载 APK](https://github.com/BanananaKK/YadaFlow/releases/download/YadaFlow_Android_1.0.5/YadaFlow-Android-1.0.5.apk) | Android 8.0+ |

<!-- downloads:end -->

<p align="center">
  <a href="#start">快速上手</a> ·
  <a href="#displays">仪表适配</a> ·
  <a href="#dashboard">骑行表盘预览</a> ·
  <a href="#amap">高德骑行导航</a> ·
  <a href="#bms">BMS 支持</a> ·
  <a href="#source">源码构建</a> ·
  <a href="#faq">常见问题</a> ·
  <a href="https://github.com/BanananaKK/YadaFlow/issues">反馈问题</a> ·
  <a href="#credits">致谢</a> ·
  <a href="#support">请喝咖啡</a>
</p>

<a id="start"></a>
## 快速上手

先在雅迪仪表上开启投屏，再按手机系统完成连接。只想看车速和行程时，可以直接使用骑行表盘。

### iPhone

1. 下载 IPA，签名后侧载安装。首次打开时，允许访问本地网络。
2. 在 iPhone 的 Wi-Fi 设置里加入仪表热点，回到 YadaFlow 首页保存 Wi-Fi 预设。
3. 选择对应的仪表尺寸，启动本机 CarPlay。只想看车速和行程时，可以直接投送骑行表盘。

### Android

1. 安装 APK，在首页通过 WLAN 直连选择仪表，或使用手机已连接的仪表 Wi-Fi。
2. 用「动态测试图」检查画面边缘，按仪表尺寸调整显示区域。
3. 选择「本机 CarLife」或「骑行表盘」，点击开始投屏。投屏时选中另一张卡片，点击「立即切换」即可切换画面。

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
## 骑行表盘预览

iOS 和 Android 都可以独立投送骑行表盘，使用手机 GPS 显示速度。

以下为 iOS 版内置预览图，默认展示 5 寸布局。点击图片可查看大图。

### M Power

查看车速、本次里程和骑行时长。

| 日间 | 夜间 |
| :---: | :---: |
| ![M Power 5 寸日间预览](ios/App/HomeDashboards/mp5day.webp) | ![M Power 5 寸夜间预览](ios/App/HomeDashboards/mp5night.webp) |

<details>
<summary>查看 M Power 的 4.3 寸、6 寸和 7 寸预览</summary>

**4.3 寸**

| 日间 | 夜间 |
| :---: | :---: |
| ![M Power 4.3 寸日间预览](ios/App/HomeDashboards/mp43day.webp) | ![M Power 4.3 寸夜间预览](ios/App/HomeDashboards/mp43night.webp) |

**6 寸**

| 日间 | 夜间 |
| :---: | :---: |
| ![M Power 6 寸日间预览](ios/App/HomeDashboards/mp6day.webp) | ![M Power 6 寸夜间预览](ios/App/HomeDashboards/mp6night.webp) |

**7 寸**

| 日间 | 夜间 |
| :---: | :---: |
| ![M Power 7 寸日间预览](ios/App/HomeDashboards/mp7day.webp) | ![M Power 7 寸夜间预览](ios/App/HomeDashboards/mp7night.webp) |

</details>

### 领航

骑行时同屏查看车速、导航路线和转向提示，支持 3D 导航。

| 日间 | 夜间 |
| :---: | :---: |
| ![领航 5 寸日间预览](ios/App/HomeDashboards/nav5day.webp) | ![领航 5 寸夜间预览](ios/App/HomeDashboards/nav5night.webp) |

<details>
<summary>查看 领航 的 4.3 寸、6 寸和 7 寸预览</summary>

**4.3 寸**

| 日间 | 夜间 |
| :---: | :---: |
| ![领航 4.3 寸日间预览](ios/App/HomeDashboards/nav43day.webp) | ![领航 4.3 寸夜间预览](ios/App/HomeDashboards/nav43night.webp) |

**6 寸**

| 日间 | 夜间 |
| :---: | :---: |
| ![领航 6 寸日间预览](ios/App/HomeDashboards/nav6day.webp) | ![领航 6 寸夜间预览](ios/App/HomeDashboards/nav6night.webp) |

**7 寸**

| 日间 | 夜间 |
| :---: | :---: |
| ![领航 7 寸日间预览](ios/App/HomeDashboards/nav7day.webp) | ![领航 7 寸夜间预览](ios/App/HomeDashboards/nav7night.webp) |

</details>

### F1

赛车风格仪表，支持动态灯效和加速成绩记录。

| 日间 | 夜间 |
| :---: | :---: |
| ![F1 5 寸日间预览](ios/App/HomeDashboards/f15day.webp) | ![F1 5 寸夜间预览](ios/App/HomeDashboards/f15night.webp) |

<details>
<summary>查看 F1 的 4.3 寸、6 寸和 7 寸预览</summary>

**4.3 寸**

| 日间 | 夜间 |
| :---: | :---: |
| ![F1 4.3 寸日间预览](ios/App/HomeDashboards/f143day.webp) | ![F1 4.3 寸夜间预览](ios/App/HomeDashboards/f143night.webp) |

**6 寸**

| 日间 | 夜间 |
| :---: | :---: |
| ![F1 6 寸日间预览](ios/App/HomeDashboards/f16day.webp) | ![F1 6 寸夜间预览](ios/App/HomeDashboards/f16night.webp) |

**7 寸**

| 日间 | 夜间 |
| :---: | :---: |
| ![F1 7 寸日间预览](ios/App/HomeDashboards/f17day.webp) | ![F1 7 寸夜间预览](ios/App/HomeDashboards/f17night.webp) |

</details>

iPhone 使用 Apple 地图底图时，锁屏后会切到 3D 导航。使用 CarPlay 时也可以从骑行表盘切回原会话。

<a id="amap"></a>
## 高德骑行导航

只用 CarPlay、CarLife 或查看骑行数据，可以跳过这一步。要在 YadaFlow 表盘里搜索地点、规划电动自行车路线，请先准备一个高德 **Web 服务 Key**。

1. 登录[高德开放平台控制台](https://console.amap.com/)，按页面提示完成账号认证。在「应用管理 → 我的应用」里新建应用，名称可以填 YadaFlow。
2. 在应用下添加 Key，服务平台选择 **Web 服务**。即便用的是手机，也请避开 iOS SDK、Android SDK 和 Web 端 JS API 这几个选项。创建后复制 Key 一栏的 32 位字符。[查看高德申请指南](https://lbs.amap.com/api/webservice/create-project-and-key)
3. 在手机上按下表保存 Key，允许定位并保持联网。搜索一个附近的地点，点选正确的地址，确认表盘能显示路线和转向提示。

| 手机 | 在哪里填写 | 以后如何更换 |
| --- | --- | --- |
| iPhone | 打开骑行表盘，点「高德骑行导航」，粘贴 Key 后点「保存」 | 再次进入导航，点「更换高德 Key」 |
| Android | 在首页点「高德 Key」，粘贴后点「保存 Key」 | 回到同一面板，可覆盖或删除已保存的 Key |

> **已保存却搜不到地点？** 先确认 Key 的平台类型，再检查连接仪表 Wi-Fi 后手机是否仍能访问互联网。搜索与路线规划会向高德发送相关位置或目的地信息。反馈问题时请遮住 Key 和个人地址。

<a id="bms"></a>
## BMS 支持

蓝牙连接只读取设备提供的数据，不修改保护板参数。电量、电压、电流和功率等字段取决于设备型号和固件。

| 平台 | 公开版本的支持范围 |
| --- | --- |
| iOS | 支持部分蓝牙 BMS，具体型号以 App 内可选协议为准 |
| Android | 蚂蚁、嘉佰达、极空、彦阳保护板，以及蓝宝、陆行、电岭电量计的兼容型号 |

Android 连接入口为「骑行仪表盘 → 电池 BMS（只读）」。扫描后选择自己的保护板或电量计，收到有效数据后即可在表盘查看读数。

<a id="source"></a>
## 源码构建

[iOS 公开源码](ios/) 提供 Xcode 工程、测试与许可文件。请在 `ios/` 目录下按[构建说明](ios/SOURCE-BUILD.md)操作。源码不含 MFi 配件认证身份和 Apple 签名材料。

[Android 公开源码](android/) 包含原生仪表投屏、独立表盘与第三方 BMS 只读功能，不包含雅迪原车蓝牙遥测。构建环境和命令见 [Android 构建说明](android/README.md)。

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
## 致谢与参考项目

YadaFlow 基于 [CarWithin](https://github.com/xmz28/CarWithin)，CarWithin 基于 tds-car-kit。项目保留上游署名和 AGPL-3.0-only 许可，第三方组件沿用各自的许可。YadaFlow 独立维护，与雅迪、Apple 无官方关联。

感谢以下项目的作者和维护者。两端的具体引用、改动与许可见 [iOS 第三方声明](ios/THIRD_PARTY_NOTICES.txt) 和 [Android 第三方声明](android/THIRD_PARTY_NOTICES.md)。

| 项目 | YadaFlow 用到的部分 |
| --- | --- |
| [xmz28/CarWithin](https://github.com/xmz28/CarWithin) | 双端投屏工程基础、手机车联组件识别和部分电池数据适配 |
| [xmz28/ninebot_pro](https://github.com/xmz28/ninebot_pro) | 仪表连接、视频传输与相关测试 |
| [CarNine](https://github.com/xiaolu5hao/CarNine-Ninebot) · [OpenXPlay-Stream](https://github.com/OpenXPlay/OpenXPlay-Stream) | Android CarLife 会话与软件解码、iOS CarLife 输出和中继协议 |
| [PlayPort](https://github.com/youcci/playport) · [DiPlay](https://github.com/shihabal3amri/DiPlay) · [xcertplay](https://github.com/shilapi/xcertplay) | iOS 配对、音视频传输及控制消息的实现参考 |
| [skywind3000/kcp](https://github.com/skywind3000/kcp) · [attaswift/BigInt](https://github.com/attaswift/BigInt) | 可靠传输与大整数运算 |
| [lswlc33/maibms](https://github.com/lswlc33/maibms) · [彦阳协议讨论](https://github.com/xmz28/CarWithin/issues/67) | 保护板与电量计的只读协议、字段解析及测试样例 |
| [NinebotEnhance](https://github.com/wx9614-cell/NinebotEnhance) · [micro-ecc](https://github.com/kmackay/micro-ecc) · [Bouncy Castle](https://www.bouncycastle.org/) | 电岭电量计协议适配和相关加密运算 |

也感谢提供仪表尺寸、固件版本、连接日志和实车反馈的车友。不同车型的画面裁切和连接问题，离不开这些具体的测试记录。

<a id="disclaimer"></a>
开源许可与免责声明
- 开源许可：YadaFlow 的原创代码遵循 AGPL-3.0-only 开源许可。复制、修改、分发或通过网络提供修改版本时，应遵守适用的开源许可义务，包括保留版权、署名、许可声明及按许可要求提供相应源码。第三方代码与素材遵循各自许可。
- 品牌与二次分发：开源代码不意味着授予 YadaFlow 名称、标志及应用图标的商标或品牌使用权。修改版与第三方重打包版本应明确标注为非官方衍生版本，避免使用足以造成混淆的名称、图标和宣传表述。本项目的公开更新以本仓库及 README 所列发布渠道为准。
- 第三方知识产权：雅迪、Apple、CarPlay、CarLife 及各仪表主题参考的品牌、商标、标识和第三方素材，其相关权利归各自权利人所有。YadaFlow 为独立开源项目，与上述品牌无官方合作、授权或背书关系；项目开源许可不自动转授第三方商标、角色或美术素材的权利。
- 骑行安全：YadaFlow 仅用于辅助显示与投屏，不替代原车仪表、安全提示或驾驶判断。车速、电量、里程及其他行车信息可能受到定位、蓝牙、设备兼容性和网络状况影响，请以原车仪表及实际道路情况为准。骑行中请遵守交通法规，不操作手机。
- 兼容性与责任：软件按原样提供，不保证适配所有车型、固件、系统和第三方设备。使用前请确认设备兼容性，并在停车状态下完成连接、校准和测试。免责声明与责任限制依适用法律及 AGPL-3.0 第 15、16 条执行，不影响法律规定不得排除的权利与责任。
<a id="support"></a>

<a id="support"></a>
## 请喝咖啡

如果 YadaFlow 让你的骑行更方便，欢迎给项目点个 Star，或者请我喝杯咖啡。感谢你支持后续开发与实车适配。

| 支付宝 | 微信 |
| :---: | :---: |
| <img src="docs/support/yadea-tip-alipay.jpg" alt="支付宝收款码" width="156"> | <img src="docs/support/yadea-tip-wechat.jpg" alt="微信收款码" width="156"> |
| [打开支付宝链接](https://qr.alipay.com/fkx154025up47jvwdhfaoc7) | [查看微信收款码大图](docs/support/yadea-tip-wechat.jpg) |

支持完全自愿，不影响下载、使用与更新。
