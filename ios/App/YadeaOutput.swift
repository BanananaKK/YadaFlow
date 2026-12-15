import CoreImage
import CoreText
import Darwin
import Foundation
import ImageIO

/// 铺满全屏的取景参数。
///
/// 仪表回报的可投区比整块面板矮（800×384 vs 800×480），按「等比铺满 + 居中裁切」送整高，
/// 再用这两个值微调：缩放决定画面放多大，偏移决定裁掉的上边多还是下边多。
struct YadeaFraming: Equatable {
    /// 100 = 刚好铺满目标框；< 100 画面缩小（四周留黑）；> 100 further 放大（裁掉更多）。
    var scalePercent: Int = 100
    /// -100 贴顶、0 居中、100 贴底。
    var verticalPercent: Int = 0

    static let scaleRange = 60...150
    static let verticalRange = -100...100

    var scaleFactor: CGFloat { CGFloat(scalePercent) / 100 }
    /// 0…1：0 保留顶部（裁底部），0.5 上下均分，1 保留底部（裁顶部）。
    var bias: CGFloat { CGFloat(verticalPercent + 100) / 200 }
}

/// 雅迪仪表投屏输出模块。
///
/// 与九号/台铃/极核不同，雅迪走的是「TCP 8888 控制通道 + UDP 8889 图片通道」，
/// 画面为 JPEG 图片（按 1434 字节分片），而非 H.264 视频流。协议细节见 `YadeaProtocol`。
///
/// 流程（对应 YuRong 的 MirrorEngine + FrameSender）：
/// 1. 连接仪表 TCP 8888，发送 HEARTBEAT + NAV_START；
/// 2. 等待 0x20 响应，解析仪表显示配置；未回报时使用所选尺寸及默认帧率；
/// 3. 每秒发送心跳，同时按帧率取 CarPlay 画面 → JPEG 编码 → 分片走 UDP 8889；
/// 4. 结束发送 NAV_END。
final class YadeaOutput {
    private let queue = DispatchQueue(label: "CarWithin.yadea", qos: .userInitiated)
    private var session: Session?

    deinit { stop() }

    func start(localAddress: String, targetAddress: String, keyMap: YadeaKeyMap,
               profile: YadeaInstrumentProfile,
               displayArea: YadeaDisplayArea,
               framing: YadeaFraming = YadeaFraming(),
               onState: @escaping (String) -> Void, onReady: @escaping () -> Void,
               onDisplayConfig: @escaping (NavDisplayConfig) -> Void,
               onConnectionLost: @escaping () -> Void, onLog: @escaping (String) -> Void,
               onKey: @escaping (YadeaKeyAction) -> Void, requestKeyframe: @escaping () -> Void) {
        stop()
        let next = Session(queue: queue, keyMap: keyMap, profile: profile, displayArea: displayArea, framing: framing,
                           onState: onState, onReady: onReady, onConnectionLost: onConnectionLost,
                           onDisplayConfig: onDisplayConfig, onLog: onLog, onKey: onKey, requestKeyframe: requestKeyframe)
        session = next
        queue.async { next.start(localAddress, targetAddress) }
    }

    /// 设置页拖动滑块时实时生效，不必重连。
    func updateFraming(_ framing: YadeaFraming) {
        session?.updateFraming(framing)
    }

    func displayDashboardFrame(_ image: CGImage?, nativeLayout: Bool, validUntil: Date?) {
        guard let session else { return }
        queue.async {
            session.setDashboardFrame(image.map { CIImage(cgImage: $0) }, nativeLayout: nativeLayout, validUntil: validUntil)
        }
    }

    func setCalibrationEnabled(_ enabled: Bool) {
        guard let session else { return }
        queue.async { session.setCalibrationEnabled(enabled) }
    }

    func setDisplayArea(_ area: YadeaDisplayArea) {
        guard let session else { return }
        queue.async { session.setDisplayArea(area) }
    }

    func append(_ data: Data, codec: VideoCodec, keyframe: Bool) {
        guard codec == .h264 else { return }
        session?.append(data, keyframe: keyframe)
    }

    func stop() {
        guard let previous = session else { return }
        session = nil
        previous.cancel()
        queue.async { previous.close() }
    }

    func afterPendingWork(_ completion: @escaping () -> Void) {
        queue.async { DispatchQueue.main.async { completion() } }
    }

    private final class Session: @unchecked Sendable {
        let queue: DispatchQueue
        let keyMap: YadeaKeyMap
        let profile: YadeaInstrumentProfile
        /// 只在 `queue` 上读写。
        private var framing: YadeaFraming
        let onState: (String) -> Void
        let onReady: () -> Void
        let onDisplayConfig: (NavDisplayConfig) -> Void
        let onConnectionLost: () -> Void
        let onLog: (String) -> Void
        let onKey: (YadeaKeyAction) -> Void
        let requestKeyframe: () -> Void
        private let lock = NSLock()
        private var cancelled = false
        private var acceptingFrames = true
        private var queued = 0
        private var skipping = false
        private var decoded: CVPixelBuffer?
        private var decodeError: Error?

        private var timer: DispatchSourceTimer?
        private var tcp: YadeaTCPSocket?
        private var udp: NinebotUDPSocket?
        private var rxBuffer: [UInt8] = []
        private var localAddress = ""
        private var targetAddress = ""
        private var reconnectDeadline: TimeInterval?
        private var reopenedImageChannel = false
        private var reportedReady = false
        /// 缓冲里拼不出帧、又一直等不到新字节时的连续等待次数（超过就按垃圾字节处理）。
        private var stallWaits = 0
        private var lastWaitSize = 0

        private var decoder: TailingH264Decoder?
        private var parameters = VideoParameterSets(codec: .h264)
        private var waitingForIDR = true
        private var latest: CIImage?
        private var dashboardFrame: CIImage?
        private var dashboardDeadline: Date?
        private var lastLoggedDeadline: Date?
        private var lastFrameLogAt: TimeInterval = 0
        private var nativeDashboardLayout = false
        private var showsCalibration = false
        private var calibrationFrame = 0
        private var displayArea: YadeaDisplayArea

