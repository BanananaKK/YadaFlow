import UIKit
import CoreText

enum TrackMetricSlot: String, Codable, CaseIterable {
    case sprint050, sprint030, peakG, liveG, motorPowerW, cellDeltaV, batteryTempC
    case whPerKm, trueRangeKm, tripKm
    case socPercent, voltageV, currentA, regenPowerW, maxSpeed, avgSpeed, rideTime
    case altitude, heading, clockTime, phoneBattery

    static let leftCases: [TrackMetricSlot] = [
        .socPercent, .trueRangeKm, .motorPowerW, .sprint050,
        .sprint030, .liveG, .whPerKm, .tripKm
    ]

    static let bottomCases: [TrackMetricSlot] = [
        .maxSpeed, .avgSpeed, .batteryTempC, .voltageV, .currentA,
        .regenPowerW, .cellDeltaV, .peakG, .altitude, .rideTime, .phoneBattery
    ]

    var title: String {
        switch self {
        case .sprint050: return "0–50 计时"
        case .sprint030: return "0–30 计时"
        case .peakG: return "峰值 G 值"
        case .liveG: return "实时 G 值"
        case .motorPowerW: return "电机功率"
        case .cellDeltaV: return "电芯压差 ΔV"
        case .batteryTempC: return "电池温度"
        case .whPerKm: return "百公里电耗"
        case .trueRangeKm: return "真实续航"
        case .tripKm: return "单次里程"
        case .socPercent: return "车辆电量"
        case .voltageV: return "电压"
        case .currentA: return "电流"
        case .regenPowerW: return "回馈功率"
        case .maxSpeed: return "极速"
        case .avgSpeed: return "平均速度"
        case .rideTime: return "骑行时长"
        case .altitude: return "海拔高度"
        case .heading: return "行驶航向"
        case .clockTime: return "当前时间"
        case .phoneBattery: return "手机电量"
        }
    }

    var shortLabel: String {
        switch self {
        case .sprint050: return "0–50 加速"
        case .sprint030: return "0–30 加速"
        case .peakG: return "峰值 G 值"
        case .liveG: return "实时 G 值"
        case .motorPowerW: return "功率"
        case .cellDeltaV: return "电芯压差"
        case .batteryTempC: return "电池温度"
        case .whPerKm: return "百公里电耗"
        case .trueRangeKm: return "续航"
        case .tripKm: return "本次里程"
        case .socPercent: return "车辆电量"
        case .voltageV: return "电压"
        case .currentA: return "电流"
        case .regenPowerW: return "回馈功率"
        case .maxSpeed: return "极速"
        case .avgSpeed: return "平均速度"
        case .rideTime: return "骑行时长"
        case .altitude: return "海拔"
        case .heading: return "航向"
        case .clockTime: return "时间"
        case .phoneBattery: return "手机电量"
        }
    }
}

enum TrackRightCardMode: String, Codable, CaseIterable {
    case autoNavFirst, navOnly, musicOnly, pitTelemetry

    var title: String {
        switch self {
        case .autoNavFirst: return "自动（导航优先）"
        case .navOnly: return "固定导航"
        case .musicOnly: return "固定音乐"
        case .pitTelemetry: return "纯遥测"
        }
    }
}

enum TrackBootMode: String, Codable, CaseIterable {
    case lights
    case direct
    case off

    var title: String {
        switch self {
        case .lights: return "A 发车灯（5.5 秒）"
        case .direct: return "B 直接进入（3.5 秒）"
        case .off: return "关"
        }
    }

    var shortTitle: String {
        switch self {
        case .lights: return "A 发车灯"
        case .direct: return "B 直接进入"
        case .off: return "关"
        }
    }
}

enum TrackV4Preset: Int, CaseIterable {
    case sprint = 0
    case endurance = 1
    case bms = 2

    var title: String {
        switch self {
        case .sprint: return "冲刺计时"
        case .endurance: return "长途能耗"
        case .bms: return "BMS 监控"
        }
    }

    var leftSlots: [TrackMetricSlot] {
        switch self {
        case .sprint: return [.sprint050, .liveG, .motorPowerW]
        case .endurance: return [.trueRangeKm, .whPerKm, .tripKm]
        case .bms: return [.socPercent, .trueRangeKm, .motorPowerW]
        }
    }

    var rightCardMode: TrackRightCardMode {
        switch self {
        case .sprint: return .pitTelemetry
        case .endurance, .bms: return .autoNavFirst
        }
    }

    var bottomSlots: [TrackMetricSlot] {
        switch self {
        case .sprint: return [.maxSpeed, .peakG, .voltageV, .currentA]
        case .endurance: return [.avgSpeed, .altitude, .rideTime, .phoneBattery]
        case .bms: return [.batteryTempC, .voltageV, .currentA, .cellDeltaV]
        }
    }
}

struct TrackV4Config: Codable, Equatable {
    static let storageKey = "yadeaTrackV4Config"
    static let overspeedOptions: [Int] = Array(stride(from: 25, through: 90, by: 5))

    var performanceMode: Bool = true
    var overspeedThreshold: Int = 45
    var rightCardMode: TrackRightCardMode = .autoNavFirst
    var showMusicLyrics: Bool = true
    var leftSlots: [TrackMetricSlot] = [.socPercent, .trueRangeKm, .motorPowerW]
    var bottomSlots: [TrackMetricSlot] = [.maxSpeed, .batteryTempC, .voltageV, .currentA]
    var bootMode: TrackBootMode = .lights

    init() {}

    private enum CodingKeys: String, CodingKey {
        case performanceMode, overspeedThreshold, rightCardMode, showMusicLyrics
        case leftSlots, bottomSlots, bootMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        performanceMode = try c.decodeIfPresent(Bool.self, forKey: .performanceMode) ?? true
        overspeedThreshold = try c.decodeIfPresent(Int.self, forKey: .overspeedThreshold) ?? 45
        rightCardMode = try c.decodeIfPresent(TrackRightCardMode.self, forKey: .rightCardMode) ?? .autoNavFirst
        showMusicLyrics = try c.decodeIfPresent(Bool.self, forKey: .showMusicLyrics) ?? true
        leftSlots = try c.decodeIfPresent([TrackMetricSlot].self, forKey: .leftSlots) ?? [.socPercent, .trueRangeKm, .motorPowerW]
        // Migrate only the two retired slots, preserving the rest of the rider's layout.
        if let keys = try c.decodeIfPresent([String].self, forKey: .bottomSlots) {
            bottomSlots = keys.map { TrackMetricSlot(rawValue: $0) ?? ($0 == "gear" ? .peakG : .phoneBattery) }
        }
        bootMode = try c.decodeIfPresent(TrackBootMode.self, forKey: .bootMode) ?? .lights
    }

    var matchingPreset: TrackV4Preset? {
        TrackV4Preset.allCases.first { preset in
            leftSlots == preset.leftSlots
                && rightCardMode == preset.rightCardMode
                && bottomSlots == preset.bottomSlots
        }
    }

    mutating func apply(_ preset: TrackV4Preset) {
        leftSlots = preset.leftSlots
        rightCardMode = preset.rightCardMode
        bottomSlots = preset.bottomSlots
    }

