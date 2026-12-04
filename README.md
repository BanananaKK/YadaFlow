# YadaFlow

YadaFlow 为雅迪五寸 TFT 仪表提供 iPhone CarPlay 投屏和骑行表盘。你可以在仪表上看导航和媒体界面，也可以切换到骑行表盘查看车速、里程和骑行时长。

## 功能

- 将 iPhone 上的 CarPlay 导航和媒体界面投到雅迪仪表。
- 切换深色或浅色骑行表盘，查看车速、本次里程和骑行时长。
- 调整投屏画面的缩放和上下位置。受支持的车把按键可在 App 中设置。

## 安装与连接

1. 在 [Releases](https://github.com/BanananaKK/YadaFlow/releases) 查看版本说明。选择兼容的 IPA，使用自己的 iOS 侧载方式签名安装。
2. 让 iPhone 加入仪表的 Wi-Fi，在 App 中选择「雅迪 5 寸」输出。
3. 首次连接时手动启动 CarPlay，确认仪表能出画。

最低安装目标为 iOS 16.0（arm64）。本机 CarPlay 需要兼容的 MFi 配件认证身份，具体使用条件以发布说明为准。

## 兼容性

项目曾在雅迪 T35 二代 Y-G（仪表固件 1.43）上验证投屏出画。完全断电或蓝牙与 Wi-Fi 都断开后的自动恢复，仍需按车型和固件实测。

## 项目来源

YadaFlow 基于 [CarWithin](https://github.com/xmz28/CarWithin)，后者基于 tds-car-kit。YadaFlow 的雅迪适配是独立维护的项目，与 Apple 或雅迪无官方关联。软件保留上游署名及 AGPL-3.0-only 许可。

## 打赏作者

如果 YadaFlow 对你的骑行投屏体验有帮助，欢迎自愿打赏支持后续的开发、测试与仪表适配。

| 支付宝收款码 | 微信收款码 |
| :---: | :---: |
| <img src="docs/support/yadea-tip-alipay.jpg" alt="支付宝收款码" width="156"> | <img src="docs/support/yadea-tip-wechat.jpg" alt="微信收款码" width="156"> |
| [打开支付宝链接](https://qr.alipay.com/fkx154025up47jvwdhfaoc7) | [查看微信收款码大图](docs/support/yadea-tip-wechat.jpg) |

打赏完全自愿，不影响下载、使用与更新。点个 Star 或提交反馈也都是对作者的支持。
