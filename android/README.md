# YadaFlow Android 1.0.4

本目录对应 Android 1.0.4（versionCode 17），包含 CarLife、M Power、领航、F1 骑行表盘及第三方蓝牙 BMS 读取功能。

## 本地构建

1. 安装 JDK 21 和 Android SDK Platform 37，设置 `JAVA_HOME`、`ANDROID_HOME`，或在 Android Studio 里打开本目录并指定 SDK。
2. 在本目录使用仓库附带的 Gradle Wrapper。首次构建需联网下载依赖。
3. 运行单元测试并编译调试版。Windows 使用以下命令。

```powershell
.\gradlew.bat :app:testDebugUnitTest :app:assembleDebug
```

macOS 或 Linux 使用 `./gradlew :app:testDebugUnitTest :app:assembleDebug`。调试包输出到 `app/build/outputs/apk/debug/`。本地签名与公开安装包可能不同，源码不包含发布签名密钥。

## 许可

参见 [LICENSE](LICENSE)、[第三方声明](THIRD_PARTY_NOTICES.md) 和[随应用分发的许可文件](app/src/main/assets/licenses/)。