        func setCalibrationEnabled(_ enabled: Bool) {
            showsCalibration = enabled
            calibrationFrame = 0
            fresh = true
        }

        func setDisplayArea(_ area: YadeaDisplayArea) {
            displayArea = area.bounded(for: profile)
            fresh = true
        }

        func setDashboardFrame(_ image: CIImage?, nativeLayout: Bool, validUntil: Date?) {
            guard lock.withLock({ !cancelled && acceptingFrames }) else { return }
            dashboardDeadline = image == nil ? nil : validUntil
            nativeDashboardLayout = nativeLayout
            dashboardFrame = image
            fresh = true
        }

        func updateFrame(_ image: CIImage) {
            latest = image
            if dashboardFrame == nil { fresh = true }
        }
        private lazy var compositor = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])
        private var fresh = false
        private var cachedJPEG: Data?
        private var cachedJPEGWidth = 0
        private var cachedJPEGHeight = 0
        private var lastFrame = -Double.infinity
        private var lastCodecFailure = -Double.infinity

        private var navConfig: NavDisplayConfig
        /// 同一动作的按下／抬起若各发一帧，150 毫秒内只认一次。
        private var lastActionAt: [String: Double] = [:]
        /// 已经打印过的上行帧，避免未知命令每秒刷屏。
        private var seenTokens: Set<String> = []
        /// 不符合标准帧头／帧尾而被丢弃的字节，用于发现「另一种封装」的按键上报。
        private var droppedBytes: [UInt8] = []
        private var lastDroppedLog = -Double.infinity
        private var imageSequence = 1
        private var nextHeartbeat = 0.0
        private var nextFrameAt = 0.0
        private var outputInterval: Double { Double(navConfig.frameIntervalMs) / 1000 }
        private var statsStartedAt = 0.0
        private var sentFrames = 0
        private var sentNewFrames = 0
        private var sentJPEGBytes = 0
        private var status = ""

        private enum Phase { case connecting, negotiating, running }
        private var phase = Phase.connecting
        private var negotiatedAt = 0.0

        init(queue: DispatchQueue, keyMap: YadeaKeyMap, profile: YadeaInstrumentProfile,
             displayArea: YadeaDisplayArea, framing: YadeaFraming,
             onState: @escaping (String) -> Void, onReady: @escaping () -> Void,
             onConnectionLost: @escaping () -> Void, onDisplayConfig: @escaping (NavDisplayConfig) -> Void,
             onLog: @escaping (String) -> Void, onKey: @escaping (YadeaKeyAction) -> Void,
             requestKeyframe: @escaping () -> Void) {
            self.queue = queue
            self.keyMap = keyMap
            self.profile = profile
            self.displayArea = displayArea.bounded(for: profile)
            navConfig = profile.fallback
            self.framing = framing
            self.onState = onState
            self.onReady = onReady
            self.onDisplayConfig = onDisplayConfig
            self.onConnectionLost = onConnectionLost
            self.onLog = onLog
            self.onKey = onKey
            self.requestKeyframe = requestKeyframe
        }

        func updateFraming(_ framing: YadeaFraming) {
            queue.async { [weak self] in
                guard let self, self.framing != framing else { return }
                self.framing = framing
                self.fresh = true
            }
        }

        func start(_ local: String, _ target: String) {
            guard active else { return }
            navConfig = profile.fallback
            fresh = true
            localAddress = local
            targetAddress = target
            reopenedImageChannel = false
            report("正在连接雅迪仪表…")
            do {
                udp = try NinebotUDPSocket(localIP: local, localPort: 0, remoteIP: target, remotePort: YadeaProtocol.imagePort)
                let control = YadeaTCPSocket()
                try control.connect(remoteIP: target, port: YadeaProtocol.controlPort,
                                    timeout: reconnectDeadline == nil ? 4 : 1)
                tcp = control
                onLog("雅迪：TCP 8888 控制 + UDP 8889 图片 · JPEG 分片")
                // 启动序列：HEARTBEAT + NAV_START 合并一条 TCP 发送
                let startup = YadeaProtocol.buildFullFrame(type: YadeaProtocol.cmdHeartbeat,
                                                           payload: YadeaProtocol.buildHeartbeatPayload())
                    + YadeaProtocol.buildFullFrame(type: YadeaProtocol.cmdNavStart,
                                                   payload: YadeaProtocol.buildNavStartPayload())
                try control.write(YadeaProtocol.data(startup))
                phase = .negotiating
                negotiatedAt = ProcessInfo.processInfo.systemUptime
                report("已发送握手命令，等待仪表回应…")

                let timer = DispatchSource.makeTimerSource(queue: queue)
                timer.schedule(deadline: .now(), repeating: .milliseconds(20),
                               leeway: .milliseconds(5))
                timer.setEventHandler { [weak self] in self?.tick() }
                self.timer = timer
                timer.resume()
            } catch {
                if reconnectDeadline != nil { reconnectControl(after: error) }
                else { fail(error) }
            }
        }

        private var active: Bool { lock.withLock { !cancelled } }

        func cancel() { lock.withLock { cancelled = true } }

        func append(_ data: Data, keyframe: Bool) {
            let (accepted, needsKeyframe) = lock.withLock {
                guard !cancelled, acceptingFrames else { return (false, false) }
                if queued >= 6 {
                    let request = !skipping
                    skipping = true
                    return (false, request)
                }
                guard !skipping || keyframe else { return (false, false) }
                skipping = false
                queued += 1
                return (true, false)
            }
            if needsKeyframe { requestKeyframe() }
            guard accepted else { return }
            queue.async { [self] in
                defer { lock.withLock { queued -= 1 } }
                guard lock.withLock({ !cancelled && acceptingFrames }) else { return }
                decode(data, keyframe: keyframe)
            }
        }

        private func decode(_ data: Data, keyframe: Bool) {
            do {
                var picture: [Data] = []
                for unit in try AnnexB.units(in: data) {
                    if VideoCodec.h264.parameterSet(unit) != nil {
                        if parameters.absorb(unit) { waitingForIDR = true }
                    } else { picture.append(unit) }
                }
                if waitingForIDR {
                    guard parameters.isComplete, keyframe, !picture.isEmpty else { return }
                    guard ProcessInfo.processInfo.systemUptime - lastCodecFailure >= 0.5 else {
                        requestKeyframe()
                        return
                    }
                    decoder?.invalidate()
                    decoder = try TailingH264Decoder(configuration: parameters.decoderConfigurationRecord(),
                        output: { [weak self] image in
                            guard let self else { return }
                            self.lock.withLock { self.decoded = image }
                        }, failure: { [weak self] error in
                            guard let self else { return }
                            self.lock.withLock { self.decodeError = error }
                        })
                    waitingForIDR = false
                }
                guard let decoder, !picture.isEmpty else { return }
                try decoder.decode(AnnexB.lengthPrefixed(picture),
                    presentationTimeMicroseconds: Int64(ProcessInfo.processInfo.systemUptime * 1_000_000), isKeyframe: keyframe)
                decoder.waitForFrames()
                let (image, error) = lock.withLock {
                    defer { decoded = nil; decodeError = nil }
                    return (decoded, decodeError)
                }
                if let error { throw error }
                if let image { updateFrame(CIImage(cvPixelBuffer: image)) }
            } catch {
                decoder?.invalidate()
                decoder = nil
                lock.withLock { decoded = nil; decodeError = nil }
                waitingForIDR = true
                logCodecFailure("解码", error)
                requestKeyframe()
            }
        }

        // MARK: - 主循环

        private func tick() {
            guard active else { return }
            let now = ProcessInfo.processInfo.systemUptime
            switch phase {
            case .connecting:
                break // start() 同步完成 TCP 连接后才进入 negotiating
            case .negotiating:
                guard drainIncoming() else { return }
                if now - negotiatedAt > 4 {
                    // 未收到 0x20，使用所选尺寸继续。
                    onLog("未收到 0x20 配置，使用默认 \(navConfig.summary)")
                    beginRunning(now: now)
                }
            case .running:
                if reconnectDeadline != nil, now - negotiatedAt >= 20 { reconnectDeadline = nil }
                // 投屏期间也要持续收包：仪表可能在此时上报按键（车把按键 → CarPlay）。
                guard drainIncoming() else { return }
                runFrameAndHeartbeat(now: now)
            }
        }

        private func drainIncoming() -> Bool {
            guard let tcp else { return false }
            do {
                while let chunk = try tcp.readSome(maxBytes: 4096, timeoutMs: 0) {
                    rxBuffer.append(contentsOf: YadeaProtocol.bytes(chunk))
                }
                while let frame = nextBufferedFrame() {
                    handle(type: frame.type, payload: frame.payload)
                }
                flushDroppedBytes()
                return true
            } catch {
                reconnectControl(after: error)
                return false
            }
        }

        private func reconnectControl(after error: Error) {
            timer?.cancel()
            timer = nil
            tcp?.close()
            tcp = nil
            udp = nil
            rxBuffer.removeAll()
            stallWaits = 0
            lastWaitSize = 0
            let firstAttempt = reconnectDeadline == nil
            if firstAttempt {
                reconnectDeadline = ProcessInfo.processInfo.systemUptime + 30
                onLog("雅迪连接中断，等待仪表 Wi-Fi 恢复：\(error.localizedDescription)")
            }
            phase = .connecting
            report("正在等待雅迪仪表 Wi-Fi 恢复…")
            retryControl(after: error, delay: firstAttempt ? 0 : 0.5)
        }

        private func retryControl(after error: Error, delay: TimeInterval) {
            queue.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.active, let deadline = self.reconnectDeadline else { return }
                guard ProcessInfo.processInfo.systemUptime < deadline else {
                    self.fail(error)
                    return
                }
                if let local = self.instrumentWiFiAddress() {
                    self.onLog("雅迪 Wi-Fi 已有可用地址，重新建立控制和图片通道")
                    self.start(local, self.targetAddress)
                } else {
                    self.retryControl(after: error, delay: 0.25)
                }
            }
        }

        private func instrumentWiFiAddress() -> String? {
            guard let local = ReceiverConfiguration.wifiIPv4Address(),
                  let gateway = PxcConnection.gateway(for: targetAddress),
                  PxcConnection.gateway(for: local) == gateway else { return nil }
            return local
        }

        private func handle(type: UInt8, payload: [UInt8]) {
            switch type {
            case YadeaProtocol.cmdNavStartResponse:
                let negotiated = YadeaProtocol.parseNavDisplayConfig(payload, fallback: profile.fallback)
                if negotiated != navConfig { fresh = true }
                navConfig = negotiated
                onLog("协商成功：\(navConfig.summary)，capability=0x\(String(format: "%02X", navConfig.capabilities))")
                if !reportedReady {
                    reportedReady = true
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.active else { return }
                        self.onReady()
                    }
                }
                report("仪表已回应，正在投屏 · \(navConfig.summary)")
                beginRunning(now: ProcessInfo.processInfo.systemUptime)
            case YadeaProtocol.cmdNavEndResponse, YadeaProtocol.cmdStatusResponse, YadeaProtocol.cmdRateResponse:
                // 仪表可能把按键塞在这些「应答」类型里（0x25 的 payload 每次不同），
                // 所以先过一遍用户映射，命中了就执行，不命中才当状态记一行。
                if fireKey(type: type, payload: payload) { return }
                let token = YadeaKeyMap.token(type: type, payload: payload, limit: 12)
                if seenTokens.insert(token).inserted { onLog("仪表上报 \(token)（结束／状态／帧率应答）") }
            default:
                handleUnmapped(type: type, payload: payload)
            }
        }

        /// 把无法组成标准帧的字节集中报一次。仪表若用别的封装回传按键，会在这里露出来。
        private func flushDroppedBytes() {
            guard !droppedBytes.isEmpty else { return }
            let sample = droppedBytes.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " ")
            let count = droppedBytes.count
            droppedBytes.removeAll()
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastDroppedLog >= 3 else { return }
            lastDroppedLog = now
            let token = "RAW " + sample
            guard seenTokens.insert(token).inserted else { return }
            onLog("仪表原始数据 \(sample)（\(count) 字节，非标准帧）")
        }

        /// 未知命令：命中用户配置的按键映射就转成 CarPlay 动作，否则打印一次供用户填写。
        private func handleUnmapped(type: UInt8, payload: [UInt8]) {
            if fireKey(type: type, payload: payload) { return }
            let token = YadeaKeyMap.token(type: type, payload: payload, limit: 12)
            guard seenTokens.insert(token).inserted else { return }
            onLog("仪表上行 \(token)")
        }

        /// 命中用户映射就执行并返回 true；150 毫秒内同一动作只认一次。
        private static let handlebarEnabled = false

        @discardableResult
        private func fireKey(type: UInt8, payload: [UInt8]) -> Bool {
            guard Self.handlebarEnabled, let action = keyMap.match(type: type, payload: payload) else { return false }
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastActionAt[action.rawValue, default: -1] < 0.15 { return true }
            lastActionAt[action.rawValue] = now
            onLog("仪表按键 \(YadeaKeyMap.token(type: type, payload: payload, limit: 12)) → \(action.title)")
            onKey(action)
            return true
        }

        private func magicPosition() -> Int? {
            guard rxBuffer.count >= 2 else { return nil }
            for i in 0...(rxBuffer.count - 2) where rxBuffer[i] == 0x59 && rxBuffer[i + 1] == 0x44 { return i }
            return nil
        }

        /// 拼不成帧时把整段字节打出来。
        ///
        /// 原来只打前 16 个字节，而一帧 23 字节，正好把尾部关键字段截断，
        /// 造成「看到半帧也不知道是什么」；现在最多打 96 字节，并带上长度字段与协议字。
        private func rejectFrame(_ bytes: [UInt8], declared: Int, protocolID: UInt8) {
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastDroppedLog >= 1 else { return }
            let hex = bytes.prefix(96).map { String(format: "%02X", $0) }.joined(separator: " ")
            guard seenTokens.insert("REJ " + hex).inserted else { return }
            lastDroppedLog = now
            onLog("仪表原始数据 \(hex)（\(bytes.count) 字节，长度字段 \(declared)，协议字 0x\(String(format: "%02X", protocolID))，未解析）")
        }

        /// 从缓冲中扫描魔数 5944 解析出一帧，解析到即返回并移除。
        ///
        /// 长度字段有两种写法：本机发出的帧把 SUM8 与 4B4A 一起计入（内容 + 3），
        /// 仪表自己发的帧只计入 SUM8（内容 + 1）。早先只按前者解析，
        /// 仪表上行的 0x25 之类会被整帧判成「非标准帧」丢弃，按键永远是空的。
        /// 现在两种长度都试，谁的尾标 4B4A 对得上就按谁切帧。
        private func nextBufferedFrame() -> (type: UInt8, payload: [UInt8])? {
            while rxBuffer.count >= 12 {
                guard let pos = magicPosition() else { noteDropped(rxBuffer[...]); rxBuffer.removeAll(); return nil }
                if pos > 0 { noteDropped(rxBuffer[0..<pos]); rxBuffer.removeFirst(pos) }
                guard rxBuffer.count >= 7 else { return nil }

                let protocolID = rxBuffer[2]
                let declared = Int(YadeaProtocol.readUInt32BE(rxBuffer, offset: 3))
                guard declared >= 1, declared <= 1_048_576 else { rxBuffer.removeFirst(); continue }

                let totals = [declared + 7, declared + 9].filter { $0 >= 10 }
                if let total = totals.first(where: {
                    $0 <= rxBuffer.count && rxBuffer[$0 - 2] == 0x4B && rxBuffer[$0 - 1] == 0x4A
                }) {
                    let frame = Array(rxBuffer[0..<total])
                    rxBuffer.removeFirst(total)
                    if let inner = YadeaProtocol.parseInnerPacket(Array(frame[7..<(frame.count - 3)])) {
                        return (inner.type, inner.payload)
                    }
                    // 尾标对上了但内层读不出来：整帧留证，继续找下一帧
                    rejectFrame(frame, declared: declared, protocolID: protocolID)
                    continue
                }

                // 还差字节就等下一批（TCP 可能把一帧拆成两次到达）；
                // 但如果反复等不到新字节，说明这串永远拼不成帧，当垃圾字节打出来。
                if let longest = totals.max(), rxBuffer.count < longest {
                    stallWaits = lastWaitSize == rxBuffer.count ? stallWaits + 1 : 0
                    lastWaitSize = rxBuffer.count
                    if stallWaits < 25 { return nil }
                }
                stallWaits = 0
                lastWaitSize = 0
                let dumpLength = min(max(totals.min() ?? 12, 12), rxBuffer.count, 96)
                rejectFrame(Array(rxBuffer[0..<dumpLength]), declared: declared, protocolID: protocolID)
                rxBuffer.removeFirst(1)
            }
            return nil
        }

        /// 汇总被丢弃的非帧字节（最多留 64 个，避免无限增长）。
        private func noteDropped(_ bytes: ArraySlice<UInt8>) {
            guard droppedBytes.count < 64 else { return }
            droppedBytes.append(contentsOf: bytes.prefix(64 - droppedBytes.count))
        }

        private func beginRunning(now: Double) {
            let startingOutput = phase != .running
            phase = .running
            nextFrameAt = now
            nextHeartbeat = now
            if startingOutput {
                statsStartedAt = now
                sentFrames = 0
                sentNewFrames = 0
                sentJPEGBytes = 0
                lastLoggedDeadline = nil
            }
            let display = navConfig
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active else { return }
                self.onDisplayConfig(display)
            }
            let zoom = framing.scalePercent == 100 ? "" : " · 缩放 \(framing.scalePercent)%"
            report("正在投屏 · \(navConfig.width)×\(navConfig.height)（等比防压扁）· JPEG\(zoom)")
        }

        private func runFrameAndHeartbeat(now: Double) {
            guard let tcp else { return }
            reportFrameStats(now: now)
            // 心跳：每秒一次
            if now >= nextHeartbeat {
                nextHeartbeat = now + 1
                do {
                    try tcp.write(YadeaProtocol.data(YadeaProtocol.buildFullFrame(
                        type: YadeaProtocol.cmdHeartbeat, payload: YadeaProtocol.buildHeartbeatPayload())))
                } catch let error as YadeaError where error.isTransient {}
                catch { reconnectControl(after: error); return }
            }
            // Never retransmit a frozen turn/speed JPEG after the originating fix
            // expires. Keep heartbeats running; do not fall back to hidden CarPlay.
            if !showsCalibration, dashboardFrame != nil {
                guard RideFramePolicy.maySend(until: dashboardDeadline, now: Date()) else { return }
            }
            // 按仪表协商的帧率发送。
            guard now >= nextFrameAt else { return }
            nextFrameAt += outputInterval
            if nextFrameAt < now { nextFrameAt = now + outputInterval }
            guard showsCalibration || dashboardFrame != nil || latest != nil,
                  showsCalibration || fresh || now - lastFrame >= 0.5 else { return }
            lastFrame = now
            // 以仪表协商的可投高度裁切，避免画面被再次压缩。
            let targetHeight = navConfig.height
            let newFrame = showsCalibration || fresh || cachedJPEGWidth != navConfig.width || cachedJPEGHeight != targetHeight
            if newFrame {
                let legacyFiveInch = navConfig.width == 800 && (targetHeight == 384 || targetHeight == 480)
                let area = displayArea.viewport(profile: profile, width: navConfig.width, height: targetHeight)
                if showsCalibration {
                    guard let frame = makeCalibrationImage(width: navConfig.width, height: targetHeight, area: area) else { return }
                    cachedJPEG = encodeJPEG(frame)
                } else if nativeDashboardLayout, let image = dashboardFrame,
                          image.extent.width == CGFloat(navConfig.width),
                          image.extent.height == CGFloat(targetHeight) || (legacyFiveInch && image.extent.height == 480) {
                    // NavFirst already applied the negotiated profile's margins. Center-crop 480 to 384 once.
                    let offset = (image.extent.height - CGFloat(targetHeight)) / 2
                    let bounds = CGRect(x: 0, y: 0, width: navConfig.width, height: targetHeight)
                    cachedJPEG = encodeJPEG(image.transformed(by: CGAffineTransform(translationX: 0, y: -offset)).cropped(to: bounds))
                } else {
                    guard let image = dashboardFrame ?? latest else { return }
                    let activeFraming = dashboardFrame != nil ? YadeaFraming(scalePercent: 100, verticalPercent: -25) : framing
                    let frame = fittedImage(image, width: navConfig.width, height: targetHeight,
                                            area: area, framing: activeFraming,
                                            fitInside: displayArea != .init() || !legacyFiveInch)
                    cachedJPEG = encodeJPEG(frame)
                }
                cachedJPEGHeight = targetHeight
                cachedJPEGWidth = navConfig.width
                fresh = false
            }
            guard let jpeg = cachedJPEG else { return }
            if !showsCalibration, dashboardFrame != nil,
               !RideFramePolicy.maySend(until: dashboardDeadline, now: Date()) { return }
            let timestamp = UInt32(Int64(Date().timeIntervalSince1970 * 1000) & 0xFFFFFFFF)
            let frames = YadeaProtocol.buildImageFrames(image: YadeaProtocol.bytes(jpeg), imageSeq: imageSequence,
                                                        timestamp: timestamp)
            do {
                guard let udp else { return }
                for (index, frame) in frames.enumerated() {
                    guard active else { return }
                    try udp.send(YadeaProtocol.data(frame))
                    // 分片较多时轻微退避，避免 Wi-Fi 驱动队列溢出丢包
                    if frames.count > 20, index + 1 < frames.count, (index + 1).isMultiple(of: 8) {
                        usleep(500)
                    }
                }
                if !showsCalibration, dashboardFrame != nil, let deadline = dashboardDeadline,
                   deadline != lastLoggedDeadline, now - lastFrameLogAt >= 0.5 {
                    // RideFramePolicy caps future timestamps at render time.
                    let origin = deadline.addingTimeInterval(-RideFramePolicy.maxAge)
                    let sample = Int64(origin.timeIntervalSince1970 * 1000)
                    let elapsed = Int(Date().timeIntervalSince(origin) * 1000)
                    onLog("雅迪表盘帧来源 \(sample) · 至手机发完 \(elapsed) ms")
                    lastLoggedDeadline = deadline
                    lastFrameLogAt = now
                }
                reopenedImageChannel = false
                imageSequence &+= 1
                if showsCalibration { calibrationFrame = (calibrationFrame + 1) % 1_000_000 }
                sentFrames += 1
                if newFrame { sentNewFrames += 1 }
                sentJPEGBytes += jpeg.count
            } catch let error as NinebotSocketError where error.isTransient {}
            catch {
                if isAddressLost(error) {
                    if !reopenedImageChannel, rebuildUDP() {
                        reopenedImageChannel = true
                        onLog("雅迪：已重开图片通道，等待下一帧确认恢复")
                        nextFrameAt = now + outputInterval
                    } else {
                        reconnectControl(after: error)
                    }
                } else {
                    fail(error)
                }
            }
        }

        private func reportFrameStats(now: Double) {
            let elapsed = now - statsStartedAt
            guard elapsed >= 5 else { return }
            let fps = Double(sentFrames) / elapsed
            let newFPS = Double(sentNewFrames) / elapsed
            let throughput = Double(sentJPEGBytes) / elapsed / 1024
            let source = dashboardFrame == nil ? "CarPlay" : "骑行表盘"
            onLog(String(format: "雅迪 %@ · 手机发送 %.1f FPS · 其中新编码 %.1f FPS · JPEG %.0f KB/s",
                         source, fps, newFPS, throughput))
            statsStartedAt = now
            sentFrames = 0
            sentNewFrames = 0
            sentJPEGBytes = 0
        }

        /// 旧的 UDP socket 绑在已失效的本机地址上时，发送会返回 EADDRNOTAVAIL(49)。
        private func isAddressLost(_ error: Error) -> Bool {
            guard case .operation(_, let code)? = error as? NinebotSocketError else { return false }
            return code == EADDRNOTAVAIL || code == ENETDOWN || code == ENETUNREACH
        }

        /// 只有原地址还在时才单独重开 UDP。地址变化后由重连重新建立两个通道。
        private func rebuildUDP() -> Bool {
            guard let local = instrumentWiFiAddress(), local == localAddress,
                  let socket = try? NinebotUDPSocket(localIP: local, localPort: 0,
                                                     remoteIP: targetAddress,
                                                     remotePort: YadeaProtocol.imagePort) else { return false }
            udp = socket
            return true
        }

        // MARK: - JPEG 编码

        private func encodeJPEG(_ image: CIImage) -> Data? {
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            func jpeg(_ source: CIImage, _ quality: Int) -> Data? {
                compositor.jpegRepresentation(of: source, colorSpace: colorSpace,
                    options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: CGFloat(quality) / 100])
            }
            for quality in [72, 64, 56, 48] {
                if let encoded = jpeg(image, quality), encoded.count <= YadeaProtocol.imageHardLimit {
                    return encoded
                }
            }
            return nil
        }

        /// 铺满目标区域后按取景参数裁切，避免黑边；滑块可微调缩放与上下位置。
        ///
        /// 仪表屏可投区是 800×384（≈2.08:1），而 CarPlay 请求的是 800×480（16:9），
        /// 等比「适配」会在左右各留 80px 黑边（合计占宽 20%），观感很差。
        /// 这里按「填充」缩放（`max`）后再裁，基准比例就是铺满；缩放滑块在此基础上再放大或缩小，
        /// 上下偏移滑块决定溢出的高度保留顶部还是底部。
        private func fittedImage(_ source: CIImage, width: Int, height: Int, area: CGRect,
                                 framing: YadeaFraming, fitInside: Bool) -> CIImage {
            let w = area.width, h = area.height
            let sx = w / source.extent.width, sy = h / source.extent.height
            let scale = (fitInside ? min(sx, sy) : max(sx, sy)) * framing.scaleFactor
            let scaled = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let overflowY = scaled.extent.height - h
            // 溢出时按偏移比例分配；缩得比目标框还小时（溢出为负）让它在垂直方向居中。
            let offsetY = overflowY > 0 ? -overflowY * framing.bias : overflowY / 2
            let positioned = scaled.transformed(by: CGAffineTransform(
                translationX: area.minX + (w - scaled.extent.width) / 2 - scaled.extent.minX,
                y: CGFloat(height) - area.maxY + offsetY - scaled.extent.minY))
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)
            let viewport = CGRect(x: area.minX, y: CGFloat(height) - area.maxY, width: w, height: h)
            return positioned.cropped(to: viewport).composited(over: CIImage(color: .black)).cropped(to: bounds)
        }

        private func makeCalibrationImage(width: Int, height: Int, area: CGRect) -> CIImage? {
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            let w = CGFloat(width), h = CGFloat(height)
            let fit = min(area.width / 800, area.height / 384)
            let ox = area.midX - 400 * fit, oy = area.midY - 192 * fit
            let frame = calibrationFrame
            func color(_ rgb: UInt32) -> CGColor {
                CGColor(red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                        blue: CGFloat(rgb & 255) / 255, alpha: 1)
            }
            let background = color(0x0a0d12), grid = color(0x141b26), border = color(0x253246)
            let cyan = color(0x38bdf8), white = color(0xf8fafc), muted = color(0x94a3b8), green = color(0x10b981)
            func fill(_ rect: CGRect, _ tint: CGColor) { context.setFillColor(tint); context.fill(rect) }
            func card(_ rect: CGRect, radius: CGFloat = 12) {
                let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
                context.setFillColor(color(0x11161f)); context.addPath(path); context.fillPath()
                context.setLineWidth(1); context.setStrokeColor(border); context.addPath(path); context.strokePath()
            }
            func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ tint: CGColor, weight: CGFloat = 1) {
                context.setLineWidth(weight); context.setStrokeColor(tint)
                context.move(to: CGPoint(x: x0, y: y0)); context.addLine(to: CGPoint(x: x1, y: y1)); context.strokePath()
            }
            func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ tint: CGColor) {
                context.setFillColor(tint)
                context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
            func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ tint: CGColor,
                      alignment: CGFloat = 0, font: String = "Menlo-Bold") {
                let label = NSAttributedString(string: value, attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, size, nil),
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): tint
                ])
                let textLine = CTLineCreateWithAttributedString(label as CFAttributedString)
                let textWidth = CGFloat(CTLineGetTypographicBounds(textLine, nil, nil, nil))
                context.saveGState()
                context.translateBy(x: x - textWidth * alignment, y: y)
                context.scaleBy(x: 1, y: -1)
                context.textMatrix = .identity
                context.textPosition = .zero
                CTLineDraw(textLine, context)
                context.restoreGState()
            }

            context.translateBy(x: 0, y: h)
            context.scaleBy(x: 1, y: -1)
            let bounds = CGRect(x: 0, y: 0, width: w, height: h)
            fill(bounds, background)
            let safeLeft = ox + 268 * fit, safeRight = ox + 532 * fit, safeTop = oy + 292 * fit
            for x in stride(from: 32, to: width, by: 32) {
                let px = CGFloat(x)
                line(px, 16, px, (safeLeft...safeRight).contains(px) ? safeTop - 4 : h - 16, grid)
            }
            for y in stride(from: 32, to: height, by: 32) {
                let py = CGFloat(y)
                if py < safeTop {
                    line(16, py, w - 16, py, grid)
                } else {
                    line(16, py, safeLeft - 8, py, grid)
                    line(safeRight + 8, py, w - 16, py, grid)
                }
            }
            line(14, 14, w - 14, 14, border)
            line(14, 14, 14, h - 14, border)
            line(w - 14, 14, w - 14, h - 14, border)
            line(14, h - 14, safeLeft - 8, h - 14, border)
            line(safeRight + 8, h - 14, w - 14, h - 14, border)
            for (x, dx) in [(CGFloat(14), CGFloat(1)), (w - 14, -1)] {
                for (y, dy) in [(CGFloat(14), CGFloat(1)), (h - 14, -1)] {
                    line(x, y, x + dx * 16, y, cyan, weight: 2)
                    line(x, y, x, y + dy * 16, cyan, weight: 2)
                }
            }
            line(w / 2, 10, w / 2, 20, cyan)
            line(10, h / 2, 20, h / 2, cyan)
            line(w - 20, h / 2, w - 10, h / 2, cyan)

            context.saveGState()
            context.clip(to: area)
            context.translateBy(x: ox, y: oy)
            context.scaleBy(x: fit, y: fit)
            card(CGRect(x: 28, y: 25, width: 34, height: 34), radius: 8)
            text("Y", 45, 51, 25, cyan, alignment: 0.5)
            text("YadaFlow", 72, 51, 26, white, font: "Helvetica-Bold")
            text("DISPLAY CALIBRATION", 206, 49, 11, muted)
            card(CGRect(x: 538, y: 27, width: 234, height: 30), radius: 15)
            text("\(width)×\(height)  ·  \(navConfig.maxFps) FPS  ·  JPEG", 655, 47, 12, cyan, alignment: 0.5)

            card(CGRect(x: 28, y: 76, width: 276, height: 200))
            text("COLOR GAMUT", 44, 98, 11, muted)
            let swatches: [UInt32] = [0xf8fafc, 0xf59e0b, 0x06b6d4, 0x10b981, 0xef4444, 0x3b82f6]
            for (index, swatch) in swatches.enumerated() {
                let x = 44 + 42 * CGFloat(index)
                fill(CGRect(x: x, y: 110, width: 36, height: 52), color(swatch))
                text(["W", "Y", "C", "G", "R", "B"][index], x + 18, 177, 10, muted, alignment: 0.5)
            }
            text("LUMINANCE RAMP", 44, 202, 11, muted)
            let step: CGFloat = 244 / 12
            for index in 0..<12 {
                fill(CGRect(x: 44 + CGFloat(index) * step, y: 212, width: step, height: 34),
                     CGColor(gray: CGFloat(index) / 11, alpha: 1))
            }
            text("0%", 44, 261, 10, muted)
            text("50%", 166, 261, 10, muted, alignment: 0.5)
            text("100%", 288, 261, 10, muted, alignment: 1)

            let radii: [CGFloat] = [74, 52, 26]
            for radius in radii {
                context.setStrokeColor(radius == 52 ? cyan : border)
                context.setLineWidth(1)
                context.strokeEllipse(in: CGRect(x: 400 - radius, y: 176 - radius, width: radius * 2, height: radius * 2))
            }
            line(316, 176, 484, 176, border)
            line(400, 92, 400, 260, border)
            dot(400, 176, 2.8, white)
            let phase = CGFloat(frame % 40) * .pi / 20 - .pi / 2
            dot(400 + cos(phase) * 63, 176 + sin(phase) * 63, 4, cyan)
            text("1:1 RATIO", 400, 218, 10, muted, alignment: 0.5)

            card(CGRect(x: 496, y: 76, width: 276, height: 200))
            text("SHARPNESS & SYNC", 512, 98, 11, muted)
            for pitch in 1...3 {
                let x = 512 + CGFloat(pitch - 1) * 86
                fill(CGRect(x: x, y: 110, width: 72, height: 46), background)
                let count = Int((72 * fit).rounded(.down))
                let alignedX = ((ox + x * fit).rounded() - ox) / fit
                context.setShouldAntialias(false)
                for dx in stride(from: 0, to: count, by: pitch * 2) {
                    fill(CGRect(x: alignedX + CGFloat(dx) / fit, y: 110,
                                width: CGFloat(min(pitch, count - dx)) / fit, height: 46), white)
                }
                context.setShouldAntialias(true)
                text("\(pitch)PX", x + 36, 170, 10, muted, alignment: 0.5)
            }
            text("FRAME CADENCE", 512, 196, 11, muted)
            for index in 0..<10 {
                fill(CGRect(x: 512 + CGFloat(index) * 24.8, y: 206, width: 20, height: 18),
                     index == frame % 10 ? cyan : border)
            }
            for (index, label) in ["TCP 8888", "UDP 8889"].enumerated() {
                let x = 512 + CGFloat(index) * 128
                card(CGRect(x: x, y: 238, width: 116, height: 26), radius: 6)
                text(label, x + 58, 255, 11, muted, alignment: 0.5)
            }

            dot(34, 307, 4, frame % 10 < 5 ? green : border)
            text("FRAME SEQ", 45, 311, 11, muted)
            text(String(format: "%06d", frame), 28, 349, 30, white)
            text("YADEA CLUSTER", 772, 311, 11, muted, alignment: 1)
            text("SIGNAL ACTIVE", 772, 336, 14, green, alignment: 1)
            text("SAFE P-ZONE RESERVED", 772, 354, 10, muted, alignment: 1)
            context.restoreGState()

            if area != bounds {
                for (x, dx) in [(area.minX + 1, CGFloat(1)), (area.maxX - 1, -1)] {
                    for (y, dy) in [(area.minY + 1, CGFloat(1)), (area.maxY - 1, -1)] {
                        let length = min(32, min(area.width, area.height) / 4)
                        line(x, y, x + dx * length, y, green, weight: 2)
                        line(x, y, x, y + dy * length, green, weight: 2)
                    }
                }
            }
            return context.makeImage().map { CIImage(cgImage: $0) }
        }

        private func logCodecFailure(_ stage: String, _ error: Error) {
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastCodecFailure > 4 { onLog("雅迪\(stage)恢复：\(error.localizedDescription)") }
            lastCodecFailure = now
        }

        private func report(_ message: String) {
            guard active, message != status else { return }
            status = message
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active else { return }
                self.onState(message)
            }
        }

        private func fail(_ error: Error) {
            let message = "雅迪输出失败：\(error.localizedDescription)"
            onLog(message)
            report(message)
            close()
            // All terminal paths, including the initial handshake and UDP loss.
            // Manual stop/replacement sets cancelled and must not stop a newer session.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active else { return }
                self.onConnectionLost()
            }
        }

        func close() {
            lock.withLock { acceptingFrames = false }
            timer?.cancel()
            timer = nil
            // 结束握手：NAV_END + 短等 0x23
            if let tcp {
                do {
                    try tcp.write(YadeaProtocol.data(YadeaProtocol.buildFullFrame(
                        type: YadeaProtocol.cmdNavEnd, payload: YadeaProtocol.buildNavEndPayload())))
                    onLog("已发送 NAV_END")
                } catch {}
            }
            tcp?.close()
            tcp = nil
            udp = nil
            rxBuffer.removeAll()
            decoder?.invalidate()
            decoder = nil
            latest = nil
            dashboardFrame = nil
            dashboardDeadline = nil
            cachedJPEG = nil
            cachedJPEGWidth = 0
            cachedJPEGHeight = 0
        }
    }
}