    static var saved: TrackV4Config {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              var decoded = try? JSONDecoder().decode(TrackV4Config.self, from: data) else {
            return TrackV4Config()
        }
        if decoded.leftSlots.count != 3 { decoded.leftSlots = TrackV4Config().leftSlots }
        if decoded.bottomSlots.count != 4 { decoded.bottomSlots = TrackV4Config().bottomSlots }
        decoded.overspeedThreshold = max(25, min(90, decoded.overspeedThreshold))
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

enum TrackAccelState: Int, Equatable {
    case cruise = 0
    case surge = 1
    case launch = 2
    case overspeed = 3
}

struct TrackAccelSnapshot: Equatable {
    let state: TrackAccelState
    let frameIndex: Int
    let accelKmhPerSec: Double
    let launchPhase: Int
    let launchProgress: CGFloat
    let finishFrame: Int
    let finishSeconds: Double?
    let finishIsNewBest: Bool
}

struct TrackAccelAnimator {
    private var speedHistory: [Double] = []
    private var surgeConfirmCount = 0
    private var state: TrackAccelState = .cruise
    private var cycleFrame = 0
    private var launchStartedAt: TimeInterval?
    private var launchTick = 0
    private var finishRemaining = 0
    private var finishTick = 0
    private var finishSeconds: Double?
    private var finishIsNewBest = false
    private var wasBelowStandstill = true
    private(set) var bestSprint050: Double?

    mutating func resetSession() {
        speedHistory.removeAll()
        surgeConfirmCount = 0
        state = .cruise
        cycleFrame = 0
        launchStartedAt = nil
        launchTick = 0
        finishRemaining = 0
        finishTick = 0
        finishSeconds = nil
        finishIsNewBest = false
        wasBelowStandstill = true
    }

    mutating func resetRecords() {
        bestSprint050 = nil
        finishSeconds = nil
        finishIsNewBest = false
        finishRemaining = 0
    }

    mutating func step(speedKmh: Double, uptime: TimeInterval, overspeedThreshold: Int,
                       externalBest050: Double? = nil) -> TrackAccelSnapshot {
        if let ext = externalBest050 {
            if let cur = bestSprint050 { bestSprint050 = min(cur, ext) } else { bestSprint050 = ext }
        }
        let v = max(0, speedKmh)
        let prev300ms = speedHistory.count >= 3 ? speedHistory[speedHistory.count - 3] : (speedHistory.first ?? v)
        let accel = (v - prev300ms) / 0.3
        speedHistory.append(v)
        if speedHistory.count > 6 { speedHistory.removeFirst(speedHistory.count - 6) }
        if v <= 2.0 { wasBelowStandstill = true }

        if finishRemaining > 0 {
            let f = finishTick
            finishTick += 1
            finishRemaining -= 1
            if finishRemaining == 0 {
                state = v >= Double(overspeedThreshold) ? .overspeed : .cruise
                cycleFrame = 0
            }
            return TrackAccelSnapshot(state: .launch, frameIndex: f, accelKmhPerSec: accel,
                                      launchPhase: 4, launchProgress: 1.0, finishFrame: f,
                                      finishSeconds: finishSeconds, finishIsNewBest: finishIsNewBest)
        }

        if v >= Double(overspeedThreshold) {
            state = .overspeed
            cycleFrame = (cycleFrame + 1) % 5
            launchStartedAt = nil
            return TrackAccelSnapshot(state: .overspeed, frameIndex: cycleFrame, accelKmhPerSec: accel,
                                      launchPhase: 0, launchProgress: 0, finishFrame: 0,
                                      finishSeconds: nil, finishIsNewBest: false)
        }

        if state == .launch {
            if v >= 50.0 {
                let elapsed = max(0.5, uptime - (launchStartedAt ?? uptime))
                let isBest = bestSprint050.map { elapsed < $0 } ?? true
                if isBest { bestSprint050 = elapsed }
                finishSeconds = elapsed
                finishIsNewBest = isBest
                finishRemaining = 7
                finishTick = 1
                launchStartedAt = nil
                return TrackAccelSnapshot(state: .launch, frameIndex: 0, accelKmhPerSec: accel,
                                          launchPhase: 4, launchProgress: 1.0, finishFrame: 0,
                                          finishSeconds: elapsed, finishIsNewBest: isBest)
            } else if v < 1.0 && launchTick > 10 {
                state = .cruise
                launchStartedAt = nil
                cycleFrame = 0
            } else {
                let phase = min(3, launchTick)
                launchTick += 1
                return TrackAccelSnapshot(state: .launch, frameIndex: phase, accelKmhPerSec: accel,
                                          launchPhase: phase, launchProgress: CGFloat(min(1.0, v / 50.0)),
                                          finishFrame: 0, finishSeconds: nil, finishIsNewBest: false)
            }
        } else if wasBelowStandstill && v > 2.0 && accel >= 10.0 {
            wasBelowStandstill = false
            state = .launch
            launchStartedAt = uptime
            launchTick = 1
            return TrackAccelSnapshot(state: .launch, frameIndex: 0, accelKmhPerSec: accel,
                                      launchPhase: 0, launchProgress: CGFloat(min(1.0, v / 50.0)),
                                      finishFrame: 0, finishSeconds: nil, finishIsNewBest: false)
        }

        if state == .surge {
            if accel < 4.0 {
                state = .cruise
                surgeConfirmCount = 0
                cycleFrame = 0
            } else {
                cycleFrame = (cycleFrame + 1) % 6
            }
        } else if accel >= 8.0 {
            surgeConfirmCount += 1
            if surgeConfirmCount >= 2 {
                state = .surge
                cycleFrame = 0
            }
        } else {
            surgeConfirmCount = 0
            state = .cruise
            cycleFrame = (cycleFrame + 1) % 60
        }

        return TrackAccelSnapshot(state: state, frameIndex: cycleFrame, accelKmhPerSec: accel,
                                  launchPhase: 0, launchProgress: 0, finishFrame: 0,
                                  finishSeconds: nil, finishIsNewBest: false)
    }
}

/// Track Theme v5 renderer (Orbitron + custom/original FLOW logo + A/B boot animation + sequential entrance + full-bleed 4.3/5/6/7").
final class TrackDashboardRenderer {
    struct Frame {
        let profile: YadeaInstrumentProfile
        let config: TrackV4Config
        let anim: TrackAccelSnapshot
        let speed: Double?
        let displayedSpeed: String
        let scale: Int
        let distance: Double
        let elapsed: Int
        let average: Double
        let maximum: Double
        let sprint050: Double?
        let sprint030: Double?
        let liveG: Double
        let peakG: Double
        let whPerKm: Double?
        let battery: ANTBMSReading?
        let altitudeText: String?
        let headingText: String?
        let clockText: String
        let phoneBattery: Int
        let range: Double?
        let powerKW: Double?
        let currentA: Double?
        let weakGPS: Bool
        let guidance: AmapRideCue?
        let route: AmapRideMapSnapshot?
        let media: DashboardViewController.MediaSnapshot?
        let mediaLyric: String?
        let stopped: Bool
        let sparklineSamples: [CGFloat]
    }

    private struct StyledFont {
        let font: UIFont
        let obliqueness: CGFloat
        var ascender: CGFloat { font.ascender }
        var lineHeight: CGFloat { font.lineHeight }
    }

    private struct LayoutMetrics {
        let logicalWidth: CGFloat
        let scale: CGFloat
        let yOffset: CGFloat
        let hasLetterbox: Bool
        let hasPGearCutout: Bool
        let centerX: CGFloat
        let leftX: CGFloat
        let leftWidth: CGFloat
        let rightX: CGFloat
        let rightWidth: CGFloat
        let scaleBarWidth: CGFloat
        let bottomSlots: [(left: CGFloat, width: CGFloat, alignment: NSTextAlignment)]

        static func forProfile(_ profile: YadeaInstrumentProfile) -> LayoutMetrics {
            switch profile {
            case .fiveInch:
                return LayoutMetrics(
                    logicalWidth: 800, scale: 1.0, yOffset: 0,
                    hasLetterbox: true, hasPGearCutout: true,
                    centerX: 396,
                    leftX: 24, leftWidth: 212,
                    rightX: 556, rightWidth: 222,
                    scaleBarWidth: 260,
                    bottomSlots: [(24, 130, .left), (170, 130, .left), (500, 130, .right), (646, 130, .right)]
                )
            case .sixInch:
                return LayoutMetrics(
                    logicalWidth: 960, scale: 1.0, yOffset: -48,
                    hasLetterbox: false, hasPGearCutout: false,
                    centerX: 480,
                    leftX: 24, leftWidth: 274,
                    rightX: 662, rightWidth: 274,
                    scaleBarWidth: 290,
                    bottomSlots: [(24, 212, .left), (256, 212, .left), (492, 212, .right), (724, 212, .right)]
                )
            case .sevenInch:
                let s = CGFloat(profile.height) / 384.0
                let w = CGFloat(profile.width) / s
                return LayoutMetrics(
                    logicalWidth: w, scale: s, yOffset: -48,
                    hasLetterbox: false, hasPGearCutout: false,
                    centerX: w / 2,
                    leftX: 22, leftWidth: 244,
                    rightX: w - 22 - 246, rightWidth: 246,
                    scaleBarWidth: 276,
                    bottomSlots: [(22, 192, .left), (232, 192, .left), (w - 424, 192, .right), (w - 214, 192, .right)]
                )
            case .fourThreeInch:
                let s = CGFloat(profile.height) / 384.0
                let w = CGFloat(profile.width) / s
                return LayoutMetrics(
                    logicalWidth: w, scale: s, yOffset: -48,
                    hasLetterbox: false, hasPGearCutout: false,
                    centerX: w / 2,
                    leftX: 16, leftWidth: 184,
                    rightX: w - 16 - 190, rightWidth: 190,
                    scaleBarWidth: 214,
                    bottomSlots: [(16, 152, .left), (178, 152, .left), (w - 330, 152, .right), (w - 168, 152, .right)]
                )
            }
        }
    }

    private struct Palette {
        static let day = Palette(isLight: true)
        static let night = Palette(isLight: false)

        let isLight: Bool
        let background, ink, secondary, dim, red, warning, purple, mist, logoFirstBar, gold: UIColor
        let streak, barMid, middleRow, lastRow: UIColor
        let digits, overspeedDigits, glass: [UIColor]

        init(isLight: Bool) {
            self.isLight = isLight
            background = UIColor(rgb: isLight ? 0xEEF0F3 : 0x030304)
            ink = UIColor(rgb: isLight ? 0x0B0C0E : 0xFFFFFF)
            secondary = UIColor(rgb: isLight ? 0x4B515A : 0xA2A8B1)
            dim = UIColor(rgb: isLight ? 0x8F959E : 0x4C515A)
            red = UIColor(rgb: isLight ? 0xD90D00 : 0xFF1E0E)
            warning = isLight ? red : UIColor(rgb: 0xFF3B30)
            purple = UIColor(rgb: isLight ? 0x7B2FD9 : 0xA35FF0)
            logoFirstBar = UIColor(rgb: isLight ? 0x2B2F36 : 0xE8EAEE)
            gold = UIColor(rgb: isLight ? 0xC69300 : 0xFFD600)
            mist = UIColor(rgb: isLight ? 0x2B2F36 : 0xD9DCE2)
            streak = UIColor(rgb: isLight ? 0x282A30 : 0xFFEBE1)
            barMid = UIColor(rgb: isLight ? 0x6E1510 : 0xFFD5CF)
            middleRow = UIColor(rgb: isLight ? 0x2B2F36 : 0xE2E4E8)
            lastRow = UIColor(rgb: isLight ? 0x4B515A : 0xC9CCD2)
            digits = [ink, UIColor(rgb: isLight ? 0x1D2025 : 0xF2F3F5), UIColor(rgb: isLight ? 0x3A3F47 : 0xB9BEC7)]
            overspeedDigits = [UIColor(rgb: 0xFFD0CC), UIColor(rgb: 0xFF5A4A)]
            let opacity: CGFloat = isLight ? 0.95 : 0.86
            glass = [UIColor(rgb: isLight ? 0xFFFFFF : 0x1A1C21).withAlphaComponent(opacity),
                     UIColor(rgb: isLight ? 0xF2F3F6 : 0x0C0D0F).withAlphaComponent(opacity)]
        }
    }

    // MARK: - Orbitron Direct CGFont Loader (avoids shared Orbitron-Regular PostScript name collision)

    private static let orbitronBlackCGFont: CGFont? = loadBundledCGFont("Orbitron-Black")
    private static let orbitronBoldCGFont: CGFont? = loadBundledCGFont("Orbitron-Bold")

    private static func loadBundledCGFont(_ name: String) -> CGFont? {
        let url = Bundle.main.url(forResource: name, withExtension: "ttf")
            ?? Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
        guard let url, let provider = CGDataProvider(url: url as CFURL) else { return nil }
        return CGFont(provider)
    }

    private var blackFontCache: [Int: UIFont] = [:]
    private var boldFontCache: [Int: UIFont] = [:]

    private func orbitronBlack(_ size: CGFloat) -> UIFont {
        let key = Int((size * 10).rounded())
        if let cached = blackFontCache[key] { return cached }
        let font: UIFont
        if let cg = Self.orbitronBlackCGFont {
            font = CTFontCreateWithGraphicsFont(cg, size, nil, nil) as UIFont
        } else {
            font = .monospacedDigitSystemFont(ofSize: size, weight: .black)
        }
        blackFontCache[key] = font
        return font
    }

    private func orbitronBold(_ size: CGFloat) -> UIFont {
        let key = Int((size * 10).rounded())
        if let cached = boldFontCache[key] { return cached }
        let font: UIFont
        if let cg = Self.orbitronBoldCGFont {
            font = CTFontCreateWithGraphicsFont(cg, size, nil, nil) as UIFont
        } else {
            font = .monospacedDigitSystemFont(ofSize: size, weight: .bold)
        }
        boldFontCache[key] = font
        return font
    }

    // MARK: - Boot Animation & Stream Test State

    private static let bootTotalFrames = 55
    private static let bootEntranceStartFrame = 33
    private static let bootDirectSkip = 20

    private var bootStartedAt: TimeInterval?
    private var bootStartFrame: Int = 0
    private var activeBootMode: TrackBootMode = .lights
    private var streamTestUntil: TimeInterval = 0

    /// Current roll-up multiplier (0→1 during instrument entrance, 1.0 otherwise).
    private var countFactor: Double = 1.0
    /// Override logo center & scale during entrance fly-back.
    private var bootLogoTransform: (x: CGFloat, y: CGFloat, scale: CGFloat)?

    private var palette = Palette.night
    private let lanes: [(x: CGFloat, y: CGFloat, offset: CGFloat)] = (0..<44).map { index in
        let angle = CGFloat(index) / 44 * .pi * 2 + CGFloat(index * 37 % 11) / 11 * 0.05
        return (cos(angle), sin(angle) * 0.82, (CGFloat(index) * 0.618).truncatingRemainder(dividingBy: 1))
    }
    private var phase: CGFloat = 0
    private var lastUptime: TimeInterval?

    func triggerBootAnimation(mode: TrackBootMode, currentSpeedKmh: Double, forceFull: Bool = false) {
        if !forceFull && mode == .off {
            bootStartedAt = nil
            return
        }
        let chosenMode: TrackBootMode = (mode == .off) ? .lights : mode
        bootStartedAt = ProcessInfo.processInfo.systemUptime
        if !forceFull && currentSpeedKmh > 5.0 {
            // Mid-ride reconnect: play only the 2.2s instrument entrance
            activeBootMode = .lights
            bootStartFrame = Self.bootEntranceStartFrame
        } else {
            activeBootMode = chosenMode
            bootStartFrame = 0
        }
    }

    func stopBootAnimation() {
        bootStartedAt = nil
    }

    func cancelStreamTest() { streamTestUntil = 0 }

    func triggerStreamTest(duration: TimeInterval = 3.0) {
        streamTestUntil = ProcessInfo.processInfo.systemUptime + duration
    }

    func isAnimatingOrTesting(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        currentEffectiveBootFrame(at: now) != nil || now < streamTestUntil
    }

    func animationRenderToken(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> String {
        let bf = currentEffectiveBootFrame(at: now) ?? -1
        let st = now < streamTestUntil ? Int(((streamTestUntil - now) * 10).rounded()) : 0
        let flashBucket = Int(now / 0.2) % 2
        return "\(bf)|\(st)|\(flashBucket)"
    }

    private func currentEffectiveBootFrame(at now: TimeInterval) -> Int? {
        guard let started = bootStartedAt else { return nil }
        let totalLen = activeBootMode == .lights ? Self.bootTotalFrames : (Self.bootTotalFrames - Self.bootDirectSkip)
        let rawFrame = bootStartFrame + max(0, Int(floor((now - started) * 10.0)))
        if rawFrame >= totalLen {
            bootStartedAt = nil
            return nil
        }
        if activeBootMode == .lights || rawFrame < 5 {
            return rawFrame
        }
        return rawFrame + Self.bootDirectSkip
    }

    // MARK: - Main Render Entry

    func draw(in g: CGContext, frame: Frame, isLight: Bool, streamAlpha: CGFloat = 0) {
        let now = ProcessInfo.processInfo.systemUptime
        let delta = min(0.2, max(0, now - (lastUptime ?? now)))
        lastUptime = now

        let layout = LayoutMetrics.forProfile(frame.profile)
        let bounds = CGRect(x: 0, y: 0, width: layout.logicalWidth, height: 480)
        let effBootFrame = currentEffectiveBootFrame(at: now)

        g.saveGState()
        g.scaleBy(x: layout.scale, y: layout.scale)
        g.translateBy(x: 0, y: layout.yOffset)

        // Phase 1 of boot animation (0..<33): Lights / Direct ignition + Hyperspace tunnel
        if let ef = effBootFrame, ef < Self.bootEntranceStartFrame {
            palette = .night
            drawBootPre(g, bounds: bounds, layout: layout, frame: frame, ef: ef, glow: false)
            let bootGlow = renderBootBloomPlate(bounds: bounds, layout: layout, frame: frame, ef: ef)
            g.interpolationQuality = .high
            bootGlow.draw(in: bounds, blendMode: .plusLighter, alpha: 0.42 * 1.15)
            if layout.hasLetterbox {
                fill(g, CGRect(x: 0, y: 0, width: layout.logicalWidth, height: 48), .black)
                fill(g, CGRect(x: 0, y: 432, width: layout.logicalWidth, height: 48), .black)
            }
            g.restoreGState()
            return
        }

        palette = isLight ? .day : .night
        let tau: Double? = effBootFrame.map { Double($0 - Self.bootEntranceStartFrame) / 10.0 }
        let actualSpeed = frame.speed ?? 0
        let maxScaleDouble = Double(max(1, frame.scale))

        // Speedometer sweep during instrument entrance (0.2–0.9s sweep to max, 0.9–1.5s settle to actual)
        let effectiveSpeed: Double
        let effectiveDispSpeed: String
        let over: Bool
        if let tau {
            if tau < 0.9 {
                effectiveSpeed = maxScaleDouble * eInOut(seg(tau, 0.2, 0.9))
            } else {
                effectiveSpeed = maxScaleDouble + (actualSpeed - maxScaleDouble) * eOut(seg(tau, 0.9, 1.5))
            }
            effectiveDispSpeed = "\(Int(effectiveSpeed.rounded()))"
            over = false
            let m = CGFloat(eInOut(seg(tau, 0, 0.5)))
            let lBox = currentLogoBox(layout: layout)
            let bScale = bigLogoScale(for: lBox)
            let bCx = layout.logicalWidth / 2
            let bCy: CGFloat = 200
            bootLogoTransform = (
                x: bCx + (lBox.midX - bCx) * m,
                y: bCy + (lBox.midY - bCy) * m,
                scale: bScale + (1.0 - bScale) * m
            )
        } else {
            effectiveSpeed = actualSpeed
            if frame.stopped && frame.displayedSpeed == "--" {
                effectiveDispSpeed = "0"
            } else {
                effectiveDispSpeed = frame.displayedSpeed
            }
            over = actualSpeed > Double(frame.config.overspeedThreshold)
            bootLogoTransform = nil
        }

        let streamTesting = now < streamTestUntil
        let progress = CGFloat(min(1, max(0, effectiveSpeed / maxScaleDouble)))
        let stoppedNow = (tau == nil) ? (frame.stopped || effectiveSpeed < 1.0) : (effectiveSpeed < 1.0)
        let laneProgress: CGFloat = streamTesting ? 1.0 : (stoppedNow ? 0.0 : progress)
        // Preserve the independent boot sweep and the explicit three-second manual preview.
        // Compute one alpha for both the sharp strokes and the night bloom plate.
        let laneAlpha: CGFloat = (streamTesting || tau != nil) ? 1 : streamAlpha
        let shouldDrawLanes = streamTesting ||
            (frame.config.performanceMode && laneProgress > 0.001 && laneAlpha > 0.001)
        let closeTurn = (tau == nil) && frame.guidance != nil && frame.route?.nextManeuverMeters.map { $0 <= 100 } == true

        let boost: CGFloat = streamTesting ? 2.0 : (frame.anim.state == .launch ? 2.2 : (frame.anim.state == .surge ? 1.9 : 1.0))
        phase = (phase + CGFloat(delta) * (0.05 + 1.4 * laneProgress * boost)).truncatingRemainder(dividingBy: 1)

        let effects = frame.config.performanceMode || streamTesting

        let glow: UIImage? = (effects && !isLight)
            ? renderBloomPlate(bounds: bounds, layout: layout, frame: frame,
                               effectiveSpeed: effectiveSpeed, effectiveDispSpeed: effectiveDispSpeed,
                               progress: progress, laneProgress: laneProgress, drawLanesNow: shouldDrawLanes, laneAlpha: laneAlpha,
                               stoppedNow: stoppedNow, over: over, closeTurn: closeTurn, tau: tau, now: now)
            : nil

        fill(g, bounds, palette.background)
        let halo = UIColor(rgb: over ? 0xFF140E : (isLight ? 0xD90D00 : 0xFF2814))
        let surgeBoost: CGFloat = (shouldDrawLanes && tau == nil) ? 1 + 0.25 * laneAlpha : 1.0
        let haloStrength: CGFloat = (isLight ? 0.38 : 1.0) * surgeBoost
        radial(g, center: CGPoint(x: layout.centerX, y: 214), inner: 10, outer: max(360, layout.logicalWidth * 0.48),
               colors: [halo.withAlphaComponent(min(0.85, (0.16 + 0.22 * laneProgress) * haloStrength)),
                        UIColor(rgb: isLight ? 0xB80000 : 0x601607).withAlphaComponent(min(0.45, (0.08 + 0.11 * laneProgress) * haloStrength)), .clear],
               stops: [0, 0.4, 1])

        // Fix #1: Draw night edge vignette BEFORE drawLanes so outer streaks stay bright on 6-bit LCD!
        if !isLight {
            radial(g, center: CGPoint(x: layout.centerX, y: 214), inner: 200, outer: max(520, layout.logicalWidth * 0.65),
                   colors: [.clear, UIColor.black.withAlphaComponent(0.72)])
        }

        if shouldDrawLanes {
            drawLanes(g, bounds: bounds, layout: layout, laneProgress: laneProgress, over: over, anim: frame.anim, streamTesting: streamTesting, alpha: laneAlpha)
        }

        radial(g, center: CGPoint(x: layout.centerX, y: 220), inner: 45, outer: 125,
               colors: [palette.background.withAlphaComponent(0.72), palette.background.withAlphaComponent(0)])

        drawTop(g, layout: layout, frame: frame, progress: progress, stoppedNow: stoppedNow, now: now, glow: false)
        drawPanels(g, layout: layout, frame: frame, effectiveSpeed: effectiveSpeed, effectiveDispSpeed: effectiveDispSpeed,
                   progress: progress, over: over, closeTurn: closeTurn, tau: tau, glow: false)

        if let glow {
            g.interpolationQuality = .high
            glow.draw(in: bounds, blendMode: .plusLighter, alpha: 0.42)
        }

        // Transition flash at the start of instrument entrance (0..0.25s)
        if let tau, tau < 0.25 {
            let a = CGFloat(1.0 - tau / 0.25)
            radial(g, center: CGPoint(x: layout.logicalWidth / 2, y: 200), inner: 10, outer: max(460, layout.logicalWidth * 0.58),
                   colors: [UIColor(red: 1.0, green: 246 / 255, blue: 240 / 255, alpha: 0.75 * a),
                            UIColor(red: 1.0, green: 60 / 255, blue: 30 / 255, alpha: 0.35 * a),
                            .clear],
                   stops: [0, 0.35, 1])
        }

        bootLogoTransform = nil
        countFactor = 1.0

        if layout.hasLetterbox {
            fill(g, CGRect(x: 0, y: 0, width: layout.logicalWidth, height: 48), .black)
            fill(g, CGRect(x: 0, y: 432, width: layout.logicalWidth, height: 48), .black)
        }
        g.restoreGState()
    }

    // MARK: - Sequential Entrance Orchestrator

    private func drawPanels(_ g: CGContext, layout: LayoutMetrics, frame: Frame,
                            effectiveSpeed: Double, effectiveDispSpeed: String,
                            progress: CGFloat, over: Bool, closeTurn: Bool,
                            tau: Double?, glow: Bool) {
        guard let tau else {
            countFactor = 1.0
            drawLeft(g, layout: layout, frame: frame, glow: glow)
            drawRight(g, layout: layout, frame: frame, closeTurn: closeTurn, glow: glow)
            drawCenter(g, layout: layout, frame: frame, effectiveSpeed: effectiveSpeed, effectiveDispSpeed: effectiveDispSpeed,
                       progress: progress, over: over, closeTurn: closeTurn, glow: glow)
            if !glow {
                drawBottom(g, layout: layout, frame: frame)
            }
            return
        }

        let cx = layout.centerX
        // 1. Speed digits scale 0.8 -> 1.0 & fade in
        drawPiece(g, tau: tau, t0: 0.15, dur: 0.60,
                  clip: CGRect(x: cx - 160, y: 90, width: 324, height: 212),
                  pivot: CGPoint(x: cx, y: 205), dx: 0, dy: 0, s0: 0.8, countDur: nil) {
            drawCenter(g, layout: layout, frame: frame, effectiveSpeed: effectiveSpeed, effectiveDispSpeed: effectiveDispSpeed,
                       progress: progress, over: over, closeTurn: false, glow: glow)
        }
        // 2. Scale bar slides up from +24
        let sbClipW = max(324, layout.scaleBarWidth + 64)
        drawPiece(g, tau: tau, t0: 0.35, dur: 0.50,
                  clip: CGRect(x: cx - sbClipW / 2 + 2, y: 302, width: sbClipW, height: 50),
                  pivot: CGPoint(x: cx, y: 320), dx: 0, dy: 24, s0: 1.0, countDur: nil) {
            drawCenter(g, layout: layout, frame: frame, effectiveSpeed: effectiveSpeed, effectiveDispSpeed: effectiveDispSpeed,
                       progress: progress, over: over, closeTurn: false, glow: glow)
        }
        // 3. Left 3 rows slide in sequentially from -80, numbers roll 0 -> current over 1.0s
        for i in 0..<3 {
            drawPiece(g, tau: tau, t0: 0.30 + 0.12 * Double(i), dur: 0.55,
                      clip: CGRect(x: 0, y: 98 + 76 * CGFloat(i), width: layout.leftX + layout.leftWidth + 16, height: 76),
                      pivot: CGPoint(x: layout.leftX, y: 136 + 76 * CGFloat(i)), dx: -80, dy: 0, s0: 1.0, countDur: 1.0) {
                drawLeft(g, layout: layout, frame: frame, onlyRow: i, glow: glow)
            }
        }
        // 4. Right card slides in from +90, numbers roll 0 -> current over 1.0s
        drawPiece(g, tau: tau, t0: 0.60, dur: 0.55,
                  clip: CGRect(x: layout.rightX - 16, y: 88, width: layout.logicalWidth - (layout.rightX - 16), height: 252),
                  pivot: CGPoint(x: layout.rightX + layout.rightWidth / 2, y: 215), dx: 90, dy: 0, s0: 1.0, countDur: 1.0) {
            drawRight(g, layout: layout, frame: frame, closeTurn: false, glow: glow)
        }
        // 5. Bottom 4 items slide up sequentially from +44, numbers roll 0 -> current over 1.0s
        if !glow {
            for i in 0..<min(4, layout.bottomSlots.count) {
                let slot = layout.bottomSlots[i]
                drawPiece(g, tau: tau, t0: 0.85 + 0.10 * Double(i), dur: 0.50,
                          clip: CGRect(x: slot.left - 6, y: 350, width: slot.width + 12, height: 82),
                          pivot: CGPoint(x: slot.left + slot.width / 2, y: 395), dx: 0, dy: 44, s0: 1.0, countDur: 1.0) {
                    drawBottom(g, layout: layout, frame: frame, onlyIndex: i)
                }
            }
        }
    }

    private func drawPiece(_ g: CGContext, tau: Double, t0: Double, dur: Double,
                           clip: CGRect, pivot: CGPoint, dx: CGFloat, dy: CGFloat, s0: CGFloat,
                           countDur: Double?, body: () -> Void) {
        let p = (tau - t0) / dur
        guard p > 0 else { return }
        let sp = CGFloat(eOut(clamp01(p)))
        let sc = s0 + (1.0 - s0) * sp
        let alpha = CGFloat(clamp01(p * 4.0))

        g.saveGState()
        g.clip(to: clip)
        if alpha < 1.0 { g.setAlpha(alpha) }
        g.translateBy(x: pivot.x + dx * (1.0 - sp), y: pivot.y + dy * (1.0 - sp))
        g.scaleBy(x: sc, y: sc)
        g.translateBy(x: -pivot.x, y: -pivot.y)

        if let countDur {
            countFactor = eOut(clamp01((tau - t0) / countDur))
        } else {
            countFactor = 1.0
        }
        body()
        countFactor = 1.0
        g.restoreGState()
    }

    // MARK: - Boot Animation Pre-Entrance (Frames 0..<33)

    private func renderBootBloomPlate(bounds: CGRect, layout: LayoutMetrics, frame: Frame, ef: Int) -> UIImage {
        let half = CGSize(width: max(1, (bounds.width / 2).rounded()), height: 240)
        let quarter = CGSize(width: max(1, (bounds.width / 4).rounded()), height: 120)
        let eighth = CGSize(width: max(1, (bounds.width / 8).rounded()), height: 60)
        let sixteenth = CGSize(width: max(1, (bounds.width / 16).rounded()), height: 30)

        let plate = makeRenderer(half).image { context in
            let p = context.cgContext
            p.scaleBy(x: 0.5, y: 0.5)
            drawBootPre(p, bounds: bounds, layout: layout, frame: frame, ef: ef, glow: true)
        }
        let q = resize(plate, size: quarter)
        let e = resize(q, size: eighth)
        let s = resize(e, size: sixteenth)
        let b = resize(e, size: eighth, adding: s)
        return resize(q, size: quarter, adding: b)
    }

    private func drawBootPre(_ g: CGContext, bounds: CGRect, layout: LayoutMetrics, frame: Frame, ef: Int, glow: Bool) {
        let t = Double(ef) / 10.0
        let bCx = layout.logicalWidth / 2
        let bCy: CGFloat = 200

        if !glow {
            fill(g, bounds, UIColor(rgb: 0x020203))
        }

        if t < 2.5 {
            let isLights = activeBootMode == .lights
            let n = t >= 2.4 ? 0 : max(0, min(5, Int(floor((t - 0.6) / 0.3)) + 1))

            if !glow && isLights {
                // Subtle race-track stadium overhead ambiance + growing red light spill as pods ignite 1..5
                radial(g, center: CGPoint(x: bCx, y: 60), inner: 20, outer: max(460, layout.logicalWidth * 0.6),
                       colors: [UIColor.white.withAlphaComponent(0.05), .clear])
                if n > 0 {
                    radial(g, center: CGPoint(x: bCx, y: 245), inner: 20, outer: max(480, layout.logicalWidth * 0.62),
                           colors: [UIColor(red: 1, green: 26 / 255, blue: 12 / 255, alpha: 0.08 + 0.065 * CGFloat(n)),
                                    UIColor(red: 0.55, green: 0.03, blue: 0.01, alpha: 0.03 + 0.025 * CGFloat(n)),
                                    .clear],
                           stops: [0, 0.45, 1])
                }
            }

            let hw = CGFloat((isLights ? 310.0 : 250.0) * eOut(seg(t, 0, 0.5)))
            let ly: CGFloat = isLights ? 102 : 199
            let gw = CGFloat(310.0 * eOut(seg(t, 0.22, 0.68)))

            // Overhead FIA steel truss gantry beam (Mode A)
            if !glow && isLights && gw > 4 {
                let beamRect = CGRect(x: bCx - gw, y: 92, width: gw * 2, height: 20)
                gradient(g, beamRect, [UIColor(rgb: 0x22252C), UIColor(rgb: 0x111318), UIColor(rgb: 0x090A0D)],
                         from: CGPoint(x: bCx, y: 92), to: CGPoint(x: bCx, y: 112), stops: [0, 0.45, 1])
                // Diagonal truss struts clipped inside the gantry beam
                g.saveGState()
                g.clip(to: beamRect)
                g.setStrokeColor(UIColor.white.withAlphaComponent(0.06).cgColor)
                g.setLineWidth(1.5)
                var sx = bCx - gw
                while sx < bCx + gw {
                    g.move(to: CGPoint(x: sx, y: 112))
                    g.addLine(to: CGPoint(x: sx + 18, y: 92))
                    g.addLine(to: CGPoint(x: sx + 36, y: 112))
                    sx += 36
                }
                g.strokePath()
                g.restoreGState()
                // Top & bottom metallic rail edges (bottom edge reflects red light when pods are lit)
                fill(g, CGRect(x: bCx - gw, y: 92, width: gw * 2, height: 1.5), UIColor.white.withAlphaComponent(0.14))
                let bottomRailCol = n > 0
                    ? UIColor(red: 1, green: 60 / 255, blue: 40 / 255, alpha: 0.14 + 0.08 * CGFloat(n))
                    : UIColor.white.withAlphaComponent(0.08)
                fill(g, CGRect(x: bCx - gw, y: 110.5, width: gw * 2, height: 1.5), bottomRailCol)
            }

            if hw > 1 {
                let midColor = (n == 0 && t >= 2.4)
                    ? UIColor(red: 1, green: 30 / 255, blue: 14 / 255, alpha: 0.22)
                    : UIColor(rgb: 0xFF2A14)
                gradient(g, CGRect(x: bCx - hw, y: ly, width: hw * 2, height: 2.5),
                         [UIColor(red: 1, green: 30 / 255, blue: 14 / 255, alpha: 0), midColor, UIColor(red: 1, green: 30 / 255, blue: 14 / 255, alpha: 0)],
                         from: CGPoint(x: bCx - hw, y: ly), to: CGPoint(x: bCx + hw, y: ly), stops: [0, 0.5, 1])
                if t < 0.6 {
                    for sx in [bCx - hw, bCx + hw] {
                        if glow {
                            circle(g, center: CGPoint(x: sx, y: ly + 1.25), radius: 8, color: UIColor(rgb: 0xFF6A40))
                        } else {
                            circle(g, center: CGPoint(x: sx, y: ly + 1.25), radius: 3, color: .white)
                        }
                    }
                }
            }

            if isLights {
                // 5 FIA F1 Starting Light Pods (each pod: 2 dim upper reserve hoods + 2 high-power lower LED red start lamps)
                let pw: CGFloat = 80, pg: CGFloat = 24, py: CGFloat = 128, ph: CGFloat = 176
                let x0 = bCx - (5 * pw + 4 * pg) / 2
                for i in 0..<5 {
                    let app = CGFloat(eOut(seg(t, 0.28 + Double(i) * 0.05, 0.58 + Double(i) * 0.05)))
                    guard app > 0 else { continue }
                    let x = x0 + CGFloat(i) * (pw + pg)
                    let y = py - 20 * (1 - app)
                    let on = i < n
                    let after: CGFloat = (t >= 2.4 && t < 2.5) ? 0.14 : 0

                    g.saveGState()
                    g.setAlpha(app)
                    if !glow {
                        // Dual steel mounting brackets connecting pod to overhead gantry
                        fill(g, CGRect(x: x + 16, y: 112, width: 6, height: max(0, y - 112 + 3)), UIColor(rgb: 0x16181E))
                        fill(g, CGRect(x: x + pw - 22, y: 112, width: 6, height: max(0, y - 112 + 3)), UIColor(rgb: 0x16181E))
                        fill(g, CGRect(x: x + 17, y: 112, width: 1.5, height: max(0, y - 112)), UIColor.white.withAlphaComponent(0.10))
                        fill(g, CGRect(x: x + pw - 21, y: 112, width: 1.5, height: max(0, y - 112)), UIColor.white.withAlphaComponent(0.10))

                        // Pod carbon/matte-aluminum housing with subtle chamfered corners
                        let podRect = CGRect(x: x, y: y, width: pw, height: ph)
                        let podPath = UIBezierPath(roundedRect: podRect, cornerRadius: 10).cgPath
                        g.saveGState()
                        g.addPath(podPath)
                        g.clip()
                        linear(g, [UIColor(rgb: 0x20232A), UIColor(rgb: 0x101216), UIColor(rgb: 0x090A0D)],
                               from: CGPoint(x: x, y: y), to: CGPoint(x: x, y: y + ph), stops: [0, 0.45, 1])
                        // Red edge spill on lower housing when lit
                        if on {
                            radial(g, center: CGPoint(x: x + pw / 2, y: y + 130), inner: 10, outer: 72,
                                   colors: [UIColor(red: 1, green: 30 / 255, blue: 14 / 255, alpha: 0.24), .clear])
                        }
                        g.restoreGState()

                        g.addPath(podPath)
                        g.setStrokeColor((on ? UIColor(red: 1, green: 90 / 255, blue: 70 / 255, alpha: 0.30) : UIColor.white.withAlphaComponent(0.10)).cgColor)
                        g.setLineWidth(1.5)
                        g.strokePath()

                        // Divider between upper FIA reserve lamps and lower main start lamps
                        fill(g, CGRect(x: x + 10, y: y + 83, width: pw - 20, height: 1.5), UIColor.white.withAlphaComponent(0.08))
                        // Tiny corner bolts
                        for (bx, by) in [(x + 7, y + 7), (x + pw - 7, y + 7), (x + 7, y + ph - 7), (x + pw - 7, y + ph - 7)] {
                            circle(g, center: CGPoint(x: bx, y: by), radius: 1.5, color: UIColor.white.withAlphaComponent(0.16))
                        }

                        // Upper 2 FIA reserve/status lamp hoods (unlit during start countdown, iconic F1 silhouette)
                        drawReserveLamp(g, x: x + pw / 2, y: y + 26, r: 11.5)
                        drawReserveLamp(g, x: x + pw / 2, y: y + 60, r: 11.5)
                    }

                    // Lower 2 high-intensity LED F1 start lamps
                    drawStartLamp(g, x: x + pw / 2, y: y + 111, r: 17.5, on: on, after: after, glow: glow)
                    drawStartLamp(g, x: x + pw / 2, y: y + 151, r: 17.5, on: on, after: after, glow: glow)
                    g.restoreGState()
                }
            } else {
                // Mode B (direct): central energy core
                let k = CGFloat(seg(t, 0.1, 0.5))
                if glow {
                    circle(g, center: CGPoint(x: bCx, y: 200), radius: 10 + 30 * k, color: UIColor(rgb: 0xFF3A1C))
                } else {
                    radial(g, center: CGPoint(x: bCx, y: 200), inner: 2, outer: 40 + 160 * k,
                           colors: [UIColor(red: 1, green: 240 / 255, blue: 230 / 255, alpha: 0.9 * k),
                                    UIColor(red: 1, green: 40 / 255, blue: 16 / 255, alpha: 0.5 * k),
                                    .clear],
                           stops: [0, 0.3, 1])
                }
            }
            return
        }

        // Lights out! Hyperspace tunnel + Logo rush (t in 2.5..3.3)
        let u = seg(t, 2.5, 3.3)
        let cx = bCx
        let cy = bCy + 6
        let fl = CGFloat(1.0 - seg(u, 0, 0.4))
        if !glow {
            radial(g, center: CGPoint(x: cx, y: cy), inner: 10, outer: max(460, layout.logicalWidth * 0.58),
                   colors: [UIColor(red: 1, green: 236 / 255, blue: 226 / 255, alpha: 0.55 * fl),
                            UIColor(red: 1, green: 40 / 255, blue: 16 / 255, alpha: 0.18 + 0.22 * fl),
                            .clear],
                   stops: [0, 0.25, 1])
        }

        let inten = CGFloat((0.45 + 0.55 * eOut(seg(u, 0, 0.2))) * (1.0 - 0.3 * seg(u, 0.75, 1.0)))
        let maxR = max(720, layout.logicalWidth * 0.9)
        g.setLineCap(.round)
        for i in 0..<96 {
            let ang = CGFloat(detRnd(i)) * .pi * 2
            let ca = cos(ang), sa = sin(ang) * 0.82
            let kind = detRnd(i + 500)
            if glow && kind < 0.3 { continue }
            for j in 0..<2 {
                let p = CGFloat((detRnd(i + 900) + Double(j) * 0.5 + Double(ef) * 0.23).truncatingRemainder(dividingBy: 1.0))
                let pe = p * p
                let r1 = 50 + maxR * pe
                let len = (90 + 440 * pe) * inten
                let r0 = max(30, r1 - len)
                let a = min(1.0, (0.15 + 0.85 * p) * inten)
                let col: UIColor
                if kind < 0.55 {
                    col = UIColor(red: 1, green: 236 / 255, blue: 226 / 255, alpha: a)
                } else if kind < 0.85 {
                    col = UIColor(red: 1, green: (40 + 60 * pe) / 255, blue: 20 / 255, alpha: a)
                } else {
                    col = UIColor(red: 163 / 255, green: 95 / 255, blue: 240 / 255, alpha: a)
                }
                g.setStrokeColor(col.cgColor)
                g.setLineWidth(0.8 + 5.0 * pe)
                g.move(to: CGPoint(x: cx + ca * r0, y: cy + sa * r0))
                g.addLine(to: CGPoint(x: cx + ca * r1, y: cy + sa * r1))
                g.strokePath()
            }
        }

        if !glow {
            radial(g, center: CGPoint(x: cx, y: cy), inner: 30, outer: 250,
                   colors: [UIColor(red: 2 / 255, green: 2 / 255, blue: 3 / 255, alpha: 0.78), .clear])
        } else {
            // Keep center clear of tunnel streak bloom so logo pops crisply
            g.saveGState()
            g.setBlendMode(.destinationOut)
            radial(g, center: CGPoint(x: cx, y: cy), inner: 30, outer: 220,
                   colors: [UIColor.black.withAlphaComponent(0.75), .clear])
            g.restoreGState()
        }

        let lBox = currentLogoBox(layout: layout)
        let bScale = bigLogoScale(for: lBox)
        let si = CGFloat(eOut(seg(u, 0, 0.3)))
        let s = bScale * (1.0 + 1.5 * (1.0 - si))
        let shakes: [(CGFloat, CGFloat)] = [(7, -5), (-5, 4), (3, -2)]
        let sh = (ef >= 25 && ef < 28) ? shakes[ef - 25] : (0, 0)

        if si < 1.0 {
            for k in [3, 2, 1] {
                let kf = CGFloat(k)
                drawLogoAt(g, layout: layout,
                           cx: cx + sh.0, cy: bCy + sh.1,
                           scale: s * (1.0 + 0.22 * kf * (1.0 - si)),
                           alpha: 0.22 / kf, glow: glow)
            }
        }
        drawLogoAt(g, layout: layout,
                   cx: cx + sh.0, cy: bCy + sh.1, scale: s, alpha: 1.0, glow: glow)

        // Mode A only: red speed underline sweeps below logo
        if u > 0.35 && activeBootMode == .lights {
            let a = CGFloat(eOut(seg(u, 0.35, 0.7)))
            slant(g, CGRect(x: cx - 110, y: 262, width: 220 * a, height: 4), skew: 3, color: UIColor(rgb: 0xFF1E0E))
        }
    }

    private func drawReserveLamp(_ g: CGContext, x: CGFloat, y: CGFloat, r: CGFloat) {
        let center = CGPoint(x: x, y: y)
        // Deep visor hood bezel
        circle(g, center: CGPoint(x: x, y: y - 1.5), radius: r + 3.5, color: UIColor(rgb: 0x050608))
        circle(g, center: center, radius: r + 2, color: UIColor(rgb: 0x0B0C10))
        // Dark smoked lens
        g.saveGState()
        g.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        g.clip()
        if let grad = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [UIColor(rgb: 0x1E222B).cgColor, UIColor(rgb: 0x0E1015).cgColor, UIColor(rgb: 0x060709).cgColor] as CFArray,
            locations: [0, 0.55, 1]
        ) {
            g.drawRadialGradient(grad,
                                 startCenter: CGPoint(x: x - r * 0.25, y: y - r * 0.3), startRadius: 1,
                                 endCenter: center, endRadius: r,
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        g.restoreGState()
        // Subtle metallic rim + upper visor arc
        g.setStrokeColor(UIColor.white.withAlphaComponent(0.08).cgColor)
        g.setLineWidth(1)
        g.strokeEllipse(in: CGRect(x: x - r - 1.5, y: y - r - 1.5, width: (r + 1.5) * 2, height: (r + 1.5) * 2))
        circle(g, center: CGPoint(x: x - r * 0.32, y: y - r * 0.35), radius: r * 0.18,
               color: UIColor.white.withAlphaComponent(0.08))
    }

    private func drawStartLamp(_ g: CGContext, x: CGFloat, y: CGFloat, r: CGFloat, on: Bool, after: CGFloat, glow: Bool) {
        let center = CGPoint(x: x, y: y)
        if glow {
            if on {
                // Strong stadium bloom + horizontal anamorphic lens flare streak
                circle(g, center: center, radius: r * 1.45, color: UIColor(rgb: 0xFF2812))
                gradient(g, CGRect(x: x - r * 3.8, y: y - 2.5, width: r * 7.6, height: 5),
                         [UIColor(red: 1, green: 60 / 255, blue: 30 / 255, alpha: 0),
                          UIColor(red: 1, green: 150 / 255, blue: 120 / 255, alpha: 0.72),
                          UIColor(red: 1, green: 60 / 255, blue: 30 / 255, alpha: 0)],
                         from: CGPoint(x: x - r * 3.8, y: y), to: CGPoint(x: x + r * 3.8, y: y), stops: [0, 0.5, 1])
            } else if after > 0 {
                circle(g, center: center, radius: r * 1.05, color: UIColor(red: 1, green: 30 / 255, blue: 14 / 255, alpha: after * 0.85))
            }
            return
        }

        // Recessed visor hood (darker upper rim creates real 3D sun-hood overhang)
        circle(g, center: CGPoint(x: x, y: y - 2), radius: r + 4.5, color: UIColor(rgb: 0x040406))
        circle(g, center: center, radius: r + 2.5, color: UIColor(rgb: 0x0C0D10))
        g.setStrokeColor((on ? UIColor(red: 1, green: 90 / 255, blue: 60 / 255, alpha: 0.45) : UIColor.white.withAlphaComponent(0.09)).cgColor)
        g.setLineWidth(1.2)
        g.strokeEllipse(in: CGRect(x: x - r - 2.5, y: y - r - 2.5, width: (r + 2.5) * 2, height: (r + 2.5) * 2))

        if on {
            // Wide volumetric stadium red spill
            radial(g, center: center, inner: r * 0.4, outer: r * 4.2,
                   colors: [UIColor(red: 1, green: 36 / 255, blue: 14 / 255, alpha: 0.36),
                            UIColor(red: 1, green: 20 / 255, blue: 8 / 255, alpha: 0.12),
                            .clear],
                   stops: [0, 0.4, 1])
            // High-intensity LED lamp disc
            g.saveGState()
            g.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            g.clip()
            if let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [UIColor(rgb: 0xFFF9F4).cgColor, UIColor(rgb: 0xFF6B42).cgColor,
                         UIColor(rgb: 0xFF1A08).cgColor, UIColor(rgb: 0x7D0500).cgColor] as CFArray,
                locations: [0, 0.28, 0.66, 1]
            ) {
                g.drawRadialGradient(grad,
                                     startCenter: CGPoint(x: x, y: y), startRadius: 1,
                                     endCenter: center, endRadius: r,
                                     options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            // Individual high-power FIA LED emitter dots (1 center + 6 inner ring + 12 outer ring)
            circle(g, center: center, radius: 2.4, color: UIColor.white.withAlphaComponent(0.95))
            for k in 0..<6 {
                let a = CGFloat(k) * .pi / 3
                circle(g, center: CGPoint(x: x + cos(a) * r * 0.36, y: y + sin(a) * r * 0.36),
                       radius: 2.0, color: UIColor(rgb: 0xFFF0E6).withAlphaComponent(0.90))
            }
            for k in 0..<12 {
                let a = CGFloat(k) * .pi / 6 + .pi / 12
                circle(g, center: CGPoint(x: x + cos(a) * r * 0.72, y: y + sin(a) * r * 0.72),
                       radius: 1.7, color: UIColor(rgb: 0xFFB59E).withAlphaComponent(0.75))
            }
            g.restoreGState()

            // Crisp anamorphic horizontal lens flare across the lit lamp
            gradient(g, CGRect(x: x - r * 3.4, y: y - 1.5, width: r * 6.8, height: 3),
                     [UIColor(red: 1, green: 80 / 255, blue: 50 / 255, alpha: 0),
                      UIColor(red: 1, green: 235 / 255, blue: 225 / 255, alpha: 0.85),
                      UIColor(red: 1, green: 80 / 255, blue: 50 / 255, alpha: 0)],
                     from: CGPoint(x: x - r * 3.4, y: y), to: CGPoint(x: x + r * 3.4, y: y), stops: [0, 0.5, 1])
        } else {
            // Unlit smoked red lens with faint unpowered LED matrix dots
            g.saveGState()
            g.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            g.clip()
            if let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [UIColor(rgb: 0x2F0B08).cgColor, UIColor(rgb: 0x160504).cgColor, UIColor(rgb: 0x090707).cgColor] as CFArray,
                locations: [0, 0.55, 1]
            ) {
                g.drawRadialGradient(grad,
                                     startCenter: CGPoint(x: x - r * 0.25, y: y - r * 0.3), startRadius: 1,
                                     endCenter: center, endRadius: r,
                                     options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            // Faint unlit LED matrix texture
            for k in 0..<6 {
                let a = CGFloat(k) * .pi / 3
                circle(g, center: CGPoint(x: x + cos(a) * r * 0.36, y: y + sin(a) * r * 0.36),
                       radius: 1.4, color: UIColor(rgb: 0x4A1410).withAlphaComponent(0.55))
            }
            for k in 0..<12 {
                let a = CGFloat(k) * .pi / 6 + .pi / 12
                circle(g, center: CGPoint(x: x + cos(a) * r * 0.72, y: y + sin(a) * r * 0.72),
                       radius: 1.2, color: UIColor(rgb: 0x3A100C).withAlphaComponent(0.45))
            }
            g.restoreGState()
            if after > 0 {
                circle(g, center: center, radius: r * 0.85, color: UIColor(red: 1, green: 36 / 255, blue: 16 / 255, alpha: after))
            }
            circle(g, center: CGPoint(x: x - r * 0.32, y: y - r * 0.38), radius: r * 0.2,
                   color: UIColor.white.withAlphaComponent(0.09))
        }
    }

    // MARK: - Night Multi-Pass Bloom

    private func renderBloomPlate(bounds: CGRect, layout: LayoutMetrics, frame: Frame,
                                  effectiveSpeed: Double, effectiveDispSpeed: String,
                                  progress: CGFloat, laneProgress: CGFloat, drawLanesNow: Bool, laneAlpha: CGFloat,
                                  stoppedNow: Bool, over: Bool, closeTurn: Bool,
                                  tau: Double?, now: TimeInterval) -> UIImage {
        let half = CGSize(width: max(1, (bounds.width / 2).rounded()), height: 240)
        let quarter = CGSize(width: max(1, (bounds.width / 4).rounded()), height: 120)
        let eighth = CGSize(width: max(1, (bounds.width / 8).rounded()), height: 60)
        let sixteenth = CGSize(width: max(1, (bounds.width / 16).rounded()), height: 30)
        let streamTesting = now < streamTestUntil

        let plate = makeRenderer(half).image { context in
            let p = context.cgContext
            p.scaleBy(x: 0.5, y: 0.5)
            if drawLanesNow {
                drawLanes(p, bounds: bounds, layout: layout, laneProgress: laneProgress, over: over, anim: frame.anim, streamTesting: streamTesting, alpha: laneAlpha)
                p.saveGState()
                p.setBlendMode(.destinationOut)
                radial(p, center: CGPoint(x: layout.centerX, y: 220), inner: 45, outer: 120,
                       colors: [UIColor.black.withAlphaComponent(0.70), .clear])
                p.restoreGState()
            }
            drawTop(p, layout: layout, frame: frame, progress: progress, stoppedNow: stoppedNow, now: now, glow: true)
            drawPanels(p, layout: layout, frame: frame, effectiveSpeed: effectiveSpeed, effectiveDispSpeed: effectiveDispSpeed,
                       progress: progress, over: over, closeTurn: closeTurn, tau: tau, glow: true)
        }
        let q = resize(plate, size: quarter)
        let e = resize(q, size: eighth)
        let s = resize(e, size: sixteenth)
        let b = resize(e, size: eighth, adding: s)
        return resize(q, size: quarter, adding: b)
    }

    // MARK: - Radial Light Streaks (Fix #1: brighter orange-red, min alpha ~0.35, min width 2px, White/Red/Purple only)

    private func drawLanes(_ g: CGContext, bounds: CGRect, layout: LayoutMetrics,
                           laneProgress: CGFloat, over: Bool, anim: TrackAccelSnapshot, streamTesting: Bool, alpha: CGFloat) {
        g.saveGState()
        g.clip(to: bounds)
        g.setLineCap(.round)
        let surge = streamTesting || anim.state == .surge || anim.state == .launch
        for (index, lane) in lanes.enumerated() {
            for tail in 0..<3 {
                let position = (phase + lane.offset + CGFloat(tail) / 3).truncatingRemainder(dividingBy: 1)
                let depth = position * position
                let outer = 95 + max(480, layout.logicalWidth * 0.65) * depth
                let boostLen: CGFloat = (surge && index % 2 == 1) ? 1.45 : 1.0
                let length = (18 + 150 * laneProgress) * (0.28 + depth) * boostLen
                let inner = max(85, outer - length)

                let baseOpacity: CGFloat
                if laneProgress > 0.001 {
                    baseOpacity = min(1.0, max(0.42, (0.42 + 0.58 * depth) * (0.60 + 0.40 * laneProgress)))
                } else {
                    baseOpacity = 0.16 + 0.30 * depth
                }
                let opacity = alpha * baseOpacity * (palette.isLight ? 0.68 : 1.0)

                // Strict 3-color racing palette: White / Bright Orange-Red / Purple (no cyan)
                let color: UIColor
                if index.isMultiple(of: 7) {
                    color = palette.streak
                } else if index % 5 == 2 {
                    color = palette.purple
                } else if palette.isLight {
                    color = UIColor(red: 0.88, green: over ? 0.03 : (0.10 + 0.12 * depth), blue: 0.02, alpha: 1)
                } else {
                    color = UIColor(red: 1.0, green: ((over ? 34 : 68) + 52 * depth) / 255.0, blue: 0.11, alpha: 1)
                }

                g.setStrokeColor(color.withAlphaComponent(opacity).cgColor)
                let widthBoost: CGFloat = (surge && index % 2 == 1) ? 1.25 : 1.0
                g.setLineWidth(max(2.2, (2.2 + 4.4 * depth) * (palette.isLight ? 1.15 : 1.0) * widthBoost))
                g.move(to: CGPoint(x: layout.centerX + lane.x * inner, y: 214 + lane.y * inner))
                g.addLine(to: CGPoint(x: layout.centerX + lane.x * outer, y: 214 + lane.y * outer))
                g.strokePath()
            }
        }
        g.restoreGState()
    }

    // MARK: - Top Row: F1 Logo + 12-Segment Shift Lights + GPS Weak Badge

    private func currentLogoBox(layout: LayoutMetrics) -> CGRect {
        CGRect(x: layout.leftX, y: 72, width: 82, height: 24)
    }

    private func bigLogoScale(for box: CGRect) -> CGFloat {
        min(2.6, 500.0 / max(1, box.width))
    }

    private func drawLogo(_ g: CGContext, layout: LayoutMetrics, glow: Bool) {
        drawF1Logo(g, in: CGRect(x: layout.leftX, y: 72, width: 82, height: 24),
                   color: glow ? palette.red.withAlphaComponent(0.9) : palette.red)
    }

    private func drawF1Logo(_ g: CGContext, in rect: CGRect, color: UIColor) {
        g.saveGState()
        g.translateBy(x: rect.minX, y: rect.minY)
        g.scaleBy(x: rect.width / 120.0, y: rect.height / 36.0)
        g.setFillColor(color.cgColor)

        let upper = CGMutablePath()
        upper.move(to: CGPoint(x: 0, y: 36))
        upper.addLine(to: CGPoint(x: 24, y: 12))
        upper.addQuadCurve(to: CGPoint(x: 48, y: 2), control: CGPoint(x: 34, y: 2))
        upper.addLine(to: CGPoint(x: 96, y: 2))
        upper.addLine(to: CGPoint(x: 86, y: 12))
        upper.addLine(to: CGPoint(x: 49, y: 12))
        upper.addQuadCurve(to: CGPoint(x: 34, y: 18), control: CGPoint(x: 40, y: 12))
        upper.addLine(to: CGPoint(x: 16, y: 36))
        upper.closeSubpath()
        g.addPath(upper)
        g.fillPath()

        let lower = CGMutablePath()
        lower.move(to: CGPoint(x: 21, y: 36))
        lower.addLine(to: CGPoint(x: 37, y: 20))
        lower.addQuadCurve(to: CGPoint(x: 50, y: 15), control: CGPoint(x: 42, y: 15))
        lower.addLine(to: CGPoint(x: 82, y: 15))
        lower.addLine(to: CGPoint(x: 73, y: 24))
        lower.addLine(to: CGPoint(x: 51, y: 24))
        lower.addQuadCurve(to: CGPoint(x: 44, y: 27), control: CGPoint(x: 46, y: 24))
        lower.addLine(to: CGPoint(x: 35, y: 36))
        lower.closeSubpath()
        g.addPath(lower)
        g.fillPath()

        let one = CGMutablePath()
        one.move(to: CGPoint(x: 72, y: 36))
        one.addLine(to: CGPoint(x: 106, y: 2))
        one.addLine(to: CGPoint(x: 120, y: 2))
        one.addLine(to: CGPoint(x: 86, y: 36))
        one.closeSubpath()
        g.addPath(one)
        g.fillPath()

        g.restoreGState()
    }

    private func drawLogoAt(_ g: CGContext, layout: LayoutMetrics,
                            cx: CGFloat, cy: CGFloat, scale: CGFloat, alpha: CGFloat, glow: Bool) {
        let box = currentLogoBox(layout: layout)
        g.saveGState()
        if alpha < 1.0 { g.setAlpha(alpha) }
        g.translateBy(x: cx - scale * box.midX, y: cy - scale * box.midY)
        g.scaleBy(x: scale, y: scale)
        drawLogo(g, layout: layout, glow: glow)
        g.restoreGState()
    }

    private func drawTop(_ g: CGContext, layout: LayoutMetrics, frame: Frame,
                         progress: CGFloat, stoppedNow: Bool, now: TimeInterval, glow: Bool) {
        if let tf = bootLogoTransform {
            drawLogoAt(g, layout: layout,
                       cx: tf.x, cy: tf.y, scale: tf.scale, alpha: 1.0, glow: glow)
        } else {
            drawLogo(g, layout: layout, glow: glow)
        }

        // Item #2 & #8: 12 shift lights: White 4 -> Red 4 -> Purple 3, 12th level flashes all red (0.4s period).
        // Stopped = all off (lit = 0). Overspeed NO LONGER forces shift lights red!
        let n = 12
        let lit = stoppedNow ? 0 : Int((progress * CGFloat(n)).rounded())
        let allRed = lit >= n
        let flashOff = allRed && (Int(now / 0.2) % 2 == 1)

        for index in 0..<n {
            let color = allRed ? palette.warning : (index < 4 ? palette.mist : (index < 8 ? palette.red : palette.purple))
            let on = index < lit && !flashOff
            if glow && !on { continue }
            slant(g, CGRect(x: layout.centerX - 117.5 + 20 * CGFloat(index), y: 78, width: 15, height: 9), skew: 4,
                  color: on ? color : palette.ink.withAlphaComponent(0.09))
        }

        if frame.weakGPS && !glow && bootLogoTransform == nil {
            let wx = layout.logicalWidth - 150
            slant(g, CGRect(x: wx, y: 73, width: 128, height: 22), skew: 6, color: palette.red.withAlphaComponent(0.18))
            g.setFillColor(palette.warning.cgColor)
            g.fillEllipse(in: CGRect(x: wx + 14, y: 80, width: 8, height: 8))
            text("GPS 信号弱", x: wx + 30, baseline: 90, font: zh(14, weight: .bold), color: palette.warning)
        }
    }

    // MARK: - Center Speed & Scale (Fix #2: no parked page; Fix #3: day overspeed red badge instead of red digits)

    private func drawCenter(_ g: CGContext, layout: LayoutMetrics, frame: Frame,
                            effectiveSpeed: Double, effectiveDispSpeed: String,
                            progress: CGFloat, over: Bool, closeTurn: Bool, glow: Bool) {
        let cx = layout.centerX
        if closeTurn, let guidance = frame.guidance {
            let distance = distanceParts(guidance.distance)
            let distanceFont = hero(84)
            let distanceSize = min(84, 154 * 84 / max(1, width(distance.value, distanceFont)))
            symbol(guidance.symbol, in: CGRect(x: cx - 144, y: 145, width: 115, height: 105),
                   color: glow ? palette.red.withAlphaComponent(0.75) : palette.ink, size: 90)
            if !glow {
                value(distance.value, unit: distance.unit, x: cx - 16, baseline: 236, size: distanceSize, font: hero)
                fitted(guidance.title + " · " + guidance.detail, rect: CGRect(x: cx - 150, y: 263, width: 300, height: 28),
                       font: .systemFont(ofSize: 22, weight: .bold), alignment: .center)
                value(effectiveDispSpeed, unit: "公里/时", x: cx, baseline: 322, size: 24,
                      color: over ? palette.warning : palette.secondary, alignment: .center)
            }
            return
        }

        if !glow && bootLogoTransform == nil && frame.config.performanceMode
            && frame.anim.state == .launch && frame.anim.launchPhase == 4,
           let sec = frame.anim.finishSeconds {
            let capRect = CGRect(x: cx - 74, y: 102, width: 148, height: 26)
            slant(g, capRect, skew: 6, color: UIColor(rgb: 0x101319).withAlphaComponent(0.92))
            text(String(format: "0–50  %.1fs", sec), x: cx + 3, baseline: 121, font: upright(15),
                 color: frame.anim.finishIsNewBest ? palette.gold : .white, alignment: .center)
        }

        let maxHero: CGFloat = layout.logicalWidth < 720 ? 142 : 168
        let font = hero(min(maxHero, 300 * maxHero / max(1, width(effectiveDispSpeed, hero(maxHero)))))
        if glow {
            text(effectiveDispSpeed, x: cx, baseline: 266, font: font,
                 color: palette.red.withAlphaComponent(over ? 0.95 : 0.7), alignment: .center)
        } else {
            gradientSpeed(g, cx: cx, speed: effectiveDispSpeed, font: font, over: over)
            text("公里/时", x: cx - 22, baseline: 290, font: zh(16, weight: .semibold), color: palette.secondary)
        }

        if over && palette.isLight {
            if !glow {
                slant(g, CGRect(x: cx - 104, y: 276, width: 64, height: 20), skew: 6, color: palette.red)
                text("超速", x: cx - 69, baseline: 291, font: zh(13, weight: .heavy), color: .white, alignment: .center)
            }
        } else {
            slant(g, CGRect(x: cx - 96, y: 280, width: 64, height: 6), skew: 3, color: palette.red)
        }

        drawScale(g, layout: layout, frame: frame, effectiveSpeed: effectiveSpeed, progress: progress, over: over, glow: glow)
    }

    private func gradientSpeed(_ g: CGContext, cx: CGFloat, baseline: CGFloat = 266, speed: String, font: StyledFont, over: Bool) {
        let size = CGSize(width: 320, height: ceil(font.lineHeight + 14))
        let useOverspeedColors = over && !palette.isLight
        let image = makeRenderer(size).image { output in
            text(speed, x: size.width / 2, baseline: font.ascender + 4, font: font, color: .white, alignment: .center)
            let mask = output.cgContext
            mask.setBlendMode(.sourceIn)
            let colors = useOverspeedColors ? palette.overspeedDigits : palette.digits
            linear(mask, colors, from: .zero, to: CGPoint(x: 0, y: size.height), stops: useOverspeedColors ? nil : [0, 0.55, 1])
        }
        image.draw(at: CGPoint(x: cx - size.width / 2, y: baseline - font.ascender - 4))
    }

    private func drawScale(_ g: CGContext, layout: LayoutMetrics, frame: Frame,
                           effectiveSpeed: Double, progress: CGFloat, over: Bool, glow: Bool) {
        let barWidth = layout.scaleBarWidth
        let x = layout.centerX - barWidth / 2
        let y: CGFloat = 304
        let filled = CGRect(x: x, y: y, width: max(2, barWidth * progress), height: 6)
        if glow {
            fill(g, filled, over || progress > 0.75 ? palette.red : palette.ink.withAlphaComponent(0.6))
        } else {
            fill(g, CGRect(x: x, y: y, width: barWidth, height: 6), palette.ink.withAlphaComponent(0.10))
            if over {
                fill(g, filled, palette.warning)
            } else {
                gradient(g, filled, [palette.ink, palette.barMid, palette.red], from: CGPoint(x: x, y: y),
                         to: CGPoint(x: x + barWidth, y: y), stops: [0, 0.7, 1])
            }
            if bootLogoTransform == nil && frame.config.overspeedThreshold <= frame.scale {
                let limitX = x + barWidth * CGFloat(frame.config.overspeedThreshold) / CGFloat(frame.scale)
                fill(g, CGRect(x: limitX - 3, y: y - 8, width: 6, height: 22), palette.warning)
            }
            for tick in stride(from: 0, through: frame.scale, by: frame.scale <= 25 ? 5 : 10) {
                let tickX = x + barWidth * CGFloat(tick) / CGFloat(frame.scale)
                let passed = Double(tick) <= effectiveSpeed
                fill(g, CGRect(x: tickX.rounded() - 1, y: y + 10, width: 2, height: 6), palette.ink.withAlphaComponent(passed ? 0.8 : 0.3))
                text("\(tick)", x: tickX, baseline: y + 32, font: upright(14), color: passed ? palette.ink : palette.dim, alignment: .center)
            }
        }
        fill(g, CGRect(x: x + barWidth * progress - 2, y: y - 4, width: 4, height: 14), glow ? .white : palette.ink)
    }

    // MARK: - Left Column, Right Card, Bottom 4 Slots

    private func drawLeft(_ g: CGContext, layout: LayoutMetrics, frame: Frame, onlyRow: Int? = nil, glow: Bool) {
        let slots = Array(frame.config.leftSlots.prefix(3))
        let shades: [(CGFloat, CGFloat, CGFloat, UIColor)] = [
            (0.15, 1, 0.75, palette.ink), (0.09, 0.62, 0.35, palette.middleRow), (0.05, 0.34, 0.12, palette.lastRow)
        ]
        for (index, slot) in slots.enumerated() {
            if let onlyRow, onlyRow != index { continue }
            let y = 104 + CGFloat(index) * 76
            let shade = shades[index]
            let item = formatMetric(slot, frame: frame, roll: countFactor)
            let isSoc = slot == .socPercent
            let charge = frame.battery.flatMap { $0.available.contains("charge") ? $0.stateOfCharge : nil }
            let low = isSoc && charge.map { $0 <= 20 } == true
            if !glow {
                gradient(g, CGRect(x: layout.leftX, y: y, width: layout.leftWidth, height: 66),
                         [palette.ink.withAlphaComponent(shade.0), palette.ink.withAlphaComponent(shade.0 * 0.35), palette.ink.withAlphaComponent(0)],
                         from: CGPoint(x: layout.leftX, y: y), to: CGPoint(x: layout.leftX + layout.leftWidth, y: y), stops: [0, 0.45, 1])
                text(item.label, x: layout.leftX + 16, baseline: y + 24, font: zh(15, weight: .semibold), color: palette.secondary)
                value(item.value, unit: item.unit, x: layout.leftX + 16, baseline: y + 56, size: 30, color: low ? palette.warning : shade.3)
            }
            let bar = low ? palette.warning.withAlphaComponent(glow ? 0.7 : 1) : palette.ink.withAlphaComponent(glow ? shade.2 : shade.1)
            fill(g, CGRect(x: layout.leftX, y: y, width: 4, height: 66), bar)
            if isSoc, let charge, layout.leftWidth >= 205 {
                let rolledCharge = Int((Double(charge) * countFactor).rounded())
                let segStart = layout.leftX + layout.leftWidth - 82
                for segment in 0..<10 {
                    let lit = segment * 10 < rolledCharge
                    if glow && !lit { continue }
                    let color = lit ? (low ? palette.warning : palette.ink).withAlphaComponent(glow ? 0.6 : 1) : palette.ink.withAlphaComponent(0.10)
                    slant(g, CGRect(x: segStart + CGFloat(segment) * 8, y: y + 38, width: 5, height: 18), skew: 3, color: color)
                }
            }
        }
    }

    private func drawRight(_ g: CGContext, layout: LayoutMetrics, frame: Frame, closeTurn: Bool, glow: Bool) {
        let card = CGRect(x: layout.rightX, y: 104, width: layout.rightWidth, height: 222)
        let mode = resolvedRightMode(frame: frame)
        if !glow {
            let outline = [
                CGPoint(x: card.minX, y: card.minY),
                CGPoint(x: card.maxX - 18, y: card.minY),
                CGPoint(x: card.maxX, y: card.minY + 18),
                CGPoint(x: card.maxX, y: card.maxY),
                CGPoint(x: card.minX, y: card.maxY)
            ]
            g.saveGState()
            polygon(g, outline)
            g.clip()
            linear(g, palette.glass, from: card.origin, to: CGPoint(x: card.minX, y: card.maxY))
            gradient(g, CGRect(x: card.minX, y: card.minY, width: card.width - 18, height: 2),
                     [(mode == .navOnly ? palette.red : palette.ink).withAlphaComponent(0.75), palette.ink.withAlphaComponent(0.05), palette.ink.withAlphaComponent(0)],
                     from: card.origin, to: CGPoint(x: card.maxX, y: card.minY), stops: [0, 0.7, 1])
            g.restoreGState()
            if palette.isLight {
                polygon(g, outline)
                g.setLineWidth(2)
                g.setStrokeColor(UIColor.black.withAlphaComponent(0.14).cgColor)
                g.strokePath()
            }
        }

        switch mode {
        case .navOnly:
            if let cue = frame.guidance {
                drawNavigation(g, card: card, cue: cue, route: frame.route, closeTurn: closeTurn, glow: glow)
            } else if !glow {
                text("未开始导航", x: card.minX + 16, baseline: card.minY + 40, font: zh(18, weight: .semibold), color: palette.secondary)
            }
        case .musicOnly:
            drawMusic(g, card: card, media: frame.media, lyric: frame.config.showMusicLyrics ? frame.mediaLyric : nil, glow: glow)
        case .pitTelemetry, .autoNavFirst:
            drawPitTelemetry(g, card: card, frame: frame, glow: glow)
        }
    }

    private func resolvedRightMode(frame: Frame) -> TrackRightCardMode {
        switch frame.config.rightCardMode {
        case .autoNavFirst:
            if frame.guidance != nil { return .navOnly }
            return .musicOnly
        case .navOnly: return .navOnly
        case .musicOnly: return .musicOnly
        case .pitTelemetry: return .pitTelemetry
        }
    }

    private func drawNavigation(_ g: CGContext, card: CGRect, cue: AmapRideCue, route: AmapRideMapSnapshot?, closeTurn: Bool, glow: Bool) {
        let px = card.minX + 16
        let innerW = card.width - 32
        if !closeTurn {
            if glow {
                fill(g, CGRect(x: card.minX, y: card.minY, width: card.width - 40, height: 70), palette.red.withAlphaComponent(0.5))
                return
            }
            g.saveGState()
            polygon(g, [CGPoint(x: card.minX, y: card.minY), CGPoint(x: card.maxX - 18, y: card.minY),
                        CGPoint(x: card.maxX - 32, y: card.minY + 70), CGPoint(x: card.minX, y: card.minY + 70)])
            g.clip()
            linear(g, [UIColor(rgb: 0xFF2A12), UIColor(rgb: 0xA30800)], from: card.origin, to: CGPoint(x: card.maxX, y: card.minY + 70))
            g.restoreGState()
            symbol(cue.symbol, in: CGRect(x: px + 1, y: card.minY + 15, width: 42, height: 46), color: .white, size: 38)
            let distance = distanceParts(cue.distance)
            if distance.value.isEmpty {
                fitted(cue.title, rect: CGRect(x: px + 53, y: card.minY + 21, width: innerW - 53, height: 30), font: .systemFont(ofSize: 18, weight: .bold), color: .white)
            } else {
                let rolledDist = rollNumericString(distance.value, factor: countFactor)
                let size = min(38, 84 * 38 / max(1, width(rolledDist, hero(38))))
                value(rolledDist, unit: distance.unit, x: px + 54, baseline: card.minY + 50, size: size, color: .white,
                      font: hero, unitColor: UIColor.white.withAlphaComponent(0.8))
            }
            let caption = cue.distance.isEmpty ? cue.detail : [cue.title, cue.detail].filter { !$0.isEmpty }.joined(separator: " · ")
            fitted(caption, rect: CGRect(x: px, y: card.minY + 79, width: innerW, height: 29), font: .systemFont(ofSize: 21, weight: .bold))
        } else {
            guard !glow else { return }
            text("之后", x: px, baseline: card.minY + 34, font: zh(15, weight: .semibold), color: palette.secondary)
        }

        if let next = route?.secondaryTurn {
            let head = closeTurn ? "\(next.title)  \(localizedDistance(next.distance))" : "之后  \(next.title) \(localizedDistance(next.distance))"
            fitted(head, rect: CGRect(x: px, y: closeTurn ? card.minY + 45 : card.minY + 119, width: innerW, height: 28),
                   font: .systemFont(ofSize: closeTurn ? 20 : 14, weight: .semibold), color: closeTurn ? palette.ink : palette.secondary)
            if closeTurn, !next.road.isEmpty {
                fitted(next.road, rect: CGRect(x: px, y: card.minY + 79, width: innerW, height: 27),
                       font: .systemFont(ofSize: 16, weight: .semibold), color: palette.secondary)
            }
        } else if closeTurn {
            text("暂无下一步指引", x: px, baseline: card.minY + 69, font: zh(18, weight: .semibold), color: palette.secondary)
        }

        if let route {
            let passed = CGFloat(1 - min(1, max(0, route.remainingMeters / max(1, route.totalMeters))))
            progressBar(g, x: px, y: closeTurn ? card.minY + 150 : card.minY + 160, width: innerW, fraction: passed * CGFloat(countFactor))
            let remKm = (route.remainingMeters / 1000) * countFactor
            let remMin = Double(max(1, Int((route.remainingMeters / 280).rounded()))) * countFactor
            value(number(remKm), unit: "公里", x: px, baseline: card.minY + 202, size: 24)
            value("\(Int(remMin.rounded()))", unit: "分钟", x: card.maxX - 16,
                  baseline: card.minY + 202, size: 24, alignment: .right)
        }
    }

    private func drawMusic(_ g: CGContext, card: CGRect, media: DashboardViewController.MediaSnapshot?, lyric: String?, glow: Bool) {
        let px = card.minX + 16
        let innerW = card.width - 32
        guard let media else {
            if !glow {
                text("未在播放", x: px, baseline: card.minY + 40, font: zh(18, weight: .semibold), color: palette.secondary)
                text("在 Apple Music 播放后", x: px, baseline: card.minY + 80, font: zh(15, weight: .semibold), color: palette.dim)
                text("这里显示歌曲与封面", x: px, baseline: card.minY + 104, font: zh(15, weight: .semibold), color: palette.dim)
            }
            return
        }
        let cover = CGRect(x: px, y: card.minY + 18, width: 96, height: 96)
        let fraction = media.duration > 0 ? CGFloat(min(1, media.elapsed / media.duration)) : 0
        if glow {
            media.artwork?.draw(in: cover, blendMode: .normal, alpha: 0.55)
            fill(g, CGRect(x: px, y: card.minY + 188, width: innerW * fraction, height: 4), palette.ink.withAlphaComponent(0.5))
            return
        }

        if let artwork = media.artwork {
            artwork.draw(in: cover)
        } else {
            gradient(g, cover, [UIColor(rgb: 0x381317), UIColor(rgb: 0x120B14)],
                     from: cover.origin, to: CGPoint(x: cover.maxX, y: cover.maxY))
            symbol("music.note", in: cover.insetBy(dx: 23, dy: 23), color: UIColor(rgb: 0xA2A8B1), size: 40)
        }
        g.setStrokeColor(palette.ink.withAlphaComponent(0.18).cgColor)
        g.stroke(cover, width: 2)
        g.setFillColor(palette.ink.withAlphaComponent(0.12).cgColor)
        g.fillEllipse(in: CGRect(x: card.maxX - 48, y: card.minY + 20, width: 32, height: 32))
        symbol(media.isPlaying ? "pause.fill" : "play.fill", in: CGRect(x: card.maxX - 42, y: card.minY + 26, width: 20, height: 20), size: 16)
        text("Apple Music", x: card.maxX - 16, baseline: card.minY + 110, font: upright(12), color: palette.dim, alignment: .right)
        fitted(media.title, rect: CGRect(x: px, y: card.minY + 126, width: innerW, height: 28), font: .systemFont(ofSize: 22, weight: .bold))
        let subText = (lyric?.isEmpty == false) ? lyric! : media.artist
        fitted(subText, rect: CGRect(x: px, y: card.minY + 158, width: innerW, height: 20), font: .systemFont(ofSize: 15, weight: .semibold), color: palette.secondary)
        progressBar(g, x: px, y: card.minY + 188, width: innerW, fraction: fraction)
        text(clock(Int(media.elapsed)), x: px, baseline: card.minY + 212, font: upright(14), color: palette.secondary)
        let remaining = media.duration > 0 ? "-" + clock(Int(max(0, media.duration - media.elapsed))) : "--:--"
        text(remaining, x: card.maxX - 16, baseline: card.minY + 212, font: upright(14), color: palette.secondary, alignment: .right)
    }

    private func drawPitTelemetry(_ g: CGContext, card: CGRect, frame: Frame, glow: Bool) {
        if glow { return }
        let px = card.minX + 16
        let innerW = card.width - 32
        let c = countFactor
        text("赛道遥测", x: px, baseline: card.minY + 28, font: zh(14, weight: .bold), color: palette.red)
        text("0–50 加速", x: px, baseline: card.minY + 62, font: zh(14, weight: .semibold), color: palette.secondary)
        value(frame.sprint050.map { number($0 * c, decimals: 2) } ?? "--", unit: "秒", x: px, baseline: card.minY + 102, size: 38, font: hero)
        text(String(format: "实时 G  %+.2f", frame.liveG * c), x: px, baseline: card.minY + 146, font: upright(15), color: palette.ink)
        text(String(format: "峰值 %.2fG", frame.peakG * c), x: card.maxX - 16, baseline: card.minY + 146, font: upright(14), color: palette.red, alignment: .right)
        let barY = card.minY + 160
        fill(g, CGRect(x: px, y: barY, width: innerW, height: 6), palette.ink.withAlphaComponent(0.10))
        let frac = CGFloat(min(1, abs(frame.liveG * c) / 0.8))
        fill(g, CGRect(x: px, y: barY, width: innerW * frac, height: 6), palette.red)
        text("最高极速", x: px, baseline: card.minY + 196, font: zh(14, weight: .semibold), color: palette.secondary)
        value(number(frame.maximum * c), unit: "公里/时", x: card.maxX - 16, baseline: card.minY + 200, size: 22, alignment: .right)
    }

    private func drawBottom(_ g: CGContext, layout: LayoutMetrics, frame: Frame, onlyIndex: Int? = nil) {
        let slots = Array(frame.config.bottomSlots.prefix(4))
        for (index, (slotMetric, slot)) in zip(slots, layout.bottomSlots).enumerated() {
            if let onlyIndex, onlyIndex != index { continue }
            let item = formatMetric(slotMetric, frame: frame, roll: countFactor)
            let anchor = slot.alignment == .right ? slot.left + slot.width : slot.left
            fill(g, CGRect(x: slot.left, y: 362, width: slot.width, height: 2), palette.ink.withAlphaComponent(0.14))
            text(item.label, x: anchor, baseline: 386, font: zh(14, weight: .semibold),
                 color: palette.secondary, alignment: slot.alignment)
            value(item.value, unit: item.unit, x: anchor, baseline: 418, size: 26, alignment: slot.alignment)
        }
    }

    private func formatMetric(_ slot: TrackMetricSlot, frame: Frame, roll c: Double = 1.0) -> (label: String, value: String, unit: String) {
        let bms = frame.battery
        switch slot {
        case .sprint050: return ("0–50 加速", frame.sprint050.map { number($0 * c, decimals: 2) } ?? "--", "秒")
        case .sprint030: return ("0–30 加速", frame.sprint030.map { number($0 * c, decimals: 2) } ?? "--", "秒")
        case .peakG: return ("峰值 G 值", number(frame.peakG * c, decimals: 2), "G")
        case .liveG: return ("实时 G 值", String(format: "%+.2f", frame.liveG * c), "G")
        case .motorPowerW: return ("功率", frame.powerKW.map { number($0 * c) } ?? "--", "千瓦")
        case .cellDeltaV: return ("电芯压差", bms?.cellDelta.map { number($0 * c, decimals: 3) } ?? "--", "伏")
        case .batteryTempC: return ("电池温度", bms?.maximumTemperature.map { number($0 * c, decimals: 0) } ?? "--", "°C")
        case .whPerKm: return ("能耗", frame.whPerKm.map { number($0 * c) } ?? "--", "Wh/km")
        case .trueRangeKm: return ("续航", frame.range.map { number($0 * c, decimals: 0) } ?? "--", "公里")
        case .tripKm: return ("本次里程", number(frame.distance * c), "公里")
        case .socPercent:
            let soc = bms.flatMap { $0.available.contains("charge") ? "\(Int((Double($0.stateOfCharge) * c).rounded()))" : nil } ?? "--"
            return ("车辆电量", soc, "%")
        case .voltageV:
            let volt = bms.flatMap { $0.available.contains("voltage") ? number($0.voltage * c) : nil } ?? "--"
            return ("电压", volt, "伏")
        case .currentA: return ("电流", frame.currentA.map { number($0 * c) } ?? "--", "安")
        case .regenPowerW:
            if let kw = frame.powerKW, kw < 0 { return ("回馈功率", "\(Int((abs(kw) * 1000 * c).rounded()))", "瓦") }
            return ("回馈功率", "0", "瓦")
        case .maxSpeed: return ("极速", number(frame.maximum * c), "公里/时")
        case .avgSpeed: return ("平均速度", number(frame.average * c), "公里/时")
        case .rideTime: return ("骑行时长", clock(Int((Double(frame.elapsed) * c).rounded())), "")
        case .altitude:
            let raw = frame.altitudeText.map { String($0.dropLast()) }
            return ("海拔", raw.map { rollNumericString($0, factor: c) } ?? "--", "米")
        case .heading: return ("航向", frame.headingText ?? "--", "")
        case .clockTime: return ("时间", frame.clockText, "")
        case .phoneBattery:
            let pb = frame.phoneBattery >= 0 ? "\(Int((Double(frame.phoneBattery) * c).rounded()))" : "--"
            return ("手机电量", pb, "%")
        }
    }

    private func rollNumericString(_ str: String, factor c: Double) -> String {
        guard c < 0.999, let v = Double(str) else { return str }
        if let dot = str.firstIndex(of: ".") {
            let decimals = str.distance(from: str.index(after: dot), to: str.endIndex)
            return number(v * c, decimals: decimals)
        }
        return "\(Int((v * c).rounded()))"
    }

    // MARK: - Math & Graphics Primitives

    private func clamp01(_ x: Double) -> Double {
        max(0, min(1, x))
    }

    private func seg(_ t: Double, _ a: Double, _ b: Double) -> Double {
        clamp01((t - a) / (b - a))
    }

    private func eOut(_ x: Double) -> Double {
        1.0 - pow(1.0 - x, 3)
    }

    private func eInOut(_ x: Double) -> Double {
        x < 0.5 ? 4 * x * x * x : 1.0 - pow(-2 * x + 2, 3) / 2
    }

    private func detRnd(_ i: Int) -> Double {
        let s = sin(Double(i) * 127.1 + 311.7) * 43758.5453
        return s - floor(s)
    }

    private func makeRenderer(_ size: CGSize) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format)
    }

    private func resize(_ image: UIImage, size: CGSize, adding glow: UIImage? = nil) -> UIImage {
        let r = makeRenderer(size)
        return r.image { output in
            output.cgContext.interpolationQuality = .high
            image.draw(in: r.format.bounds)
            glow?.draw(in: r.format.bounds, blendMode: .plusLighter, alpha: 0.9)
        }
    }

    private func fill(_ g: CGContext, _ rect: CGRect, _ color: UIColor) {
        g.setFillColor(color.cgColor)
        g.fill(rect)
    }

    private func circle(_ g: CGContext, center: CGPoint, radius: CGFloat, color: UIColor) {
        g.setFillColor(color.cgColor)
        g.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private func polygon(_ g: CGContext, _ points: [CGPoint]) {
        g.beginPath()
        g.addLines(between: points)
        g.closePath()
    }

    private func slant(_ g: CGContext, _ rect: CGRect, skew: CGFloat, color: UIColor) {
        polygon(g, [CGPoint(x: rect.minX + skew, y: rect.minY), CGPoint(x: rect.maxX + skew, y: rect.minY),
                    CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)])
        g.setFillColor(color.cgColor)
        g.fillPath()
    }

    private func linear(_ g: CGContext, _ colors: [UIColor], from: CGPoint, to: CGPoint, stops: [CGFloat]? = nil) {
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map(\.cgColor) as CFArray,
                                        locations: stops) else { return }
        g.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private func gradient(_ g: CGContext, _ rect: CGRect, _ colors: [UIColor], from: CGPoint, to: CGPoint, stops: [CGFloat]? = nil) {
        g.saveGState()
        g.clip(to: rect)
        linear(g, colors, from: from, to: to, stops: stops)
        g.restoreGState()
    }

    private func radial(_ g: CGContext, center: CGPoint, inner: CGFloat, outer: CGFloat, colors: [UIColor], stops: [CGFloat]? = nil) {
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map(\.cgColor) as CFArray,
                                        locations: stops) else { return }
        g.drawRadialGradient(gradient, startCenter: center, startRadius: inner, endCenter: center, endRadius: outer,
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private func progressBar(_ g: CGContext, x: CGFloat, y: CGFloat, width: CGFloat, fraction: CGFloat) {
        fill(g, CGRect(x: x, y: y, width: width, height: 4), palette.ink.withAlphaComponent(0.10))
        fill(g, CGRect(x: x, y: y, width: width * min(1, max(0, fraction)), height: 4), palette.ink)
    }

    private func symbol(_ name: String, in rect: CGRect, color: UIColor? = nil, size: CGFloat) {
        let configuration = UIImage.SymbolConfiguration(pointSize: size, weight: .bold)
        guard let icon = UIImage(systemName: name, withConfiguration: configuration)?
            .withTintColor(color ?? palette.ink, renderingMode: .alwaysOriginal) else { return }
        let scale = min(rect.width / icon.size.width, rect.height / icon.size.height, 1)
        let width = icon.size.width * scale, height = icon.size.height * scale
        icon.draw(in: CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height))
    }

    /// Orbitron-Black + c=0.2 forward skew: Hero speed, nav distance, FLOW logo wordmark.
    private func hero(_ size: CGFloat) -> StyledFont {
        StyledFont(font: orbitronBlack(size), obliqueness: 0.2)
    }

    /// Orbitron-Bold + c=0.2 forward skew: Left/Right/Bottom metric numbers.
    private func bold(_ size: CGFloat) -> StyledFont {
        StyledFont(font: orbitronBold(size), obliqueness: 0.2)
    }

    /// Orbitron-Bold upright: Scale bar ticks, music timestamps, telemetry labels.
    private func upright(_ size: CGFloat) -> StyledFont {
        StyledFont(font: orbitronBold(size), obliqueness: 0)
    }

    private func zh(_ size: CGFloat, weight: UIFont.Weight = .bold) -> StyledFont {
        StyledFont(font: .systemFont(ofSize: size, weight: weight), obliqueness: 0)
    }

    private func attributes(for styled: StyledFont, color: UIColor) -> [NSAttributedString.Key: Any] {
        if styled.obliqueness != 0 {
            return [.font: styled.font, .foregroundColor: color, .obliqueness: styled.obliqueness]
        }
        return [.font: styled.font, .foregroundColor: color]
    }

    private func width(_ string: String, _ styled: StyledFont) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = styled.obliqueness != 0
            ? [.font: styled.font, .obliqueness: styled.obliqueness]
            : [.font: styled.font]
        return (string as NSString).size(withAttributes: attrs).width
    }

    private func text(_ string: String, x: CGFloat, baseline: CGFloat, font styled: StyledFont, color: UIColor? = nil,
                      alignment: NSTextAlignment = .left) {
        let offset = alignment == .left ? 0 : width(string, styled) * (alignment == .center ? 0.5 : 1)
        (string as NSString).draw(at: CGPoint(x: x - offset, y: baseline - styled.ascender),
                                  withAttributes: attributes(for: styled, color: color ?? palette.ink))
    }

    private func fitted(_ string: String, rect: CGRect, font: UIFont, color: UIColor? = nil,
                        alignment: NSTextAlignment = .left) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingTail
        (string as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color ?? palette.ink, .paragraphStyle: style])
    }

    private func value(_ number: String, unit: String, x: CGFloat, baseline: CGFloat, size: CGFloat,
                       color: UIColor? = nil, alignment: NSTextAlignment = .left, font: ((CGFloat) -> StyledFont)? = nil,
                       showUnit: Bool = true, unitColor: UIColor? = nil) {
        let digits = font?(size) ?? bold(size)
        let suffix = zh((size * 0.46).rounded(), weight: .semibold)
        let digitWidth = width(number, digits)
        let total = digitWidth + (unit.isEmpty ? 0 : 6 + width(unit, suffix))
        let start = x - total * (alignment == .center ? 0.5 : alignment == .right ? 1 : 0)
        text(number, x: start, baseline: baseline, font: digits, color: color)
        if showUnit && !unit.isEmpty {
            text(unit, x: start + digitWidth + 6, baseline: baseline, font: suffix, color: unitColor ?? palette.secondary)
        }
    }

    private func clock(_ seconds: Int) -> String {
        seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func number(_ value: Double, decimals: Int = 1) -> String {
        String(format: "%.*f", decimals, value)
    }

    private func distanceParts(_ distance: String) -> (value: String, unit: String) {
        let distance = distance.replacingOccurrences(of: " ", with: "")
        if distance.hasSuffix("km") { return (String(distance.dropLast(2)), "公里") }
        if distance.hasSuffix("m") { return (String(distance.dropLast()), "米") }
        return (distance, "")
    }

    private func localizedDistance(_ distance: String) -> String {
        let parts = distanceParts(distance)
        return parts.value + parts.unit
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                  blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}