// MARK: - 轻量 TCP socket（非阻塞，供控制通道使用）

private enum YadeaError: LocalizedError {
    case closed
    case system(String, Int32)

    var isTransient: Bool {
        guard case .system(_, let code) = self else { return false }
        return code == EAGAIN || code == EWOULDBLOCK || code == EINTR
    }

    var errorDescription: String? {
        switch self {
        case .closed: return "TCP 已关闭"
        case .system(let op, let code): return "\(op)失败：\(String(cString: strerror(code))) (errno \(code))"
        }
    }
}

private final class YadeaTCPSocket: @unchecked Sendable {
    private let lock = NSLock()
    private var descriptor: Int32 = -1

    deinit { close() }

    func connect(remoteIP: String, port: UInt16, timeout: TimeInterval = 4) throws {
        close()
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw YadeaError.system("创建 TCP", errno) }
        do {
            let flags = fcntl(fd, F_GETFL, 0)
            guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else {
                throw YadeaError.system("设置 TCP 非阻塞", errno)
            }
            var enabled: Int32 = 1
            _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
            _ = setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &enabled, socklen_t(MemoryLayout<Int32>.size))

            var address = try Self.address(remoteIP, port)
            let result = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if result != 0 {
                guard errno == EINPROGRESS else { throw YadeaError.system("连接 TCP\(port)", errno) }
                try Self.wait(fd, events: Int16(POLLOUT), deadline: Self.now + timeout, operation: "连接 TCP\(port)")
                var error: Int32 = 0
                var size = socklen_t(MemoryLayout<Int32>.size)
                guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &size) == 0 else {
                    throw YadeaError.system("读取 TCP 状态", errno)
                }
                guard error == 0 else { throw YadeaError.system("连接 TCP\(port)", error) }
            }
            descriptor = fd
        } catch {
            Darwin.close(fd)
            throw error
        }
    }

    func write(_ data: Data, timeout: TimeInterval = 4) throws {
        lock.lock()
        defer { lock.unlock() }
        guard descriptor >= 0 else { throw YadeaError.closed }
        let deadline = Self.now + timeout
        var offset = 0
        while offset < data.count {
            try Self.wait(descriptor, events: Int16(POLLOUT), deadline: deadline, operation: "发送仪表数据")
            let sent = data.withUnsafeBytes {
                Darwin.send(descriptor, $0.baseAddress!.advanced(by: offset), data.count - offset, 0)
            }
            if sent > 0 { offset += sent }
            else if sent == 0 { throw YadeaError.closed }
            else if errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR {
                throw YadeaError.system("发送 TCP", errno)
            }
        }
    }

    /// 非阻塞读取可用字节。无数据（超时/EAGAIN）返回 nil，对端关闭抛 closed。
    func readSome(maxBytes: Int, timeoutMs: Int) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        guard descriptor >= 0 else { throw YadeaError.closed }
        var item = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        let result = Darwin.poll(&item, 1, Int32(max(1, timeoutMs)))
        if result == 0 { return nil }
        if result < 0 {
            if errno == EINTR { return nil }
            throw YadeaError.system("等待仪表数据", errno)
        }
        if item.revents & Int16(POLLNVAL) != 0 { throw YadeaError.closed }
        var buffer = [UInt8](repeating: 0, count: maxBytes)
        let n = Darwin.recv(descriptor, &buffer, maxBytes, 0)
        if n > 0 { return Data(buffer.prefix(n)) }
        if n == 0 { throw YadeaError.closed }
        if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR { return nil }
        throw YadeaError.system("接收 TCP", errno)
    }

    func close() {
        lock.lock()
        let fd = descriptor
        descriptor = -1
        lock.unlock()
        if fd >= 0 {
            _ = Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private static func wait(_ fd: Int32, events: Int16, deadline: TimeInterval, operation: String) throws {
        while true {
            let remaining = deadline - now
            guard remaining > 0 else { throw YadeaError.system(operation, ETIMEDOUT) }
            var item = pollfd(fd: fd, events: events, revents: 0)
            let result = Darwin.poll(&item, 1, Int32(max(1, min(50, remaining * 1_000))))
            if result > 0 {
                if item.revents & Int16(POLLNVAL) != 0 { throw YadeaError.closed }
                return
            }
            if result < 0 && errno != EINTR { throw YadeaError.system(operation, errno) }
        }
    }

    private static func address(_ ip: String, _ port: UInt16) throws -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ip, &address.sin_addr) == 1 else {
            throw YadeaError.system("解析 IPv4 地址", EINVAL)
        }
        return address
    }
}
