import CoreLocation
import MediaPlayer
import UIKit

private extension ANTBMSReading {
    var reportedCharge: Int? { available.contains("charge") ? stateOfCharge : nil }
    var reportedVoltage: Double? { available.contains("voltage") ? voltage : nil }
    var reportedCurrent: Double? { available.contains("current") ? current : nil }
    var reportedPower: Int? { available.contains("power") ? power : nil }
    var reportedRemaining: Double? { available.contains("remaining") ? remainingAh : nil }

    var dashboardRenderKey: Int {
        var hasher = Hasher()
        hasher.combine(reportedCharge)
        hasher.combine(reportedVoltage)
        hasher.combine(reportedCurrent)
        hasher.combine(reportedPower)
        hasher.combine(reportedRemaining)
        hasher.combine(maximumTemperature)
        hasher.combine(mosTemperature)
        hasher.combine(cellDelta)
        return hasher.finalize()
    }
}

enum DashboardStyle: Int, CaseIterable {
    case mPower = 0
    case minimal = 1
    case track = 2
    case navFirst = 3

    static let storageKey = "yadeaDashboardStyle"

    var title: String {
        switch self {
        case .mPower: return "M Power 运动"
        case .minimal: return "敬请期待"
        case .track: return "F1"
        case .navFirst: return "领航"
        }
    }

    var shortTitle: String {
        switch self {
        case .mPower: return "M Power"
        case .minimal: return "开发中"
        case .track: return "F1"
        case .navFirst: return "领航"
        }
    }

    var subtitle: String {
        switch self {
        case .mPower: return "骑行导航 · 运动仪表"
        case .minimal: return "更多主题正在开发中"
        case .track: return "F1 竞速仪表 · 导航与音乐"
        case .navFirst: return "领航 · 全幅地图与双翼卡片"
        }
    }

    static let selectableCases: [DashboardStyle] = [.mPower, .track, .navFirst]

    var isSelectable: Bool {
        self != .minimal
    }

    var segmentIndex: Int {
        Self.selectableCases.firstIndex(of: self) ?? 0
    }

    static func fromSegmentIndex(_ index: Int) -> DashboardStyle {
        selectableCases.indices.contains(index) ? selectableCases[index] : .mPower
    }

    static var saved: DashboardStyle {
        let raw = DashboardStyle(rawValue: UserDefaults.standard.integer(forKey: storageKey)) ?? .mPower
        return raw.isSelectable ? raw : .mPower
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
    }
}

enum DashboardSideLayoutMode: Int, CaseIterable {
    case single = 0
    case split = 1

    var title: String {
        switch self {
        case .single: return "整块单组件"
        case .split: return "上下双组件"
        }
    }
}

enum DashboardLargeWidget: Int, CaseIterable {
    case navCard = 0
    case powerLoadGauge = 1
    case fullMusic = 2
    case empty = 3

    var title: String {
        switch self {
        case .navCard: return "高德微缩导航"
        case .powerLoadGauge: return "动力负荷 / 功率弧表"
        case .fullMusic: return "沉浸音乐大封面（Apple Music）"
        case .empty: return "留空"
        }
    }
}

enum DashboardSmallWidget: Int, CaseIterable {
    case compactMusic = 0
    case miniTBT = 1
    case bmsVoltAmp = 2
    case bmsTempDelta = 3
    case accelTimer = 4
    case accelTimer30 = 7
    case accelTimer40 = 8
    case bmsRangeEff = 5
    case empty = 6

    var title: String {
        switch self {
        case .compactMusic: return "紧凑音乐药丸（Apple Music）"
        case .miniTBT: return "极简 TBT 转向条"
        case .bmsVoltAmp: return "BMS 电压 / 电流"
        case .bmsTempDelta: return "BMS 温控与压差"
        case .accelTimer: return "0–50 加速计时器"
        case .accelTimer30: return "0–30 加速计时器"
        case .accelTimer40: return "0–40 加速计时器"
        case .bmsRangeEff: return "BMS 真续航与电耗"
        case .empty: return "留空"
        }
    }
}

enum DashboardWidgetPreset: Int, CaseIterable {
    case commute = 0
    case sport = 1
    case bmsPro = 2

    var title: String {
        switch self {
        case .commute: return "日常全能通勤（默认）"
        case .sport: return "M Power 战斗性能"
        case .bmsPro: return "改装锂电 / BMS 监控"
        }
    }

    var subtitle: String {
        switch self {
        case .commute: return "左：导航大卡 ｜ 右：音乐 + 加速计时（有 BMS 切电压电流）"
        case .sport: return "左：极简转向 + 加速计时 ｜ 右：动力负荷弧表"
        case .bmsPro: return "左：导航大卡 ｜ 右：BMS 电压电流 + 温控压差"
        }
    }

    var config: DashboardSideWidgetsConfig {
        switch self {
        case .commute:
            return DashboardSideWidgetsConfig(
                leftMode: .single, leftLarge: .navCard, leftTop: .miniTBT, leftBottom: .accelTimer,
                rightMode: .split, rightLarge: .powerLoadGauge, rightTop: .compactMusic, rightBottom: .accelTimer,
                autoSwitchRightBottomToBMS: true
            )
        case .sport:
            return DashboardSideWidgetsConfig(
                leftMode: .split, leftLarge: .navCard, leftTop: .miniTBT, leftBottom: .accelTimer,
                rightMode: .single, rightLarge: .powerLoadGauge, rightTop: .compactMusic, rightBottom: .bmsVoltAmp,
                autoSwitchRightBottomToBMS: false
            )
        case .bmsPro:
            return DashboardSideWidgetsConfig(
                leftMode: .single, leftLarge: .navCard, leftTop: .miniTBT, leftBottom: .accelTimer,
                rightMode: .split, rightLarge: .powerLoadGauge, rightTop: .bmsVoltAmp, rightBottom: .bmsTempDelta,
                autoSwitchRightBottomToBMS: false
            )
        }
    }
}

struct DashboardSideWidgetsConfig: Equatable {
    var leftMode: DashboardSideLayoutMode
    var leftLarge: DashboardLargeWidget
    var leftTop: DashboardSmallWidget
    var leftBottom: DashboardSmallWidget
    var rightMode: DashboardSideLayoutMode
    var rightLarge: DashboardLargeWidget
    var rightTop: DashboardSmallWidget
    var rightBottom: DashboardSmallWidget
    var autoSwitchRightBottomToBMS: Bool = false

    static let defaultConfig = DashboardWidgetPreset.commute.config

    private static let keyPrefix = "yadeaDashboardSideWidgetsV2."

    static var saved: DashboardSideWidgetsConfig {
        let d = UserDefaults.standard
        func load<T: RawRepresentable>(_ key: String, fallback: T) -> T where T.RawValue == Int {
            guard d.object(forKey: keyPrefix + key) != nil else { return fallback }
            return T(rawValue: d.integer(forKey: keyPrefix + key)) ?? fallback
        }
        let autoBMS = d.object(forKey: keyPrefix + "autoBMS") as? Bool ?? defaultConfig.autoSwitchRightBottomToBMS
        return DashboardSideWidgetsConfig(
            leftMode: load("leftMode", fallback: defaultConfig.leftMode),
            leftLarge: load("leftLarge", fallback: defaultConfig.leftLarge),
            leftTop: load("leftTop", fallback: defaultConfig.leftTop),
            leftBottom: load("leftBottom", fallback: defaultConfig.leftBottom),
            rightMode: load("rightMode", fallback: defaultConfig.rightMode),
            rightLarge: load("rightLarge", fallback: defaultConfig.rightLarge),
            rightTop: load("rightTop", fallback: defaultConfig.rightTop),
            rightBottom: load("rightBottom", fallback: defaultConfig.rightBottom),
            autoSwitchRightBottomToBMS: autoBMS
        )
    }

    func save() {
        let d = UserDefaults.standard
        d.set(leftMode.rawValue, forKey: Self.keyPrefix + "leftMode")
        d.set(leftLarge.rawValue, forKey: Self.keyPrefix + "leftLarge")
        d.set(leftTop.rawValue, forKey: Self.keyPrefix + "leftTop")
        d.set(leftBottom.rawValue, forKey: Self.keyPrefix + "leftBottom")
        d.set(rightMode.rawValue, forKey: Self.keyPrefix + "rightMode")
        d.set(rightLarge.rawValue, forKey: Self.keyPrefix + "rightLarge")
        d.set(rightTop.rawValue, forKey: Self.keyPrefix + "rightTop")
        d.set(rightBottom.rawValue, forKey: Self.keyPrefix + "rightBottom")
        d.set(autoSwitchRightBottomToBMS, forKey: Self.keyPrefix + "autoBMS")
    }

    var cacheKey: String {
        "\(leftMode.rawValue)-\(leftLarge.rawValue)-\(leftTop.rawValue)-\(leftBottom.rawValue)|\(rightMode.rawValue)-\(rightLarge.rawValue)-\(rightTop.rawValue)-\(rightBottom.rawValue)|\(autoSwitchRightBottomToBMS ? 1 : 0)"
    }
}

struct TrackParkingState {
    private(set) var isParked = false
    private var stoppedSince: TimeInterval?

    mutating func update(now: TimeInterval, speedKmh: Double?, gpsKmh: Double?, movementMeters: Double) -> String? {
        if isParked {
            var reasons: [String] = []
            if let gpsKmh, gpsKmh > 3 { reasons.append("GPS 速度 > 3") }
            if movementMeters > 10 { reasons.append("8 秒位移 > 10 m") }
            if let speedKmh, speedKmh > 3 { reasons.append("当前速度 > 3") }
            guard !reasons.isEmpty else { return nil }
            isParked = false
            stoppedSince = nil
            return "退出停车：" + reasons.joined(separator: "、")
        }

        guard let speedKmh, speedKmh < 1, gpsKmh.map({ $0 < 2 }) ?? true, movementMeters < 5 else {
            stoppedSince = nil
            return nil
        }
        let started = stoppedSince ?? now
        stoppedSince = started
        guard now - started >= 5 else { return nil }
        isParked = true
        return "进入停车：速度 < 1、GPS 速度 < 2 或无读数、8 秒位移 < 5 m，持续 5 秒"
    }
}

/// F1 live streaks only. Input is one unrounded Core Location fix, never a rendered frame.
/// Timestamps are monotonic seconds; speed is km/h, accuracy is m/s, position error is m.
struct TrackRiseGate {
    private struct Fix {
        let time: TimeInterval
        let speed: Double
        let accuracy: Double
    }
    private var samples: [Fix] = []
    private var start: Fix?
    private var positive = 0
    private var open = false
    private var changed: TimeInterval = 0
    private var base = 0.0
    private var ttl: TimeInterval = 0.46

    mutating func reset() { self = TrackRiseGate() }

    private mutating func close() {
        open = false
        base = 0
        start = nil
        positive = 0
    }

    mutating func level(at now: TimeInterval) -> Double {
        guard let last = samples.last, now.isFinite, now >= last.time - 0.001,
              now - last.time <= 1.25 else { reset(); return 0 }
        guard now - last.time <= ttl else { close(); return 0 }
        let fraction = min(1.0, max(0.0, (now - changed) / (open ? 0.12 : 0.23)))
        return open ? base + (1 - base) * fraction : base * (1 - fraction)
    }

    mutating func push(time t: TimeInterval, kmh v: Double, accuracy: Double,
                       positionError: Double, now: TimeInterval) {
        guard t.isFinite, now.isFinite, v.isFinite, v >= 0, t >= 0,
              t <= now + 0.001, now - t <= 0.45,
              (0...1).contains(accuracy), (0...30).contains(positionError) else {
            reset()
            return
        }
        let next = Fix(time: t, speed: v, accuracy: accuracy)
        guard let last = samples.last else { samples = [next]; return }
        let dt = t - last.time
        if dt == 0 { return }
        if dt < 0 { reset(); return }
        if dt < 0.045 && v > 2 && v >= last.speed - 0.10 { return }
        let delta = (v - last.speed) / 3.6
        let instant = delta / dt
        // Discontinuity, crawl or real deceleration: no fade and no reuse of the old rise.
        if v <= 2 || dt > 1.25 || abs(delta) > 7 * dt + 0.12 ||
            instant < -0.22 || v < last.speed - 0.10 {
            reset()
            samples = [next]
            return
        }
        if dt > ttl { close(); samples = [last] }
        ttl = max(0.46, min(1.25, dt * 1.9))
        while samples.count > 1, let first = samples.first, t - first.time > 0.35 {
            samples.removeFirst()
        }
        let ref = samples.first ?? last
        let average = (v - ref.speed) / (3.6 * (t - ref.time))
        let prior = level(at: t)
        samples.append(next)
        if !open {
            guard instant >= 0.85 else { start = nil; positive = 0; return }
            let origin = start ?? last
            start = origin
            positive += 1
            let gain = (v - origin.speed) / 3.6
            if positive >= 2, t - origin.time >= 0.18, average >= 0.85,
               gain >= max(0.21, 1.4 * hypot(accuracy, origin.accuracy)) {
                base = prior
                open = true
                changed = t - min(0.05, dt * 0.5)
            }
        } else if instant <= 0.32 || average <= 0.32 {
            close()
            base = prior
            changed = t - min(dt, 0.10)
        }
    }
}

enum TrackDaylight {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    static func isDaylight(at date: Date, latitude: Double, longitude: Double) -> Bool {
        // NOAA GML solar position approximation, with the apparent sunrise/sunset horizon.
        let day = utcCalendar.ordinality(of: .day, in: .year, for: date) ?? 1
        let yearLength = utcCalendar.range(of: .day, in: .year, for: date)?.count ?? 365
        let minutes = date.timeIntervalSince(utcCalendar.startOfDay(for: date)) / 60
        let gamma = 2 * Double.pi / Double(yearLength) * (Double(day - 1) + (minutes / 60 - 12) / 24)
        let sin1 = sin(gamma), cos1 = cos(gamma)
        let sin2 = sin(2 * gamma), cos2 = cos(2 * gamma)
        let equation = 229.18 * (0.000075 + 0.001868 * cos1 - 0.032077 * sin1 - 0.014615 * cos2 - 0.040849 * sin2)
        let declination = 0.006918 - 0.399912 * cos1 + 0.070257 * sin1 - 0.006758 * cos2 + 0.000907 * sin2
            - 0.002697 * cos(3 * gamma) + 0.00148 * sin(3 * gamma)
        let hourAngle = ((minutes + equation + 4 * longitude) / 4 - 180) * .pi / 180
        let phi = latitude * .pi / 180
        let cosineOfZenith = sin(phi) * sin(declination) + cos(phi) * cos(declination) * cos(hourAngle)
        return cosineOfZenith >= cos(90.833 * .pi / 180)
    }
}

enum DashboardThemeMode: Int, CaseIterable {
    case auto = 0
    case light = 1
    case dark = 2

    static let storageKey = "yadeaDashboardTheme"

    var title: String {
        switch self {
        case .auto: return "跟随系统"
        case .light: return "亮白"
        case .dark: return "暗黑"
        }
    }

    static var saved: DashboardThemeMode {
        DashboardThemeMode(rawValue: UserDefaults.standard.integer(forKey: storageKey)) ?? .auto
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
    }
}

enum DashboardDialFont: Int, CaseIterable {
    case caveman = 0
    case system = 1
    case rounded = 2
    case monospaced = 3
    case italicSport = 4

    static let storageKey = "yadeaDashboardDialFont"

    var title: String {
        switch self {
        case .caveman: return "疯狂原始人"
        case .system: return "系统粗体"
        case .rounded: return "系统圆体"
        case .monospaced: return "等宽科技"
        case .italicSport: return "竞技斜体"
        }
    }

    static var saved: DashboardDialFont {
        DashboardDialFont(rawValue: UserDefaults.standard.integer(forKey: storageKey)) ?? .caveman
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
    }

    func font(size: CGFloat, weight: UIFont.Weight = .bold) -> UIFont {
        switch self {
        case .caveman:
            let adjusted = size <= 12 ? size + 1 : size
            if let custom = UIFont(name: "AaFengKuangYuanShiRen", size: adjusted) {
                return custom
            }
            return UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        case .system:
            return UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        case .rounded:
            let base = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            if let desc = base.fontDescriptor.withDesign(.rounded) {
                return UIFont(descriptor: desc, size: size)
            }
            return base
        case .monospaced:
            return UIFont.monospacedSystemFont(ofSize: size, weight: weight)
        case .italicSport:
            let heavyWeight: UIFont.Weight = weight.rawValue >= UIFont.Weight.bold.rawValue ? .heavy : .bold
            let base = UIFont.monospacedDigitSystemFont(ofSize: size, weight: heavyWeight)
            let slant = CGAffineTransform(a: 1, b: 0, c: 0.18, d: 1, tx: 0, ty: 0)
            return UIFont(descriptor: base.fontDescriptor.withMatrix(slant), size: size)
        }
    }
}

// A cached frame must not prolong the life of the fix drawn into it.
enum RideFramePolicy {
    static let maxAge: TimeInterval = 5
    static func accepts(_ timestamp: Date, now: Date) -> Bool {
        (-2...maxAge).contains(now.timeIntervalSince(timestamp))
    }

    static func deadline(for timestamp: Date?, now: Date) -> Date {
        min(timestamp ?? now, now).addingTimeInterval(maxAge)
    }

    static func maySend(until deadline: Date?, now: Date) -> Bool {
        guard let deadline else { return false }
        let remaining = deadline.timeIntervalSince(now)
        return remaining > 0 && remaining <= maxAge
    }
}

final class DashboardViewController: UIViewController, CLLocationManagerDelegate {
    private struct Palette {
        let isLight: Bool
        let background: UIColor
        let surface: UIColor
        let border: UIColor
        let hairline: UIColor
        let paper: UIColor
        let silver: UIColor
        let secondary: UIColor
        let cyan: UIColor
        let blue: UIColor
        let green: UIColor
        let amber: UIColor
        let red: UIColor
        let speedRedText: UIColor
        let unlitSlot: UIColor
        let batteryStroke: UIColor

        static let dark = Palette(
            isLight: false,
            background: UIColor(red: 0.025, green: 0.035, blue: 0.055, alpha: 1),
            surface: UIColor(red: 0.065, green: 0.095, blue: 0.135, alpha: 1),
            border: UIColor(red: 0.17, green: 0.24, blue: 0.33, alpha: 1),
            hairline: UIColor.white.withAlphaComponent(0.10),
            paper: UIColor(red: 0.95, green: 0.97, blue: 1, alpha: 1),
            silver: UIColor(red: 0.86, green: 0.89, blue: 0.93, alpha: 1),
            secondary: UIColor(red: 0.60, green: 0.67, blue: 0.77, alpha: 1),
            cyan: UIColor(red: 0.24, green: 0.80, blue: 0.98, alpha: 1),
            blue: UIColor(red: 0.11, green: 0.45, blue: 0.92, alpha: 1),
            green: UIColor(red: 0.30, green: 0.88, blue: 0.45, alpha: 1),
            amber: UIColor(red: 1.0, green: 0.58, blue: 0.18, alpha: 1),
            red: UIColor(red: 0.98, green: 0.23, blue: 0.26, alpha: 1),
            speedRedText: UIColor(red: 1.0, green: 0.27, blue: 0.30, alpha: 1),
            unlitSlot: UIColor(red: 0.15, green: 0.20, blue: 0.27, alpha: 1),
            batteryStroke: UIColor(red: 0.65, green: 0.72, blue: 0.82, alpha: 0.9)
        )

        static let widgetDark = Palette(
            isLight: false,
            background: .black,
            surface: UIColor(red: 22.0 / 255, green: 25.0 / 255, blue: 32.0 / 255, alpha: 1),
            border: UIColor(red: 0.17, green: 0.24, blue: 0.33, alpha: 1),
            hairline: UIColor.white.withAlphaComponent(0.11),
            paper: .white,
            silver: UIColor(white: 0.85, alpha: 1),
            secondary: UIColor(red: 142.0 / 255, green: 148.0 / 255, blue: 160.0 / 255, alpha: 1),
            cyan: UIColor(red: 56.0 / 255, green: 182.0 / 255, blue: 255.0 / 255, alpha: 1),
            blue: UIColor(red: 47.0 / 255, green: 124.0 / 255, blue: 246.0 / 255, alpha: 1),
            green: UIColor(red: 48.0 / 255, green: 209.0 / 255, blue: 88.0 / 255, alpha: 1),
            amber: UIColor(red: 255.0 / 255, green: 159.0 / 255, blue: 10.0 / 255, alpha: 1),
            red: UIColor(red: 255.0 / 255, green: 69.0 / 255, blue: 58.0 / 255, alpha: 1),
            speedRedText: UIColor(red: 255.0 / 255, green: 69.0 / 255, blue: 58.0 / 255, alpha: 1),
            unlitSlot: UIColor(red: 42.0 / 255, green: 46.0 / 255, blue: 56.0 / 255, alpha: 1),
            batteryStroke: UIColor(red: 0.65, green: 0.72, blue: 0.82, alpha: 0.9)
        )

        var darkIslandBg: UIColor {
            isLight
                ? UIColor(red: 17.0 / 255, green: 24.0 / 255, blue: 39.0 / 255, alpha: 1) // #111827
                : UIColor(red: 11.0 / 255, green: 14.0 / 255, blue: 20.0 / 255, alpha: 1) // #0B0E14
        }
        var navIslandBg: UIColor {
            isLight
                ? UIColor(red: 0.0 / 255, green: 68.0 / 255, blue: 179.0 / 255, alpha: 1) // #0044B3
                : UIColor(red: 11.0 / 255, green: 14.0 / 255, blue: 20.0 / 255, alpha: 1) // #0B0E14
        }
        var islandSub: UIColor {
            isLight
                ? UIColor.white.withAlphaComponent(0.78)
                : UIColor(red: 148.0 / 255, green: 163.0 / 255, blue: 184.0 / 255, alpha: 1)
        }

        static let light = Palette(
            isLight: true,
            background: UIColor(red: 208.0 / 255, green: 215.0 / 255, blue: 226.0 / 255, alpha: 1), // #D0D7E2
            surface: UIColor(red: 246.0 / 255, green: 248.0 / 255, blue: 251.0 / 255, alpha: 1),    // #F6F8FB
            border: UIColor(red: 148.0 / 255, green: 163.0 / 255, blue: 184.0 / 255, alpha: 0.6),   // rgba(148,163,184,0.6)
            hairline: UIColor(red: 148.0 / 255, green: 163.0 / 255, blue: 184.0 / 255, alpha: 0.6),
            paper: UIColor(red: 11.0 / 255, green: 17.0 / 255, blue: 32.0 / 255, alpha: 1),         // #0B1120
            silver: UIColor(red: 11.0 / 255, green: 17.0 / 255, blue: 32.0 / 255, alpha: 1),
            secondary: UIColor(red: 51.0 / 255, green: 65.0 / 255, blue: 85.0 / 255, alpha: 1),     // #334155
            cyan: UIColor(red: 0.0 / 255, green: 82.0 / 255, blue: 204.0 / 255, alpha: 1),          // #0052CC
            blue: UIColor(red: 0.0 / 255, green: 68.0 / 255, blue: 179.0 / 255, alpha: 1),          // #0044B3
            green: UIColor(red: 4.0 / 255, green: 120.0 / 255, blue: 87.0 / 255, alpha: 1),         // #047857
            amber: UIColor(red: 180.0 / 255, green: 83.0 / 255, blue: 9.0 / 255, alpha: 1),         // #B45309
            red: UIColor(red: 200.0 / 255, green: 16.0 / 255, blue: 46.0 / 255, alpha: 1),          // #C8102E
            speedRedText: UIColor(red: 200.0 / 255, green: 16.0 / 255, blue: 46.0 / 255, alpha: 1),
            unlitSlot: UIColor(red: 148.0 / 255, green: 163.0 / 255, blue: 184.0 / 255, alpha: 1),  // #94A3B8
            batteryStroke: UIColor(red: 51.0 / 255, green: 65.0 / 255, blue: 85.0 / 255, alpha: 0.9)
        )
    }

    private static let frameSize = CGSize(width: 800, height: 480)
    private static let scaleMaxSpeed = 60.0
    private var instrumentProfile: YadeaInstrumentProfile
    private var previewAspectConstraint: NSLayoutConstraint?
    private var outputSize: CGSize {
        if instrumentProfile == .fiveInch { return Self.frameSize }
        return CGSize(width: instrumentProfile.width, height: instrumentProfile.height)
    }

    private let onFrame: (CGImage, Bool, Date) -> Void
    private let closeButtonTitle: String
    private let onStop: () -> Void
    private let onThemeChanged: (DashboardThemeMode) -> Void
    private let onStyleChanged: (DashboardStyle) -> Void
    private let bmsReadingProvider: () -> ANTBMSReading?
    private let onLog: (String) -> Void
    private let systemIsLightProvider: () -> Bool
    private let frameInterval: TimeInterval
    private let locationManager = CLLocationManager()

    private let headingLabel = UILabel()
    private let styleBadgeLabel = UILabel()
    private let previewCard = UIView()
    private let preview = UIImageView()
    private let styleControl = UISegmentedControl(items: DashboardStyle.selectableCases.map(\.shortTitle))
    private let themeControl = UISegmentedControl(items: DashboardThemeMode.allCases.map(\.title))
    private static let speedCap25StorageKey = "yadeaDashboardSpeedCap25"
    private static let speedCap25LimitKmh = 25.0
    private var speedCap25Enabled: Bool = UserDefaults.standard.bool(forKey: "yadeaDashboardSpeedCap25")
    private let speedCap25Switch = UISwitch()
    private var displayMaxSpeedKmh: Double {
        speedCap25Enabled ? min(maxSpeedKmh, Self.speedCap25LimitKmh) : maxSpeedKmh
    }
    private let navRenderer = AeroNavDashboardRenderer()
    private let navMotion = YadeaRideMotion()
    private var navConfig = NavFirstConfig.saved
    private var navSection: UIView?
    private let navMapButton = UIButton(type: .system)
    private let navPresetButton = UIButton(type: .system)
    private let navSlotAButton = UIButton(type: .system)
    private let navSlotBButton = UIButton(type: .system)
    private let navLimitButton = UIButton(type: .system)
    private var navEnergyWh = 0.0
    private var navDistanceKm = 0.0
    private let trackRenderer = TrackDashboardRenderer()
    private var trackConfig = TrackV4Config.saved
    private var trackAnimator = TrackAccelAnimator()
    private var trackRise = TrackRiseGate()
    private var trackSparklineSamples: [CGFloat] = []
    private let trackEffectsToggle = UISwitch()
    private let trackBootModeButton = UIButton(type: .system)
    private let trackBootPreviewButton = UIButton(type: .system)
    private let trackPresetControl = UISegmentedControl(items: TrackV4Preset.allCases.map(\.title))
    private let trackRightModeButton = UIButton(type: .system)
    private let trackLyricsToggle = UISwitch()
    private let trackLimitButton = UIButton(type: .system)
    private let trackResetRecordsButton = UIButton(type: .system)
    private let trackLeftSlotButtons: [UIButton] = (0..<3).map { _ in UIButton(type: .system) }
    private let trackBottomSlotButtons: [UIButton] = (0..<4).map { _ in UIButton(type: .system) }
    private var trackSection: UIView?
    private var trackParking = TrackParkingState()
    private var trackRecentLocations: [CLLocation] = []
    private var trackSolarLocation: CLLocationCoordinate2D?
    private var didTriggerInitialTrackBoot = false
    private var currentLiveKmh: Double = 0
    private let dialFontButton = UIButton(type: .system)
    private var dialFontRow: UIView?
    private var dialFontHairline: UIView?
    private let widgetsSectionStack = UIStackView()
    private let presetButton = UIButton(type: .system)
    private let leftModeControl = UISegmentedControl(items: DashboardSideLayoutMode.allCases.map(\.title))
    private let leftLargeButton = UIButton(type: .system)
    private let leftTopButton = UIButton(type: .system)
    private let leftBottomButton = UIButton(type: .system)
    private var leftLargeRow: UIView?
    private var leftTopRow: UIView?
    private var leftBottomRow: UIView?
    private let rightModeControl = UISegmentedControl(items: DashboardSideLayoutMode.allCases.map(\.title))
    private let rightLargeButton = UIButton(type: .system)
    private let rightTopButton = UIButton(type: .system)
    private let rightBottomButton = UIButton(type: .system)
    private var rightLargeRow: UIView?
    private var rightTopRow: UIView?
    private var rightBottomRow: UIView?
    private let navigationButton = UIButton(type: .system)
    private let stopButton = UIButton(type: .system)
    private var sectionLabels: [UILabel] = []
    private let navigation = AmapRideNavigation()
    private var navigationSearch: Task<Void, Never>?
    private let statusLabel = UILabel()
    private var style: DashboardStyle
    private var themeMode: DashboardThemeMode
    private var switcherVisibleUntil: TimeInterval = 0
    private var projectionStatus = "正在准备仪表投屏"
    private var frameTimer: Timer?
    private var tripStartedAt: TimeInterval?
    private var lastFix: CLLocation?
    private var distanceAnchor: CLLocation?
    private var rideTrail: [CLLocation] = []
    private var tripMeters: CLLocationDistance = 0
    private var maxSpeedKmh: Double = 0
    private var peakPowerKW: Double = 0
    private var peakG: Double = 0
    private var smoothedG: Double = 0
    private var lastSpeedSample: (speedMps: Double, timestamp: TimeInterval)?
    private var needleSpeed: Double?
    private var lastRenderKey: String?
    private var locationIssue: String?
    private var isVisible = false
    private var isStopped = false
    private var didRequestLocation = false
    private var isLocating = false
    var isUpdatingLocationInBackground: Bool {
        !isStopped && isLocating && locationManager.allowsBackgroundLocationUpdates
    }
    private var priorIdleTimerSetting: Bool?
    private var priorBatteryMonitoring = false

    private let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private lazy var renderer = makeRenderer()

    private func makeRenderer() -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: outputSize, format: format)
    }

    func setInstrumentProfile(_ profile: YadeaInstrumentProfile) {
        guard instrumentProfile != profile else { return }
        instrumentProfile = profile
        renderer = makeRenderer()
        if isViewLoaded { updatePreviewAspect() }
        lastRenderKey = nil
        renderFrame()
    }

    private func updatePreviewAspect() {
        previewAspectConstraint?.isActive = false
        let ratio = outputSize.height / outputSize.width
        let constraint = preview.heightAnchor.constraint(equalTo: preview.widthAnchor, multiplier: ratio)
        constraint.isActive = true
        previewAspectConstraint = constraint
    }

    init(frameRate: Int,
         instrumentProfile: YadeaInstrumentProfile = .fiveInch,
         style: DashboardStyle = .saved,
         themeMode: DashboardThemeMode = .saved,
         systemIsLight: @escaping () -> Bool = { false },
         onThemeChanged: @escaping (DashboardThemeMode) -> Void = { _ in },
         onStyleChanged: @escaping (DashboardStyle) -> Void = { _ in },
         bmsReading: @escaping () -> ANTBMSReading? = { nil },
         onLog: @escaping (String) -> Void = { _ in },
         closeButtonTitle: String = "返回 CarPlay 画面",
         onFrame: @escaping (CGImage, Bool, Date) -> Void,
         onStop: @escaping () -> Void) {
        frameInterval = 1 / Double(max(1, frameRate))
        self.instrumentProfile = instrumentProfile
        self.style = style
        self.themeMode = themeMode
        self.systemIsLightProvider = systemIsLight
        bmsReadingProvider = bmsReading
        self.onLog = onLog
        self.onThemeChanged = onThemeChanged
        self.onStyleChanged = onStyleChanged
        self.onFrame = onFrame
        self.closeButtonTitle = closeButtonTitle
        self.onStop = onStop
        super.init(nibName: nil, bundle: nil)
    }

    private var activePalette: Palette {
        let isLight: Bool
        switch themeMode {
        case .light: isLight = true
        case .dark: isLight = false
        case .auto:
            if (style == .track || style == .navFirst), let coordinate = trackSolarLocation {
                isLight = TrackDaylight.isDaylight(at: Date(), latitude: coordinate.latitude, longitude: coordinate.longitude)
            } else {
                isLight = isViewLoaded
                    ? (traitCollection.userInterfaceStyle == .light)
                    : systemIsLightProvider()
            }
        }
        return isLight ? .light : .dark
    }

    func setStyle(_ nextStyle: DashboardStyle, persist: Bool = true, showHUD: Bool = false) {
        let resolved: DashboardStyle = nextStyle.isSelectable ? nextStyle : .mPower
        let switchedToTrack = (style != resolved && resolved == .track)
        if style != resolved {
            resetTrackStreams()
            trackParking = TrackParkingState()
            if resolved == .navFirst {
                navRenderer.startBoot()
                if isVisible { navMotion.start() }
            } else if style == .navFirst {
                navRenderer.stop()
                navMotion.stop()
            }
        }
        style = resolved
        if persist { resolved.save() }
        if showHUD {
            switcherVisibleUntil = ProcessInfo.processInfo.systemUptime + 3.2
        }
        if switchedToTrack && isVisible {
            trackRenderer.triggerBootAnimation(mode: trackConfig.bootMode, currentSpeedKmh: currentLiveKmh)
        }
        if isViewLoaded {
            styleControl.selectedSegmentIndex = resolved.segmentIndex
            headingLabel.text = "YadaFlow"
            styleBadgeLabel.text = "  \(resolved.title)  "
            updateDynamicSectionsVisibility()
        }
        lastRenderKey = nil
        renderFrame()
    }

    private func resetTrackStreams() {
        trackRise.reset()
        trackRenderer.cancelStreamTest()
    }

    func notifyInstrumentConnected() {
        guard !isStopped else { return }
        resetTrackStreams()
        // A recovered link needs current guidance, not a second boot sequence.
        if navigation.destination != nil {
            lastRenderKey = nil
            renderFrame()
            return
        }
        didTriggerInitialTrackBoot = true
        if style == .navFirst {
            navRenderer.startBoot()
            lastRenderKey = nil
        }
        if style == .track {
            trackRenderer.triggerBootAnimation(mode: trackConfig.bootMode, currentSpeedKmh: currentLiveKmh)
            lastRenderKey = nil
            if isVisible { renderFrame() }
        }
    }

    func cycleStyle(step: Int = 1) {
        let available = DashboardStyle.allCases.filter(\.isSelectable)
        guard !available.isEmpty else { return }
        let currentIndex = available.firstIndex(of: style) ?? 0
        let idx = (currentIndex + step % available.count + available.count) % available.count
        let next = available[idx]
        setStyle(next, persist: true, showHUD: true)
        onStyleChanged(next)
    }

    func toggleSwitcherHUD() {
        let now = ProcessInfo.processInfo.systemUptime
        if switcherVisibleUntil > now {
            switcherVisibleUntil = 0
        } else {
            switcherVisibleUntil = now + 4.0
        }
        lastRenderKey = nil
        renderFrame()
    }

    func setThemeMode(_ mode: DashboardThemeMode, persist: Bool = true, showHUD: Bool = false) {
        themeMode = mode
        if persist { mode.save() }
        if showHUD {
            switcherVisibleUntil = ProcessInfo.processInfo.systemUptime + 3.0
        }
        if isViewLoaded {
            themeControl.selectedSegmentIndex = mode.rawValue
            applyChromeTheme()
        }
        lastRenderKey = nil
        renderFrame()
    }

    func toggleLightDark(showHUD: Bool = true) {
        let next: DashboardThemeMode = activePalette.isLight ? .dark : .light
        setThemeMode(next, persist: true, showHUD: showHUD)
        onThemeChanged(next)
    }

    private var sideWidgetsConfig: DashboardSideWidgetsConfig = .saved
    private var dialFont: DashboardDialFont = .saved
    private var lastTelemetrySmoothTime: TimeInterval = 0
    private var emaPowerKW: Double?
    private var emaCurrentA: Double?
    private var emaGValue: Double = 0
    private var emaWhPerKm: Double = 28.0
    private var peakCurrentA: Double = 0

    private enum AccelTimerPhase: Int { case ready = 0, running = 1, done = 2 }
    private struct AccelTimerState {
        let targetKmh: Double
        let storageKey: String
        var phase: AccelTimerPhase = .ready
        var startTime: TimeInterval = 0
        var elapsedSeconds: Double = 0
        var bestSeconds: Double?

        init(targetKmh: Double, storageKey: String) {
            self.targetKmh = targetKmh
            self.storageKey = storageKey
            let v = UserDefaults.standard.double(forKey: storageKey)
            self.bestSeconds = v > 0.3 ? v : nil
        }

        mutating func update(now: TimeInterval, speedKmh: Double) {
            switch phase {
            case .ready:
                if speedKmh >= 2.0 {
                    phase = .running
                    startTime = now
                    elapsedSeconds = 0
                }
            case .running:
                elapsedSeconds = max(0, now - startTime)
                if speedKmh >= targetKmh {
                    phase = .done
                    if elapsedSeconds >= 0.4 && elapsedSeconds <= 60.0 {
                        if bestSeconds == nil || elapsedSeconds < bestSeconds! {
                            bestSeconds = elapsedSeconds
                            UserDefaults.standard.set(elapsedSeconds, forKey: storageKey)
                        }
                    }
                } else if speedKmh < 0.8 && elapsedSeconds > 1.5 {
                    phase = .ready
                    elapsedSeconds = 0
                }
            case .done:
                if speedKmh < 1.0 {
                    phase = .ready
                }
            }
        }

        mutating func reset() {
            phase = .ready
            startTime = 0
            elapsedSeconds = 0
            bestSeconds = nil
            UserDefaults.standard.removeObject(forKey: storageKey)
        }

        var cacheKey: String {
            "\(phase.rawValue)|\(Int((elapsedSeconds * 20).rounded()))|\(Int(((bestSeconds ?? 0) * 100).rounded()))"
        }
    }

    private var accel30 = AccelTimerState(targetKmh: 30.0, storageKey: "yadeaAccelBest030")
    private var accel40 = AccelTimerState(targetKmh: 40.0, storageKey: "yadeaAccelBest040")
    private var accel50 = AccelTimerState(targetKmh: 50.0, storageKey: "yadeaAccelBest050")

    private var requestedMediaLibraryAuth = false

    struct MediaSnapshot {
        let title: String
        let artist: String
        let artwork: UIImage?
        let elapsed: TimeInterval
        let duration: TimeInterval
        let isPlaying: Bool
        var cacheKey: String {
            let safeElapsed = elapsed.isFinite ? Int(max(0, min(elapsed, 86_400))) : 0
            let safeDuration = duration.isFinite ? Int(max(0, min(duration, 86_400))) : 0
            return "\(title)|\(artist)|\(safeElapsed)|\(safeDuration)|\(isPlaying ? 1 : 0)"
        }
    }

    private var cachedLyric: (id: MPMediaEntityPersistentID, line: String?)?

    private func usesMusicWidget() -> Bool {
        let cfg = sideWidgetsConfig
        let leftHasMusic = (cfg.leftMode == .single && cfg.leftLarge == .fullMusic) ||
            (cfg.leftMode == .split && (cfg.leftTop == .compactMusic || cfg.leftBottom == .compactMusic))
        let rightHasMusic = (cfg.rightMode == .single && cfg.rightLarge == .fullMusic) ||
            (cfg.rightMode == .split && (cfg.rightTop == .compactMusic || cfg.rightBottom == .compactMusic))
        return leftHasMusic || rightHasMusic
    }

    private func currentMediaSnapshot() -> MediaSnapshot? {
        let needsMedia: Bool
        if style == .track {
            switch trackConfig.rightCardMode {
            case .musicOnly: needsMedia = true
            case .autoNavFirst: needsMedia = navigation.destination == nil
            case .navOnly, .pitTelemetry: needsMedia = false
            }
        } else {
            needsMedia = style == .navFirst
                ? (navConfig.slotA == .music || (instrumentProfile != .fourThreeInch && navConfig.slotB == .music))
                : usesMusicWidget()
        }
        guard needsMedia else { return nil }
        // 避免在缺少媒体库授权或后台未授权状态下访问 systemMusicPlayer 触发系统权限异常
        let status = MPMediaLibrary.authorizationStatus()
        switch status {
        case .authorized:
            break
        case .notDetermined:
            if !requestedMediaLibraryAuth, UIApplication.shared.applicationState == .active {
                requestedMediaLibraryAuth = true
                MPMediaLibrary.requestAuthorization { [weak self] newStatus in
                    guard newStatus == .authorized else { return }
                    DispatchQueue.main.async {
                        self?.lastRenderKey = nil
                        self?.renderFrame()
                    }
                }
            }
            return nil
        default:
            return nil
        }

        // 受 iOS 沙盒限制，仅通过 systemMusicPlayer 同步系统媒体播放状态
        let player = MPMusicPlayerController.systemMusicPlayer
        guard let item = player.nowPlayingItem else { return nil }
        let title = item.title ?? "正在播放"
        let artist = item.artist ?? item.albumTitle ?? "Apple Music"
        let secondaryText: String
        if instrumentProfile.isWide, item.mediaType.contains(.music), item.persistentID != 0 {
            if cachedLyric?.id != item.persistentID {
                let line = item.lyrics?.split(whereSeparator: \.isNewline).lazy
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
                cachedLyric = (item.persistentID, line)
            }
            secondaryText = cachedLyric?.line ?? artist
        } else {
            secondaryText = artist
        }
        let rawDuration = item.playbackDuration
        let duration: TimeInterval = (rawDuration.isFinite && rawDuration > 0) ? min(rawDuration, 86_400) : 0
        let rawElapsed = player.currentPlaybackTime
        let safeElapsed: TimeInterval = (rawElapsed.isFinite && rawElapsed > 0) ? min(rawElapsed, 86_400) : 0
        let elapsed = duration > 0 ? min(safeElapsed, duration) : safeElapsed
        let artwork = item.artwork?.image(at: CGSize(width: 128, height: 128))
        return MediaSnapshot(title: title, artist: secondaryText, artwork: artwork,
                             elapsed: elapsed, duration: duration,
                             isPlaying: player.playbackState == .playing)
    }

    private func updateTelemetryAndAccel(now: TimeInterval, speedKmh: Double, speedValid: Bool, bms: ANTBMSReading?) {
        let dt = lastTelemetrySmoothTime > 0 ? min(max(now - lastTelemetrySmoothTime, 0.01), 1.0) : 0.15
        lastTelemetrySmoothTime = now
        let alpha = 1.0 - exp(-dt / 0.15) // 150ms EMA smoothing

        emaGValue = emaGValue + (peakG - emaGValue) * alpha
        if let power = bms?.reportedPower {
            let rawKW = Double(power) / 1000.0
            emaPowerKW = emaPowerKW.map { $0 + (rawKW - $0) * alpha } ?? rawKW
            if speedValid, speedKmh >= 6 {
                navDistanceKm += speedKmh * dt / 3600
                navEnergyWh += Double(power) * dt / 3600
            }
            if speedValid, speedKmh >= 6.0, rawKW > 0.02 {
                let instWhKm = min(max((rawKW * 1000.0) / speedKmh, 5.0), 120.0)
                emaWhPerKm = emaWhPerKm + (instWhKm - emaWhPerKm) * min(alpha * 0.25, 0.15)
            }
        } else {
            navDistanceKm = 0
            navEnergyWh = 0
            emaPowerKW = nil
        }
        if let rawA = bms?.reportedCurrent {
            emaCurrentA = emaCurrentA.map { $0 + (rawA - $0) * alpha } ?? rawA
            peakCurrentA = max(peakCurrentA, abs(rawA))
        } else {
            emaCurrentA = nil
        }

        guard speedValid else { return }
        accel30.update(now: now, speedKmh: speedKmh)
        accel40.update(now: now, speedKmh: speedKmh)
        accel50.update(now: now, speedKmh: speedKmh)
    }

    func setSideWidgetsConfig(_ config: DashboardSideWidgetsConfig, persist: Bool = true) {
        if persist { config.save() }
        guard sideWidgetsConfig != config else { return }
        sideWidgetsConfig = config
        if isViewLoaded {
            refreshWidgetControls()
        }
        lastRenderKey = nil
        renderFrame()
    }

    func setDialFont(_ font: DashboardDialFont, persist: Bool = true) {
        if persist { font.save() }
        guard dialFont != font else { return }
        dialFont = font
        if isViewLoaded {
            refreshDialFontControl()
        }
        lastRenderKey = nil
        renderFrame()
    }

    func refreshSystemAppearance() {
        guard themeMode == .auto else { return }
        if isViewLoaded { applyChromeTheme() }
        lastRenderKey = nil
        renderFrame()
    }

    @objc private func styleControlChanged() {
        let next = DashboardStyle.fromSegmentIndex(styleControl.selectedSegmentIndex)
        setStyle(next, persist: true, showHUD: false)
        onStyleChanged(next)
    }

    @objc private func themeControlChanged() {
        let mode = DashboardThemeMode(rawValue: themeControl.selectedSegmentIndex) ?? .auto
        setThemeMode(mode, persist: true, showHUD: false)
        onThemeChanged(mode)
    }

    @objc private func leftModeChanged() {
        let mode = DashboardSideLayoutMode(rawValue: leftModeControl.selectedSegmentIndex) ?? .single
        var next = sideWidgetsConfig
        next.leftMode = mode
        next.autoSwitchRightBottomToBMS = false
        setSideWidgetsConfig(next, persist: true)
    }

    @objc private func rightModeChanged() {
        let mode = DashboardSideLayoutMode(rawValue: rightModeControl.selectedSegmentIndex) ?? .split
        var next = sideWidgetsConfig
        next.rightMode = mode
        next.autoSwitchRightBottomToBMS = false
        setSideWidgetsConfig(next, persist: true)
    }

    private func applyChromeTheme() {
        switch themeMode {
        case .auto: overrideUserInterfaceStyle = .unspecified
        case .light: overrideUserInterfaceStyle = .light
        case .dark: overrideUserInterfaceStyle = .dark
        }
        let palette = activePalette
        view.backgroundColor = .systemGroupedBackground
        headingLabel.textColor = .label
        styleBadgeLabel.textColor = .systemBlue
        styleBadgeLabel.backgroundColor = UIColor.systemBlue.withAlphaComponent(palette.isLight ? 0.12 : 0.20)
        previewCard.backgroundColor = .secondarySystemGroupedBackground
        previewCard.layer.borderColor = UIColor.separator.cgColor
        preview.backgroundColor = palette.background
        statusLabel.textColor = .secondaryLabel
        for label in sectionLabels {
            label.textColor = .secondaryLabel
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if themeMode == .auto,
           previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            refreshSystemAppearance()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("DashboardViewController requires callbacks.")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        configureView()

        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .automotiveNavigation
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.pausesLocationUpdatesAutomatically = false

        let notifications = NotificationCenter.default
        notifications.addObserver(self, selector: #selector(appDidBecomeActive(_:)),
                                  name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isVisible = true
        startUpdates()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isVisible = false
        endUpdates()
    }

    func updateStatus(_ message: String) {
        guard !isStopped else { return }
        let formatted = message
        projectionStatus = formatted
        statusLabel.text = formatted
    }

    @objc private func appDidBecomeActive(_ notification: Notification) {
        guard isVisible, !isStopped else { return }
        guard frameTimer != nil else { startUpdates(); return }
        // A lock/unlock does not recreate the controller or its existing timer.
        updateLocationAuthorization()
        lastRenderKey = nil
        renderFrame()
    }

    private func startUpdates() {
        guard isVisible, !isStopped, frameTimer == nil,
              UIApplication.shared.applicationState == .active else { return }
        if tripStartedAt == nil {
            tripStartedAt = ProcessInfo.processInfo.systemUptime
        }
        if style == .navFirst {
            navMotion.start()
            if !didTriggerInitialTrackBoot { navRenderer.startBoot() }
        }
        if !didTriggerInitialTrackBoot && style == .track {
            didTriggerInitialTrackBoot = true
            trackRenderer.triggerBootAnimation(mode: trackConfig.bootMode, currentSpeedKmh: currentLiveKmh)
        }

        let timer = Timer(timeInterval: frameInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.renderFrame() }
        }
        frameTimer = timer
        priorIdleTimerSetting = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        priorBatteryMonitoring = UIDevice.current.isBatteryMonitoringEnabled
        UIDevice.current.isBatteryMonitoringEnabled = true
        RunLoop.main.add(timer, forMode: .common)
        updateLocationAuthorization()
        renderFrame()
    }

    private func endUpdates() {
        guard frameTimer != nil else { return }
        if let priorIdleTimerSetting {
            UIApplication.shared.isIdleTimerDisabled = priorIdleTimerSetting
            self.priorIdleTimerSetting = nil
        }
        UIDevice.current.isBatteryMonitoringEnabled = priorBatteryMonitoring
        frameTimer?.invalidate()
        frameTimer = nil
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
        isLocating = false
        lastFix = nil
        distanceAnchor = nil
        rideTrail.removeAll()
        trackRecentLocations.removeAll()
        trackParking = TrackParkingState()
        trackAnimator.resetSession()
        resetTrackStreams()
        navMotion.stop()
        navRenderer.stop()
        trackRenderer.stopBootAnimation()
        didTriggerInitialTrackBoot = false
        currentLiveKmh = 0
        trackSparklineSamples.removeAll()
        trackSolarLocation = nil
        locationIssue = nil
        lastSpeedSample = nil
        smoothedG = 0
        peakG = 0
        needleSpeed = nil
        lastRenderKey = nil
    }

    // Also called by the receiver on remote exit or terminal connection loss.
    // Invalidate producers before removing the published frame and dismissing.
    func endProjectionSession() {
        guard !isStopped else { return }
        isStopped = true
        navigationSearch?.cancel()
        navigation.stop()
        endUpdates()
    }

    @objc private func stopProjection() {
        guard !isStopped else { return }
        endProjectionSession()
        onStop()
    }

    private var hasRideAuthorization: Bool {
        let status = locationManager.authorizationStatus
        return status == .authorizedAlways || status == .authorizedWhenInUse
    }

    private func usableFix(at now: Date) -> CLLocation? {
        guard isLocating, hasRideAuthorization, locationIssue == nil, let fix = lastFix,
              RideFramePolicy.accepts(fix.timestamp, now: now) else { return nil }
        return fix
    }

    private var navigationFix: CLLocation? {
        guard let fix = usableFix(at: Date()), (0...40).contains(fix.horizontalAccuracy) else { return nil }
        return fix
    }

    @objc private func openNavigation() {
        guard presentedViewController == nil, navigationSearch == nil else { return }
        do {
            let useAmap = UserDefaults.standard.bool(forKey: "navigationUseAmap")
            let key = useAmap ? (try AmapRideKey.load() ?? "") : ""
            let alert = UIAlertController(title: key.isEmpty ? "Apple 骑行导航" : "高德电动自行车导航", message: key.isEmpty ? "使用 Apple 地图搜索和规划骑行路线，将发送当前位置。部分地区可能没有骑行路线。" : "搜索和规划路线时将向高德发送当前位置。", preferredStyle: .alert)
            alert.addTextField {
                $0.placeholder = "输入目的地"
                $0.returnKeyType = .search
                $0.clearButtonMode = .whileEditing
            }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            alert.addAction(UIAlertAction(title: "搜索", style: .default) { [weak self, weak alert] _ in
                let keyword = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                self?.searchNavigationPlaces(keyword, service: AmapRideService(key: key))
            })
            if navigation.destination != nil {
                alert.addAction(UIAlertAction(title: "结束导航", style: .destructive) { [weak self] _ in
                    self?.navigation.stop()
                    self?.renderFrame()
                })
            }
            alert.addAction(UIAlertAction(title: key.isEmpty ? "切换到高德" : "切换到 Apple 地图", style: .default) { [weak self] _ in
                if key.isEmpty, (try? AmapRideKey.load()) == nil { self?.showNavigationKey(); return }
                UserDefaults.standard.set(key.isEmpty, forKey: "navigationUseAmap")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.openNavigation() }
            })
            alert.addAction(UIAlertAction(title: "配置高德 Key", style: .default) { [weak self] _ in
                self?.showNavigationKey()
            })
            present(alert, animated: true)
        } catch {
            showNavigationMessage(error.localizedDescription)
        }
    }

    private func showNavigationKey() {
        let alert = UIAlertController(title: "高德 Web 服务 Key", message: "在高德开放平台申请「Web 服务」类型的 Key。Key 保存在本机钥匙串。搜索和规划路线时，当前位置会发送给高德。", preferredStyle: .alert)
        alert.addTextField {
            $0.placeholder = "粘贴 Web 服务 Key"
            $0.isSecureTextEntry = true
            $0.autocorrectionType = .no
            $0.autocapitalizationType = .none
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            let key = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { self?.showNavigationMessage("请粘贴 Web 服务 Key。"); return }
            do {
                try AmapRideKey.save(key)
                UserDefaults.standard.set(true, forKey: "navigationUseAmap")
                self?.navigation.stop()
                self?.renderFrame()
            } catch {
                self?.showNavigationMessage(error.localizedDescription)
            }
        })
        presentNavigationDialog(alert)
    }

    private func searchNavigationPlaces(_ keyword: String, service: AmapRideService) {
        guard !keyword.isEmpty else { showNavigationMessage("请输入目的地。"); return }
        guard let fix = navigationFix else { showNavigationMessage("等待手机获取精准定位后再搜索。"); return }
        navigationButton.isEnabled = false
        navigationButton.configuration?.title = "正在搜索目的地…"
        let origin = AmapRideCoordinate(gps: fix.coordinate)
        navigationSearch = Task { [weak self] in
            do {
                let places = try await service.search(keyword, near: origin)
                guard !Task.isCancelled, let self else { return }
                self.finishNavigationSearch()
                if places.isEmpty {
                    self.showNavigationMessage("没有找到目的地，可加上城市或更具体的名称。")
                } else {
                    self.showNavigationPlaces(places, service: service)
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.finishNavigationSearch()
                self.showNavigationMessage((error as? AmapRideError)?.localizedDescription ?? "无法连接地图服务，请检查蜂窝数据或网络。")
            }
        }
    }

    private func finishNavigationSearch() {
        navigationSearch = nil
        navigationButton.isEnabled = true
        navigationButton.configuration?.title = "骑行导航"
    }

    private func showNavigationPlaces(_ places: [AmapRidePlace], service: AmapRideService) {
        let alert = UIAlertController(title: "选择目的地", message: nil, preferredStyle: .actionSheet)
        for place in places {
            let title = place.address.isEmpty ? place.name : "\(place.name) · \(place.address)"
            alert.addAction(UIAlertAction(title: String(title.prefix(48)), style: .default) { [weak self] _ in
                guard let self else { return }
                guard let fix = self.navigationFix else {
                    self.showNavigationMessage("手机定位已过期，请重试。")
                    return
                }
                if !self.style.isSelectable { self.setStyle(.mPower, persist: false) }
                self.navigation.start(place, from: fix, service: service)
                self.renderFrame()
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.popoverPresentationController?.sourceView = navigationButton
        alert.popoverPresentationController?.sourceRect = navigationButton.bounds
        presentNavigationDialog(alert)
    }

    private func showNavigationMessage(_ message: String) {
        let alert = UIAlertController(title: "骑行导航", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .cancel))
        presentNavigationDialog(alert)
    }

    private func presentNavigationDialog(_ dialog: UIAlertController) {
        if let current = presentedViewController, !current.isBeingDismissed {
            current.dismiss(animated: true) { [weak self] in
                self?.presentNavigationDialog(dialog)
            }
        } else if presentedViewController != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.presentNavigationDialog(dialog)
            }
        } else if isVisible, !isStopped {
            present(dialog, animated: true)
        }
    }

    private func updateLocationAuthorization() {
        guard frameTimer != nil else { return }
        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            guard !isLocating, UIApplication.shared.applicationState == .active else { return }
            isLocating = true
            locationManager.allowsBackgroundLocationUpdates = true
            locationManager.showsBackgroundLocationIndicator = true
            locationManager.startUpdatingLocation()
        case .notDetermined:
            guard !didRequestLocation, UIApplication.shared.applicationState == .active else { return }
            didRequestLocation = true
            locationManager.requestWhenInUseAuthorization()
        case .restricted, .denied:
            trackRise.reset()
            locationManager.stopUpdatingLocation()
            locationManager.allowsBackgroundLocationUpdates = false
            isLocating = false
            lastFix = nil
            distanceAnchor = nil
            trackRecentLocations.removeAll()
            trackParking = TrackParkingState()
            trackSolarLocation = nil
            renderFrame()
        @unknown default:
            break
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            self?.updateLocationAuthorization()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let receivedAt = Date()
        Task { @MainActor [weak self] in
            self?.recordLocations(locations, receivedAt: receivedAt)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.frameTimer != nil, self.isLocating else { return }
            self.trackRise.reset()
            self.locationIssue = "GPS 暂不可用"
            self.distanceAnchor = nil
            self.lastSpeedSample = nil
            if (error as? CLError)?.code == .denied {
                self.updateLocationAuthorization()
            }
            self.renderFrame()
        }
    }

    private func recordLocations(_ locations: [CLLocation], receivedAt: Date) {
        guard !isStopped, frameTimer != nil, isLocating, hasRideAuthorization else { return }
        let previous = lastFix?.timestamp
        let now = Date()
        for location in locations {
            let age = now.timeIntervalSince(location.timestamp)
            // Only new fixes count. Repainting a 1 Hz sample at 10 fps must not create acceleration.
            guard CLLocationCoordinate2DIsValid(location.coordinate) else { continue }
            if style == .track, trackConfig.performanceMode {
                let uptime = ProcessInfo.processInfo.systemUptime
                if trackRenderer.isAnimatingOrTesting(at: uptime) ||
                    lastFix.map({ $0.timestamp > location.timestamp }) == true {
                    trackRise.reset()
                } else if lastFix?.timestamp != location.timestamp {
                    trackRise.push(time: uptime - age, kmh: location.speed * 3.6,
                                   accuracy: location.speedAccuracy, positionError: location.horizontalAccuracy,
                                   now: uptime)
                }
            }
            guard RideFramePolicy.accepts(location.timestamp, now: now),
                  location.horizontalAccuracy.isFinite, location.horizontalAccuracy >= 0,
                  lastFix.map({ $0.timestamp < location.timestamp }) ?? true else { continue }
            locationIssue = nil
            lastFix = location
            if location.horizontalAccuracy <= 30 {
                trackRecentLocations.append(location)
                trackRecentLocations.removeAll { location.timestamp.timeIntervalSince($0.timestamp) > 8 }
            }
            if location.horizontalAccuracy <= 500 {
                trackSolarLocation = location.coordinate
            }
            if location.horizontalAccuracy <= 40 { navigation.update(location) }

            if location.horizontalAccuracy <= 50,
               location.speed.isFinite, location.speed >= 0,
               (0...5).contains(location.speedAccuracy) {
                let kmh = location.speed * 3.6
                if kmh > maxSpeedKmh { maxSpeedKmh = kmh }

                let ts = location.timestamp.timeIntervalSinceReferenceDate
                if let prev = lastSpeedSample {
                    let dt = ts - prev.timestamp
                    if dt >= 0.15, dt <= 3.0 {
                        let rawG = (location.speed - prev.speedMps) / dt / 9.80665
                        let clamped = max(-0.8, min(0.8, rawG))
                        smoothedG = smoothedG * 0.55 + clamped * 0.45
                        if abs(smoothedG) > peakG { peakG = abs(smoothedG) }
                    }
                }
                lastSpeedSample = (location.speed, ts)
            }

            guard location.horizontalAccuracy <= 30 else {
                distanceAnchor = nil
                continue
            }
            guard let anchor = distanceAnchor,
                  location.timestamp.timeIntervalSince(anchor.timestamp) <= 15 else {
                distanceAnchor = location
                continue
            }
            let distance = location.distance(from: anchor)
            let uncertainty = max(4, (anchor.horizontalAccuracy + location.horizontalAccuracy) / 2)
            let seconds = location.timestamp.timeIntervalSince(anchor.timestamp)
            let stationary = (0...5).contains(location.speedAccuracy)
                && (0..<0.6).contains(location.speed)
            if !stationary, distance >= uncertainty, distance <= seconds * 45 + uncertainty {
                tripMeters += distance
                distanceAnchor = location
            }
            if rideTrail.last.map({ location.distance(from: $0) >= 4.0 }) ?? true {
                rideTrail.append(location)
                if rideTrail.count > 64 {
                    rideTrail.removeFirst(rideTrail.count - 64)
                }
            }
        }
        // Publish the newest fix immediately, even if the foreground timer is delayed.
        if let fix = lastFix, previous != fix.timestamp {
            let reading = gpsReading(fix)
            let sample = Int64(fix.timestamp.timeIntervalSince1970 * 1000)
            let delivery = Int(receivedAt.timeIntervalSince(fix.timestamp) * 1000)
            let queued = Int(now.timeIntervalSince(receivedAt) * 1000)
            onLog("[\(style.title)] GPS 样本 \(sample) · \(reading.speed) km/h · 定位回调 \(delivery) ms · 主线程等待 \(queued) ms")
            renderFrame()
        } else if UIApplication.shared.applicationState != .active, usableFix(at: now) == nil {
            renderFrame()
        }
    }

    private func gpsReading(_ fix: CLLocation?) -> (speed: String, kmh: Double?, status: String, valid: Bool) {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            return ("—", nil, "等待定位权限", false)
        case .denied, .restricted:
            return ("—", nil, "定位权限未开启", false)
        default:
            break
        }
        if let locationIssue {
            return ("—", nil, locationIssue, false)
        }
        guard let lastFix = fix else {
            return ("—", nil, "GPS 定位中", false)
        }
        guard lastFix.horizontalAccuracy <= 50 else {
            return ("—", nil, "精度不足", false)
        }
        guard lastFix.speed.isFinite, lastFix.speed >= 0, (0...5).contains(lastFix.speedAccuracy) else {
            return ("—", nil, "暂无速度", false)
        }
        let kmh = lastFix.speed * 3.6
        return (String(format: "%.0f", kmh), kmh, "GPS 实时", true)
    }

    private static func compassText(course: CLLocationDirection) -> String? {
        guard course >= 0, course <= 360 else { return nil }
        let labels = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let index = Int(((course + 22.5).truncatingRemainder(dividingBy: 360)) / 45) % 8
        return "\(labels[index]) \(Int(course.rounded()))°"
    }

    private func renderFrame() {
        guard !isStopped, frameTimer != nil, let tripStartedAt else { return }
        let now = Date()
        // Take a single snapshot so speed, turn instructions and the map expire together.
        let lastFix = usableFix(at: now)
        let navigationFix = lastFix.flatMap { (0...40).contains($0.horizontalAccuracy) ? $0 : nil }
        let nowUptime = ProcessInfo.processInfo.systemUptime
        let showSwitcher = switcherVisibleUntil > nowUptime
        let gps = gpsReading(lastFix)
        if style == .navFirst {
            navMotion.update(gpsSpeedKmh: gps.kmh, fix: lastFix, now: nowUptime)
        }
        let reading: (speed: String, kmh: Double?, status: String, valid: Bool)
        if speedCap25Enabled, gps.valid, let kmh = gps.kmh {
            let capped = min(kmh, Self.speedCap25LimitKmh)
            reading = (String(format: "%.0f", capped), capped, gps.status, gps.valid)
        } else {
            reading = gps
        }
        let bms = bmsReadingProvider()
        if let power = bms?.reportedPower {
            let kw = abs(Double(power)) / 1000.0
            if kw > peakPowerKW { peakPowerKW = kw }
        }
        let seconds = Int(max(0, nowUptime - tripStartedAt))
        let elapsed = seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%02d:%02d", seconds / 60, seconds % 60)
        let distance = String(format: "%.2f", tripMeters / 1000)
        let rawAverage = seconds == 0 ? 0 : tripMeters * 3.6 / Double(seconds)
        let average = speedCap25Enabled ? min(rawAverage, Self.speedCap25LimitKmh) : rawAverage
        let displayMaxSpeed = displayMaxSpeedKmh
        let clock = clockFormatter.string(from: Date())

        // Decay G-force gently toward zero when no fresh GPS delta arrives.
        if let sample = lastSpeedSample,
           Date().timeIntervalSinceReferenceDate - sample.timestamp > 1.5 {
            smoothedG *= 0.82
            if abs(smoothedG) < 0.01 { smoothedG = 0 }
        }

        // Smooth the needle between GPS fixes.
        if reading.valid, let kmh = reading.kmh {
            let target = min(Self.scaleMaxSpeed, kmh)
            let previous = needleSpeed ?? target
            let error = target - previous
            let smoothing = 1 - pow(0.48, frameInterval / 0.1)
            needleSpeed = abs(error) < 0.2 ? target : previous + error * smoothing
        } else {
            needleSpeed = nil
        }

        let needle = needleSpeed.map { Int((720 * $0 / Self.scaleMaxSpeed).rounded()) }
        let guidance = navigation.isFollowing && navigationFix == nil ? AmapRideCue.locating : navigation.cue
        let navigationError = guidance.title == AmapRideCue.retry.title ? guidance.detail : nil
        if navigationButton.configuration?.subtitle != navigationError {
            navigationButton.configuration?.subtitle = navigationError
        }
        let navigationMap = navigation.isFollowing ? navigationFix.flatMap { navigation.mapSnapshot(for: $0) } : nil
        let mapStepKey = navigationMap.map {
            let remBucket = Int(($0.remainingMeters / 5).rounded())
            let course = lastFix.flatMap { (0..<360).contains($0.course) ? $0.course : nil }
            let hdgBucket = Int(((course ?? $0.routeHeadingDegrees) / 2).rounded())
            return "\(remBucket)|\(hdgBucket)|\($0.secondaryTurn?.symbol ?? "")|\($0.secondaryTurn?.distance ?? "")"
        } ?? "none"
        let navigationKey = "\(guidance.symbol)|\(guidance.title)|\(guidance.distance)|\(guidance.detail)|\(mapStepKey)"
        let phoneBattery = UIDevice.current.batteryLevel >= 0 ? Int((UIDevice.current.batteryLevel * 100).rounded()) : -1
        let headingText = lastFix.flatMap { Self.compassText(course: $0.course) }
        let altitudeText: String? = lastFix.flatMap { fix in
            fix.verticalAccuracy >= 0 && fix.verticalAccuracy <= 80 && fix.altitude.isFinite ? "\(Int(fix.altitude.rounded()))m" : nil
        }
        let appearance = activePalette
        let palette = style == .mPower && !appearance.isLight ? Palette.widgetDark : appearance
        let themeKey = palette.isLight ? "L" : "D"
        let bmsKey = bms.map { String($0.dashboardRenderKey) } ?? "none"
        let mediaSnap = currentMediaSnapshot()
        let liveKmh = (style == .track || style == .navFirst) ? (gps.kmh ?? 0) : (needleSpeed ?? 0)
        currentLiveKmh = liveKmh
        var trackAnimSnap: TrackAccelSnapshot?
        if style == .track || style == .navFirst {
            trackRecentLocations.removeAll { $0.timestamp.timeIntervalSinceNow < -8 }
            let movement = zip(trackRecentLocations, trackRecentLocations.dropFirst()).reduce(0.0) { distance, pair in
                distance + pair.0.distance(from: pair.1)
            }
            if let event = trackParking.update(now: nowUptime, speedKmh: gps.kmh, gpsKmh: gps.kmh, movementMeters: movement) {
                let gpsSpeed = gps.kmh.map { String(format: "%.1f", $0) } ?? "--"
                let meters = String(format: "%.1f", movement)
                onLog("[\(style.title)] \(event)；GPS \(gpsSpeed) km/h，位移 \(meters) m")
            }
        }
        if style == .track {
            let sampleNorm = CGFloat(min(1.0, max(0.0, liveKmh / max(1.0, Double(trackConfig.overspeedThreshold)))))
            trackSparklineSamples.append(sampleNorm)
            if trackSparklineSamples.count > 24 {
                trackSparklineSamples.removeFirst(trackSparklineSamples.count - 24)
            }
            trackAnimSnap = trackAnimator.step(
                speedKmh: liveKmh,
                uptime: nowUptime,
                overspeedThreshold: trackConfig.overspeedThreshold,
                externalBest050: accel50.bestSeconds
            )
        }
        let trackStopped = trackParking.isParked
        let weakTrackGPS = (lastFix.map { !(0...30).contains($0.horizontalAccuracy) } ?? true)
        let streamAlpha: CGFloat
        if style == .track, trackConfig.performanceMode, gps.valid, !weakTrackGPS,
           !trackStopped, !trackRenderer.isAnimatingOrTesting(at: nowUptime) {
            streamAlpha = CGFloat(trackRise.level(at: nowUptime))
        } else {
            trackRise.reset()
            streamAlpha = 0
        }
        updateTelemetryAndAccel(now: ProcessInfo.processInfo.systemUptime, speedKmh: liveKmh, speedValid: reading.valid, bms: bms)
        let accelKey = "\(accel30.cacheKey);\(accel40.cacheKey);\(accel50.cacheKey)"
        let mediaKey = mediaSnap?.cacheKey ?? "none"
        var renderKey = "\(style.rawValue)|\(themeKey)|\(dialFont.rawValue)|\(speedCap25Enabled ? 1 : 0)|\(sideWidgetsConfig.cacheKey)|\(showSwitcher ? 1 : 0)|\(reading.speed)|\(reading.status)|\(elapsed)|\(distance)|\(needle ?? -1)|\(Int((emaGValue * 100).rounded()))|\(phoneBattery)|\(headingText ?? "")|\(altitudeText ?? "")|\(bmsKey)|\(navigationKey)|\(accelKey)|\(mediaKey)"
        if style == .track, let anim = trackAnimSnap {
            let trackSpeed = gps.kmh ?? 0
            let temperature = bms?.maximumTemperature ?? -100
            let current = emaCurrentA ?? bms?.reportedCurrent ?? 0
            let maneuver = navigationMap?.nextManeuverMeters ?? -1
            renderKey += "|\(trackStopped)|\(weakTrackGPS)|\(anim.state.rawValue)|\(anim.frameIndex)|\(anim.launchPhase)|\(anim.finishFrame)|\(Int(trackSpeed * 10))|\(Int(temperature.rounded()))|\(Int(current * 10))|\(maneuver)|\(trackConfig.overspeedThreshold)|\(trackConfig.rightCardMode.rawValue)|\(trackConfig.performanceMode ? 1 : 0)|\(trackRenderer.animationRenderToken())"
        }
        if style == .navFirst {
            renderKey += "|\(Int(nowUptime * 10))"
        }
        if renderKey == lastRenderKey && (style != .track || (!trackConfig.performanceMode && !trackRenderer.isAnimatingOrTesting())) { return }

        let image = renderer.image { context in
            let g = context.cgContext
            let profile = instrumentProfile
            if style == .navFirst {
                let consumption = navDistanceKm >= 0.1 && navEnergyWh > 0 ? navEnergyWh / navDistanceKm : nil
                let frame = AeroNavDashboardRenderer.Frame(
                    profile: profile, config: navConfig, light: appearance.isLight, time: nowUptime,
                    speed: reading.kmh, needle: needleSpeed, actual: gps.kmh,
                    limit: trackConfig.overspeedThreshold, parked: trackStopped && gps.valid,
                    fix: navigationFix, cue: guidance, route: navigationMap,
                    clock: clock, heading: navigationFix == nil ? nil : headingText,
                    distance: tripMeters / 1000, elapsed: seconds, maximum: displayMaxSpeed,
                    sprint: accel40.bestSeconds, forwardG: navMotion.forwardG ?? smoothedG,
                    bms: bms, whPerKm: consumption, media: mediaSnap)
                navRenderer.draw(in: g, frame: frame)
                if showSwitcher {
                    g.saveGState()
                    let scale = min(outputSize.width / 800, outputSize.height / 480)
                    g.translateBy(x: (outputSize.width - 800 * scale) / 2, y: (outputSize.height - 480 * scale) / 2)
                    g.scaleBy(x: scale, y: scale)
                    drawThemeSwitcherHUD(in: g, palette: appearance.isLight ? .light : .widgetDark)
                    g.restoreGState()
                }
                return
            }
            if style == .track, let anim = trackAnimSnap {
                let range = bms.flatMap { reading -> Double? in
                    guard let rem = reading.reportedRemaining, let volt = reading.reportedVoltage else { return nil }
                    return min(max(rem * volt / max(8, emaWhPerKm), 0), 999.9)
                }
                let sprint = trackAnimator.bestSprint050 ?? (accel50.phase == .ready ? accel50.bestSeconds : accel50.elapsedSeconds)
                let frame = TrackDashboardRenderer.Frame(
                    profile: profile,
                    config: trackConfig,
                    anim: anim,
                    speed: gps.valid ? gps.kmh : nil,
                    displayedSpeed: reading.valid ? reading.speed : "--",
                    scale: speedCap25Enabled ? 25 : max(Int(Self.scaleMaxSpeed), trackConfig.overspeedThreshold),
                    distance: tripMeters / 1000,
                    elapsed: seconds,
                    average: average,
                    maximum: displayMaxSpeed,
                    sprint050: sprint,
                    sprint030: accel30.phase == .ready ? accel30.bestSeconds : accel30.elapsedSeconds,
                    liveG: smoothedG,
                    peakG: peakG,
                    whPerKm: emaWhPerKm > 0 ? emaWhPerKm : nil,
                    battery: bms,
                    altitudeText: altitudeText,
                    headingText: headingText,
                    clockText: clock,
                    phoneBattery: phoneBattery,
                    range: range,
                    powerKW: emaPowerKW,
                    currentA: emaCurrentA ?? bms?.reportedCurrent,
                    weakGPS: weakTrackGPS,
                    guidance: navigation.destination == nil ? nil : guidance,
                    route: navigationMap,
                    media: mediaSnap,
                    mediaLyric: cachedLyric?.line,
                    stopped: trackStopped,
                    sparklineSamples: trackSparklineSamples
                )
                trackRenderer.draw(in: g, frame: frame, isLight: appearance.isLight, streamAlpha: streamAlpha)
                if showSwitcher {
                    drawThemeSwitcherHUD(in: g, palette: appearance.isLight ? .light : .widgetDark)
                }
                return
            }

            palette.background.setFill()
            context.fill(CGRect(origin: .zero, size: outputSize))
            if profile.isWide {
                g.scaleBy(x: profile.scale, y: profile.scale)
                g.translateBy(x: 0, y: -YadeaInstrumentProfile.instrumentTop)
            } else if profile == .fourThreeInch {
                let scale = min(outputSize.width / Self.frameSize.width, outputSize.height / Self.frameSize.height)
                g.translateBy(x: (outputSize.width - Self.frameSize.width * scale) / 2,
                              y: (outputSize.height - Self.frameSize.height * scale) / 2)
                g.scaleBy(x: scale, y: scale)
            }

            let paper = palette.paper
            let secondary = palette.secondary
            let green = palette.green
            let cyan = palette.cyan
            let amber = palette.amber
            let red = palette.red

            let progress = CGFloat(needle ?? 0) / 720.0
            let currentKmh = needleSpeed ?? 0
            let inRedZone = reading.valid && currentKmh >= 40
            let inAmberZone = reading.valid && currentKmh >= 30 && !inRedZone

            if style == .minimal {
                drawMinimalDashboard(
                    in: g,
                    palette: palette,
                    reading: (reading.speed, reading.status, reading.valid),
                    progress: progress,
                    inRedZone: inRedZone,
                    inAmberZone: inAmberZone,
                    elapsed: elapsed,
                    distance: distance,
                    average: average,
                    clock: clock,
                    phoneBattery: phoneBattery,
                    headingText: headingText,
                    altitudeText: altitudeText,
                    bms: bms
                )
                if showSwitcher {
                    drawThemeSwitcherHUD(in: g, palette: palette)
                }
                return
            }

            // MARK: 1. Clean Borderless Automotive Header (X = 28...772, Y = 68...114, clears Yadea native top status bar)
            // Authentic crisp ///M Power emblem (compact 20pt height)
            let mTop: CGFloat = 76 + profile.topLeftClearance
            let mBot: CGFloat = 96 + profile.topLeftClearance
            let mSkew: CGFloat = 10
            let stripeW: CGFloat = 9.0
            let mStripes: [UIColor] = [
                UIColor(red: 0.11, green: 0.52, blue: 0.90, alpha: 1),
                UIColor(red: 0.20, green: 0.12, blue: 0.62, alpha: 1),
                UIColor(red: 0.86, green: 0.09, blue: 0.13, alpha: 1)
            ]
            for (idx, stripeColor) in mStripes.enumerated() {
                let sx = 28 + CGFloat(idx) * stripeW
                Self.fillPolygon([
                    CGPoint(x: sx + mSkew, y: mTop),
                    CGPoint(x: sx + stripeW + mSkew, y: mTop),
                    CGPoint(x: sx + stripeW, y: mBot),
                    CGPoint(x: sx, y: mBot)
                ], color: stripeColor)
            }
            let silver = palette.silver
            let mx: CGFloat = 57.5
            let ms: CGFloat = 0.40 // 50pt reference -> 20pt (Y = 76...96)
            Self.fillPolygon([
                CGPoint(x: mx + 0 * ms, y: mTop + 50 * ms),
                CGPoint(x: mx + 25 * ms, y: mTop + 0 * ms),
                CGPoint(x: mx + 42 * ms, y: mTop + 0 * ms),
                CGPoint(x: mx + 42 * ms, y: mTop + 23 * ms),
                CGPoint(x: mx + 53.5 * ms, y: mTop + 0 * ms),
                CGPoint(x: mx + 71 * ms, y: mTop + 0 * ms),
                CGPoint(x: mx + 71 * ms, y: mTop + 50 * ms),
                CGPoint(x: mx + 56 * ms, y: mTop + 50 * ms),
                CGPoint(x: mx + 56 * ms, y: mTop + 26 * ms),
                CGPoint(x: mx + 44 * ms, y: mTop + 50 * ms),
                CGPoint(x: mx + 30 * ms, y: mTop + 50 * ms),
                CGPoint(x: mx + 30 * ms, y: mTop + 26 * ms),
                CGPoint(x: mx + 18 * ms, y: mTop + 50 * ms)
            ], color: silver)
            let powerFont = UIFont.systemFont(ofSize: 28, weight: .bold)
            let powerTop = mBot - powerFont.ascender
            Self.draw("Power", in: CGRect(x: 91, y: powerTop, width: 108, height: 36),
                      font: powerFont, color: silver)

            // Center-left telemetry: CarPlay Ultra compass ruler (duplicate HH:mm clock removed)
            let compassX = 244 + (profile.logicalWidth - 800) * 0.24
            let distanceX = 426 + (profile.logicalWidth - 800) * 0.30
            let headerRight = profile.headerRightEdge
            if let headingText, let fix = lastFix, fix.course >= 0, fix.course <= 360 {
                Self.draw(headingText, in: CGRect(x: compassX, y: 69, width: 156, height: 22),
                          font: Self.roundedFont(size: 18, weight: .semibold, monospacedDigits: true), color: paper)
                Self.drawCompassRuler(in: g, rect: CGRect(x: compassX, y: 95, width: 156, height: 14),
                                      course: fix.course, palette: palette)
            } else {
                Self.draw("方位罗盘", in: CGRect(x: compassX, y: 69, width: 156, height: 22),
                          font: Self.roundedFont(size: 18, weight: .semibold), color: paper)
                Self.drawCompassRuler(in: g, rect: CGRect(x: compassX, y: 95, width: 156, height: 14),
                                      course: 0, palette: palette)
            }

            // Center-right telemetry: Trip distance
            let distanceText = NSMutableAttributedString(
                string: distance,
                attributes: [
                    .font: Self.roundedFont(size: 20, weight: .semibold, monospacedDigits: true),
                    .foregroundColor: paper
                ]
            )
            distanceText.append(NSAttributedString(
                string: " km",
                attributes: [
                    .font: Self.roundedFont(size: 12.5, weight: .medium),
                    .foregroundColor: secondary
                ]
            ))
            distanceText.draw(in: CGRect(x: distanceX, y: 69, width: 136, height: 24))
            Self.draw("本次里程", in: CGRect(x: distanceX, y: 93, width: 136, height: 18),
                      font: Self.roundedFont(size: 12.5, weight: .medium), color: secondary)

            // Right telemetry: BMS voltage/current + phone battery & GPS (aligned to X = 772)
            let gpsTag: String = {
                if let fix = lastFix, fix.horizontalAccuracy >= 0 {
                    return "GPS ±\(Int(fix.horizontalAccuracy.rounded()))m"
                }
                return reading.status
            }()
            let rightPara = NSMutableParagraphStyle()
            rightPara.alignment = .right
            if let bms, bms.reportedVoltage != nil || bms.reportedCurrent != nil {
                let bmsAttr = NSMutableAttributedString()
                let numAttrs: [NSAttributedString.Key: Any] = [
                    .font: Self.roundedFont(size: 20, weight: .semibold, monospacedDigits: true),
                    .foregroundColor: paper,
                    .paragraphStyle: rightPara
                ]
                let unitAttrs: [NSAttributedString.Key: Any] = [
                    .font: Self.roundedFont(size: 12.5, weight: .medium),
                    .foregroundColor: secondary,
                    .paragraphStyle: rightPara
                ]
                bmsAttr.append(NSAttributedString(string: bms.reportedVoltage.map { String(format: "%.1f", $0) } ?? "--", attributes: numAttrs))
                bmsAttr.append(NSAttributedString(string: "V  ·  ", attributes: unitAttrs))
                bmsAttr.append(NSAttributedString(string: bms.reportedCurrent.map { String(format: "%.1f", abs($0)) } ?? "--", attributes: numAttrs))
                bmsAttr.append(NSAttributedString(string: "A", attributes: unitAttrs))
                bmsAttr.draw(in: CGRect(x: headerRight - 208, y: 69, width: 208, height: 24))

                let subText = phoneBattery >= 0 ? "手机 \(phoneBattery)% · \(gpsTag)" : gpsTag
                Self.draw(subText, in: CGRect(x: headerRight - 208, y: 93, width: 208, height: 18),
                          font: Self.roundedFont(size: 12.5, weight: .medium, monospacedDigits: true),
                          color: secondary, alignment: .right)
            } else {
                let phonePct = phoneBattery >= 0 ? phoneBattery : nil
                let phoneColor: UIColor = {
                    guard let pct = phonePct else { return secondary }
                    if pct <= 20 { return red }
                    if pct <= 40 { return amber }
                    return green
                }()
                let pctText = phonePct.map { "\($0)%" } ?? "—%"
                let phoneAttr = NSMutableAttributedString(string: "手机 ", attributes: [
                    .font: Self.roundedFont(size: 13, weight: .medium),
                    .foregroundColor: secondary,
                    .paragraphStyle: rightPara
                ])
                phoneAttr.append(NSAttributedString(string: pctText, attributes: [
                    .font: Self.roundedFont(size: 20, weight: .semibold, monospacedDigits: true),
                    .foregroundColor: paper,
                    .paragraphStyle: rightPara
                ]))
                let attrW = ceil(phoneAttr.size().width)
                Self.drawBatteryIcon(in: g, rect: CGRect(x: headerRight - attrW - 32, y: 75, width: 24, height: 12),
                                     percent: phonePct, fill: phoneColor, stroke: palette.batteryStroke)
                phoneAttr.draw(in: CGRect(x: headerRight - 208, y: 69, width: 208, height: 24))

                let subText = reading.status == gpsTag ? gpsTag : "\(gpsTag) · \(reading.status)"
                Self.draw(subText, in: CGRect(x: headerRight - 208, y: 93, width: 208, height: 18),
                          font: Self.roundedFont(size: 12.5, weight: .medium, monospacedDigits: true),
                          color: secondary, alignment: .right)
            }

            // Subtle hairline header separator (X = 28...772, Y = 114)
            palette.hairline.setFill()
            context.fill(CGRect(x: 28, y: 114, width: headerRight - 28, height: 1))

            let power = bms?.reportedPower
            let smoothedPowerKW = emaPowerKW ?? power.map { Double($0) / 1000 }
            let courseDegrees: Double? = lastFix.flatMap { ($0.course >= 0 && $0.course <= 360) ? $0.course : nil }
            let trailPoints: [CGPoint] = {
                guard let fix = lastFix, rideTrail.count >= 2 else { return [] }
                let origin = AmapRideCoordinate(gps: fix.coordinate)
                var pts: [CGPoint] = []
                for loc in rideTrail {
                    let off = AmapRideCoordinate(gps: loc.coordinate).offset(from: origin)
                    if hypot(off.x, off.y) <= 220 {
                        pts.append(CGPoint(x: off.x, y: off.y))
                    }
                }
                pts.append(.zero)
                return pts
            }()
            let centerBatteryPercent = bms?.reportedCharge ?? (phoneBattery >= 0 ? phoneBattery : nil)
            drawRideStage(in: g, palette: palette, guidance: guidance,
                          mapSnapshot: navigationMap, courseDegrees: courseDegrees,
                          headingText: headingText, gpsTag: gpsTag, rideTrail: trailPoints,
                          currentKmh: currentKmh,
                          speed: reading.speed, speedValid: reading.valid, progress: progress,
                          inRedZone: inRedZone, inAmberZone: inAmberZone,
                          bms: bms, powerKW: smoothedPowerKW, currentA: emaCurrentA ?? bms?.reportedCurrent,
                          centerBatteryPercent: centerBatteryPercent, media: mediaSnap)

            // MARK: 6. Bottom Twin Instrument Docks (Left X=28...336, Right X=464...772, Y=382...432, 8px buffer around X=344...456 P-gear hole)
            let dockY: CGFloat = 394
            let dockH: CGFloat = 50
            let altitudeValue = altitudeText.map { $0.replacingOccurrences(of: "m", with: "") } ?? "—"

            let timing: DockItem = ("timer", "计时", elapsed, nil, nil, cyan)
            let altitude: DockItem = ("mountain.2", "海拔", altitudeValue, "m", nil, cyan)
            let topSpeed: DockItem = ("arrow.up.right", "极速", String(format: "%.1f", displayMaxSpeed), "km/h",
                CGFloat(min(displayMaxSpeed / Self.scaleMaxSpeed, 1.0)), displayMaxSpeed >= 40 ? red : (displayMaxSpeed >= 30 ? amber : cyan))
            let averageSpeed: DockItem = ("gauge.medium", "均速", String(format: "%.1f", average), "km/h",
                CGFloat(min(average / Self.scaleMaxSpeed, 1.0)), cyan)
            if profile.isWide {
                Self.drawBottomDock(in: g, rect: CGRect(x: 28, y: dockY, width: profile.logicalWidth - 56, height: dockH),
                                    items: [timing, altitude, topSpeed, averageSpeed],
                                    lastBarRightInset: profile.dockRightInset, palette: palette)
            } else {
                Self.drawBottomDock(in: g, rect: CGRect(x: 28, y: dockY, width: 308, height: dockH),
                                    items: [timing, altitude], palette: palette)
                Self.drawBottomDock(in: g, rect: CGRect(x: 464, y: dockY, width: 308, height: dockH),
                                    items: [topSpeed, averageSpeed], palette: palette)
            }

            if showSwitcher {
                drawThemeSwitcherHUD(in: g, palette: palette)
            }
        }

        if UIApplication.shared.applicationState == .active { preview.image = image }
        let speedDescription = reading.valid ? "时速 \(reading.speed) 公里" : "暂无速度读数"
        let navigationDescription = style.isSelectable && guidance != .idle
            ? "，\(guidance.title) \(guidance.distance) \(guidance.detail)"
            : ""
        preview.accessibilityValue = "\(style.title)，\(reading.status)，\(speedDescription)，行程用时 \(elapsed)，行程距离 \(distance) 公里\(navigationDescription)"
        if let frame = image.cgImage {
            lastRenderKey = renderKey
            onFrame(frame, style == .navFirst, RideFramePolicy.deadline(for: lastFix?.timestamp, now: now))
        }
    }

    // MARK: - 极简大字整套主题 (Minimalist Large-Digit Theme)

    private func drawMinimalDashboard(
        in g: CGContext,
        palette: Palette,
        reading: (speed: String, status: String, valid: Bool),
        progress: CGFloat,
        inRedZone: Bool,
        inAmberZone: Bool,
        elapsed: String,
        distance: String,
        average: Double,
        clock: String,
        phoneBattery: Int,
        headingText: String?,
        altitudeText: String?,
        bms: ANTBMSReading?
    ) {
        let isLight = palette.isLight
        let bg = isLight
            ? UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1)
            : UIColor(red: 0.04, green: 0.045, blue: 0.055, alpha: 1)
        let cardBg = isLight
            ? UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1)
            : UIColor(red: 0.09, green: 0.10, blue: 0.12, alpha: 1)
        let stroke = isLight
            ? UIColor(red: 0.84, green: 0.86, blue: 0.90, alpha: 1)
            : UIColor(red: 0.20, green: 0.22, blue: 0.26, alpha: 1)
        let primary = isLight
            ? UIColor(red: 0.07, green: 0.08, blue: 0.10, alpha: 1)
            : UIColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1)
        let muted = isLight
            ? UIColor(red: 0.42, green: 0.45, blue: 0.52, alpha: 1)
            : UIColor(red: 0.56, green: 0.60, blue: 0.68, alpha: 1)
        let baseAccent = UIColor(red: 0.98, green: 0.42, blue: 0.12, alpha: 1)
        let accent = inRedZone
            ? palette.red
            : (inAmberZone ? palette.amber : baseAccent)

        bg.setFill()
        g.fill(CGRect(origin: .zero, size: Self.frameSize))

        // 1. Clean Top Strip (Y = 70...108, clears Yadea native top status bar)
        let statusPillText = "\(reading.status) · \(headingText ?? "—")"
        Self.draw(statusPillText, in: CGRect(x: 40, y: 73, width: 420, height: 28),
                  font: UIFont.systemFont(ofSize: 18, weight: .semibold), color: muted)

        let rightText: String
        let batteryPercent: Int?
        if let bms, bms.reportedCharge != nil || bms.reportedVoltage != nil {
            let charge = bms.reportedCharge.map { "\($0)%" }
            let voltage = bms.reportedVoltage.map { String(format: "%.1fV", $0) }
            rightText = [charge, voltage].compactMap { $0 }.joined(separator: " · ")
            batteryPercent = bms.reportedCharge
        } else if phoneBattery >= 0 {
            rightText = "\(phoneBattery)%"
            batteryPercent = phoneBattery
        } else {
            rightText = "—"
            batteryPercent = nil
        }
        Self.draw(rightText, in: CGRect(x: 520, y: 72, width: 204, height: 30),
                  font: UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .bold), color: primary, alignment: .right)
        Self.drawBatteryIcon(in: g, rect: CGRect(x: 734, y: 78, width: 28, height: 16),
                             percent: batteryPercent, fill: baseAccent, stroke: muted)

        let divider = UIBezierPath()
        divider.move(to: CGPoint(x: 40, y: 112))
        divider.addLine(to: CGPoint(x: 760, y: 112))
        stroke.setStroke()
        divider.lineWidth = 1
        divider.stroke()

        // 2. Hero Oversized Speed Readout (Y = 108...274)
        let speedColor = inRedZone ? palette.speedRedText : primary
        Self.draw(reading.speed, in: CGRect(x: 40, y: 108, width: 360, height: 170),
                  font: UIFont.monospacedDigitSystemFont(ofSize: 158, weight: .heavy),
                  color: speedColor, alignment: .right)
        Self.draw("KM/H", in: CGRect(x: 412, y: 212, width: 112, height: 32),
                  font: UIFont.systemFont(ofSize: 24, weight: .bold), color: accent)

        // Right-side compact trip card
        let rightCard = UIBezierPath(roundedRect: CGRect(x: 540, y: 132, width: 220, height: 86), cornerRadius: 14)
        cardBg.setFill(); rightCard.fill()
        stroke.setStroke(); rightCard.lineWidth = 1.2; rightCard.stroke()
        Self.draw("本次里程", in: CGRect(x: 556, y: 144, width: 96, height: 20),
                  font: UIFont.systemFont(ofSize: 14, weight: .semibold), color: muted)
        Self.draw("\(distance) km", in: CGRect(x: 556, y: 168, width: 188, height: 36),
                  font: UIFont.monospacedDigitSystemFont(ofSize: 28, weight: .heavy), color: primary)

        // 3. Sleek Segmented Horizontal Speed Bar (Y = 294...328)
        let barLeft: CGFloat = 40
        let barRight: CGFloat = 760
        let barTop: CGFloat = 294
        let barHeight: CGFloat = 24
        let segCount = 36
        let segGap: CGFloat = 4
        let segWidth = (barRight - barLeft - CGFloat(segCount - 1) * segGap) / CGFloat(segCount)
        let litCount = Int((progress * CGFloat(segCount)).rounded())

        for i in 0..<segCount {
            let sx = barLeft + CGFloat(i) * (segWidth + segGap)
            let rect = CGRect(x: sx, y: barTop, width: segWidth, height: barHeight)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: 4)
            let frac = CGFloat(i + 1) / CGFloat(segCount)
            if i < litCount {
                let segColor: UIColor
                if frac >= 40.0 / 60.0 { segColor = palette.red }
                else if frac >= 30.0 / 60.0 { segColor = palette.amber }
                else { segColor = palette.cyan }
                segColor.setFill()
            } else {
                palette.unlitSlot.setFill()
            }
            path.fill()
        }

        // Scale labels under bar
        for mark in stride(from: 0, through: 60, by: 10) {
            let x = barLeft + (barRight - barLeft) * CGFloat(mark) / 60.0
            let align: NSTextAlignment = mark == 0 ? .left : (mark == 60 ? .right : .center)
            let labelX = mark == 0 ? x : (mark == 60 ? x - 36 : x - 18)
            Self.draw("\(mark)", in: CGRect(x: labelX, y: 324, width: 36, height: 18),
                      font: UIFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .bold),
                      color: mark >= 40 ? palette.red : muted, alignment: align)
        }

        // 4. Bottom 4 Clean Telemetry Tiles (Y = 368...420, leaving X = 344...456 clear for Yadea P-gear circle)
        let tiles: [(CGFloat, CGFloat, String, String)] = [
            (40, 146, "计时", elapsed),
            (194, 142, "海拔", altitudeText ?? "—m"),
            (464, 144, "极速", String(format: "%.1f", displayMaxSpeedKmh)),
            (616, 144, "均速", String(format: "%.1f", average))
        ]
        for (tx, tw, label, value) in tiles {
            let rect = CGRect(x: tx, y: 368, width: tw, height: 50)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: 12)
            cardBg.setFill(); path.fill()
            stroke.setStroke(); path.lineWidth = 1.2; path.stroke()
            Self.draw(label, in: CGRect(x: tx + 12, y: 382, width: 42, height: 22),
                      font: UIFont.systemFont(ofSize: 14.5, weight: .semibold), color: muted)
            Self.draw(value, in: CGRect(x: tx + 52, y: 378, width: tw - 64, height: 30),
                      font: UIFont.monospacedDigitSystemFont(ofSize: 22, weight: .heavy),
                      color: primary, alignment: .right)
        }
    }

    // MARK: - CarPlay / 车把端悬浮主题切换栏

    private func drawThemeSwitcherHUD(in g: CGContext, palette: Palette) {
        let hudRect = CGRect(x: 96, y: 248, width: 608, height: 112)
        let hudPath = UIBezierPath(roundedRect: hudRect, cornerRadius: 18)
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: 6), blur: 18, color: UIColor.black.withAlphaComponent(0.45).cgColor)
        let hudBg = palette.isLight
            ? UIColor(red: 0.98, green: 0.985, blue: 1.0, alpha: 0.96)
            : UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 0.95)
        hudBg.setFill()
        hudPath.fill()
        g.restoreGState()

        palette.border.setStroke()
        hudPath.lineWidth = 1.5
        hudPath.stroke()

        let modeText = palette.isLight ? "亮白" : "暗黑"
        Self.draw("表盘主题切换 · 当前配色：\(modeText)", in: CGRect(x: 116, y: 258, width: 568, height: 22),
                  font: Self.roundedFont(size: 14.5, weight: .bold), color: palette.secondary, alignment: .center)

        let styles = DashboardStyle.selectableCases
        let gap: CGFloat = 14
        let cardW = (568 - CGFloat(styles.count - 1) * gap) / CGFloat(styles.count)
        for (idx, item) in styles.enumerated() {
            let cx = 116 + CGFloat(idx) * (cardW + gap)
            let cardRect = CGRect(x: cx, y: 286, width: cardW, height: 46)
            let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 11)
            let selected = item == style
            if selected {
                palette.cyan.withAlphaComponent(palette.isLight ? 0.16 : 0.24).setFill()
                cardPath.fill()
                palette.cyan.setStroke()
                cardPath.lineWidth = 2.2
                cardPath.stroke()
            } else {
                palette.surface.setFill()
                cardPath.fill()
                palette.border.setStroke()
                cardPath.lineWidth = 1.0
                cardPath.stroke()
            }
            Self.draw(item.title, in: CGRect(x: cx + 10, y: 291, width: cardW - 20, height: 20),
                      font: Self.roundedFont(size: 16, weight: .heavy),
                      color: selected ? palette.cyan : palette.paper, alignment: .center)
            Self.draw(item.subtitle, in: CGRect(x: cx + 10, y: 312, width: cardW - 20, height: 16),
                      font: UIFont.systemFont(ofSize: 11.5, weight: .medium),
                      color: palette.secondary, alignment: .center)
        }

        Self.draw("请在手机上切换表盘或调整外观",
                  in: CGRect(x: 116, y: 338, width: 568, height: 18),
                  font: UIFont.systemFont(ofSize: 12, weight: .medium), color: palette.secondary, alignment: .center)
    }

    private static func drawBatteryIcon(in g: CGContext, rect: CGRect, percent: Int?, fill: UIColor, stroke: UIColor) {
        let body = UIBezierPath(roundedRect: rect, cornerRadius: 3.5)
        stroke.setStroke()
        body.lineWidth = 1.5
        body.stroke()
        let nub = UIBezierPath(roundedRect: CGRect(x: rect.maxX + 1.5, y: rect.midY - 3.5, width: 2.5, height: 7), cornerRadius: 1)
        stroke.setFill()
        nub.fill()
        if let percent {
            let clamped = CGFloat(max(0, min(100, percent))) / 100.0
            let innerW = max(2, (rect.width - 5) * clamped)
            let inner = UIBezierPath(roundedRect: CGRect(x: rect.minX + 2.5, y: rect.minY + 2.5,
                                                         width: innerW, height: rect.height - 5), cornerRadius: 1.5)
            fill.setFill()
            inner.fill()
        }
    }

    private typealias DockItem = (symbol: String, label: String, value: String, unit: String?, ratio: CGFloat?, accent: UIColor)

    private static func drawBottomDock(
        in g: CGContext,
        rect: CGRect,
        items: [DockItem],
        lastBarRightInset: CGFloat = 0,
        palette: Palette
    ) {
        Self.drawWidget(in: g, rect, cornerRadius: 16, borderColor: palette.hairline, borderWidth: 1.0, palette: palette)

        let cellWidth = rect.width / CGFloat(items.count)
        palette.hairline.setFill()
        for index in 1..<items.count {
            g.fill(CGRect(x: rect.minX + CGFloat(index) * cellWidth - 0.5, y: rect.minY + 11,
                          width: 1, height: rect.height - 22))
        }

        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
        for (index, item) in items.enumerated() {
            let cell = CGRect(x: rect.minX + CGFloat(index) * cellWidth, y: rect.minY, width: cellWidth, height: rect.height)
            let padX: CGFloat = 14
            var labelX = cell.minX + padX
            if let icon = UIImage(systemName: item.symbol, withConfiguration: symbolConfig) {
                let maxDim: CGFloat = 12
                let scale = min(maxDim / icon.size.width, maxDim / icon.size.height)
                let size = CGSize(width: icon.size.width * scale, height: icon.size.height * scale)
                icon.withTintColor(palette.secondary, renderingMode: .alwaysOriginal)
                    .draw(in: CGRect(x: labelX, y: cell.minY + 7.5 + (12 - size.height) / 2,
                                     width: size.width, height: size.height))
                labelX += maxDim + 5
            }
            Self.draw(item.label, in: CGRect(x: labelX, y: cell.minY + 7, width: cell.maxX - labelX - 10, height: 15),
                      font: Self.roundedFont(size: 12, weight: .medium), color: palette.secondary)

            let numFont = Self.roundedFont(size: 21, weight: .bold, monospacedDigits: true)
            let unitFont = Self.roundedFont(size: 11.5, weight: .medium)
            let attr = NSMutableAttributedString(string: item.value, attributes: [
                .font: numFont, .foregroundColor: palette.paper
            ])
            if let unit = item.unit, !unit.isEmpty {
                attr.append(NSAttributedString(string: " \(unit)", attributes: [
                    .font: unitFont, .foregroundColor: palette.secondary
                ]))
            }
            // Baseline Y = 417 (relative to rect.minY = 376 -> +41)
            let baseY = cell.minY + (item.ratio != nil ? 39.5 : 41.0)
            attr.draw(in: CGRect(x: cell.minX + padX, y: baseY - numFont.ascender, width: cell.width - padX * 2, height: 26))

            if let ratio = item.ratio {
                let barW = cell.width - padX * 2 - (index == items.count - 1 ? lastBarRightInset : 0)
                let barY = cell.minY + 44
                palette.unlitSlot.setFill()
                UIBezierPath(roundedRect: CGRect(x: cell.minX + padX, y: barY, width: barW, height: 4),
                             cornerRadius: 2).fill()
                if ratio > 0.01 {
                    item.accent.setFill()
                    UIBezierPath(roundedRect: CGRect(x: cell.minX + padX, y: barY, width: max(6, barW * ratio), height: 4),
                                 cornerRadius: 2).fill()
                }
            }
        }
    }

    private static func roundedFont(size: CGFloat, weight: UIFont.Weight = .bold, monospacedDigits: Bool = false) -> UIFont {
        if monospacedDigits {
            let adjusted = size <= 12 ? size + 1 : size
            if let custom = UIFont(name: "AaFengKuangYuanShiRen", size: adjusted) {
                return custom
            }
            return UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        }
        let boldWeight: UIFont.Weight = weight.rawValue >= UIFont.Weight.bold.rawValue ? .heavy : .bold
        let base = UIFont.systemFont(ofSize: size, weight: boldWeight)
        let slant = CGAffineTransform(a: 1, b: 0, c: 0.18, d: 1, tx: 0, ty: 0)
        return UIFont(descriptor: base.fontDescriptor.withMatrix(slant), size: size)
    }

    private static func fillPolygon(_ points: [CGPoint], color: UIColor) {
        guard let first = points.first else { return }
        let shape = UIBezierPath()
        shape.move(to: first)
        for point in points.dropFirst() { shape.addLine(to: point) }
        shape.close()
        color.setFill()
        shape.fill()
    }

    private static func parseNavigationDistance(_ text: String) -> (value: String, unit: String, meters: Double?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return (trimmed, "", nil) }
        let value = parts[0]
        let unit = parts[1]
        if let num = Double(value) {
            if unit.lowercased() == "km" { return (value, unit, num * 1000) }
            if unit.lowercased() == "m" { return (value, unit, num) }
        }
        return (value, unit, nil)
    }

    private func drawRideStage(in g: CGContext, palette: Palette, guidance: AmapRideCue,
                               mapSnapshot: AmapRideMapSnapshot?, courseDegrees: Double?,
                               headingText: String?, gpsTag: String, rideTrail: [CGPoint],
                               currentKmh: Double,
                               speed: String, speedValid: Bool, progress: CGFloat,
                               inRedZone: Bool, inAmberZone: Bool,
                               bms: ANTBMSReading?, powerKW: Double?, currentA: Double?,
                               centerBatteryPercent: Int?, media: MediaSnapshot?) {
        // Center Grid: Left 28...250 (222x252, Y=122...374), Center 280...520 (outerR 120), Right 550...772 (222x252)
        let profile = instrumentProfile
        let dialX = profile.logicalWidth / 2
        let rightX = dialX + YadeaInstrumentProfile.dialDiameter / 2 + YadeaInstrumentProfile.sideGap
        let leftPod = CGRect(x: 28, y: 122, width: profile.cardWidth, height: 252)
        let rightPod = CGRect(x: rightX, y: 122, width: profile.cardWidth, height: 252)

        drawSideSlot(in: g, pod: leftPod,
                     mode: sideWidgetsConfig.leftMode,
                     large: sideWidgetsConfig.leftLarge,
                     topSmall: sideWidgetsConfig.leftTop,
                     bottomSmall: sideWidgetsConfig.leftBottom,
                     palette: palette, guidance: guidance, mapSnapshot: mapSnapshot,
                     courseDegrees: courseDegrees, headingText: headingText,
                     gpsTag: gpsTag, rideTrail: rideTrail, currentKmh: currentKmh,
                     speedValid: speedValid, progress: progress,
                     inRedZone: inRedZone, inAmberZone: inAmberZone,
                     bms: bms, powerKW: powerKW, currentA: currentA, media: media)

        // Center Precision Radial Speedometer (scx = 400, scy = 240, outerR = 120, wellR = 66)
        let speedCenter = CGPoint(x: dialX, y: 240)
        Self.drawSpeedDial(in: g, center: speedCenter, progress: progress,
                           inRedZone: inRedZone, inAmberZone: inAmberZone,
                           dialFont: dialFont, palette: palette)

        let modeDotColor = inRedZone ? palette.red : (inAmberZone ? palette.amber : palette.cyan)
        modeDotColor.setFill()
        UIBezierPath(ovalIn: CGRect(x: speedCenter.x - 4, y: speedCenter.y - 54, width: 8, height: 8)).fill()

        let numberSize: CGFloat = speed.count > 2 ? 64 : 78
        let numberY: CGFloat = speed.count > 2 ? 202 : 192
        let speedColor = !speedValid ? palette.secondary : (inRedZone ? palette.speedRedText : palette.paper)
        Self.draw(speed, in: CGRect(x: speedCenter.x - 94, y: numberY, width: 188, height: 96),
                  font: dialFont.font(size: numberSize, weight: .heavy),
                  color: speedColor, alignment: .center)
        Self.draw("km/h", in: CGRect(x: speedCenter.x - 48, y: speedCenter.y + 36, width: 96, height: 18),
                  font: Self.roundedFont(size: 13.5, weight: .medium),
                  color: palette.secondary, alignment: .center)

        // Inner-well hugging battery arc + percentage cleanly above Yadea's bottom-center green circle
        Self.drawSpeedBattery(center: speedCenter, percent: centerBatteryPercent,
                              dialFont: dialFont, palette: palette)

        let effectiveRightBottom: DashboardSmallWidget =
            (sideWidgetsConfig.autoSwitchRightBottomToBMS && (bms?.reportedVoltage != nil || currentA != nil))
            ? .bmsVoltAmp : sideWidgetsConfig.rightBottom
        drawSideSlot(in: g, pod: rightPod,
                     avoidsTopRightOrb: profile.isWide,
                     mode: sideWidgetsConfig.rightMode,
                     large: sideWidgetsConfig.rightLarge,
                     topSmall: sideWidgetsConfig.rightTop,
                     bottomSmall: effectiveRightBottom,
                     palette: palette, guidance: guidance, mapSnapshot: mapSnapshot,
                     courseDegrees: courseDegrees, headingText: headingText,
                     gpsTag: gpsTag, rideTrail: rideTrail, currentKmh: currentKmh,
                     speedValid: speedValid, progress: progress,
                     inRedZone: inRedZone, inAmberZone: inAmberZone,
                     bms: bms, powerKW: powerKW, currentA: currentA, media: media)
    }

    private func drawSideSlot(in g: CGContext, pod: CGRect,
                              avoidsTopRightOrb: Bool = false,
                              mode: DashboardSideLayoutMode,
                              large: DashboardLargeWidget,
                              topSmall: DashboardSmallWidget,
                              bottomSmall: DashboardSmallWidget,
                              palette: Palette, guidance: AmapRideCue,
                              mapSnapshot: AmapRideMapSnapshot?, courseDegrees: Double?,
                              headingText: String?, gpsTag: String, rideTrail: [CGPoint],
                              currentKmh: Double, speedValid: Bool, progress: CGFloat,
                              inRedZone: Bool, inAmberZone: Bool,
                              bms: ANTBMSReading?, powerKW: Double?, currentA: Double?,
                              media: MediaSnapshot?) {
        switch mode {
        case .single:
            switch large {
            case .navCard:
                let baseNavRect = CGRect(x: 28, y: 114, width: pod.width, height: 252)
                g.saveGState()
                g.translateBy(x: pod.minX - baseNavRect.minX, y: pod.minY - baseNavRect.minY)
                Self.drawRideGuidance(in: g, rect: baseNavRect, guidance: guidance,
                                      mapSnapshot: mapSnapshot, courseDegrees: courseDegrees,
                                      headingText: headingText, gpsTag: gpsTag, rideTrail: rideTrail,
                                      currentKmh: currentKmh, palette: palette, notched: avoidsTopRightOrb)
                g.restoreGState()
            case .powerLoadGauge:
                drawPowerLoadGaugeCard(in: g, rect: pod, bms: bms, powerKW: powerKW, progress: progress,
                                       speedValid: speedValid, inRedZone: inRedZone, inAmberZone: inAmberZone,
                                       palette: palette, notched: avoidsTopRightOrb)
            case .fullMusic:
                Self.drawFullMusicCard(in: g, rect: pod, media: media, palette: palette, notched: avoidsTopRightOrb)
            case .empty:
                break
            }
        case .split:
            let gap: CGFloat = 10
            let tileH = (pod.height - gap) / 2 // 121px each
            let topRect = CGRect(x: pod.minX, y: pod.minY, width: pod.width, height: tileH)
            let botRect = CGRect(x: pod.minX, y: pod.minY + tileH + gap, width: pod.width, height: tileH)
            drawHalfWidget(in: g, rect: topRect, kind: topSmall, palette: palette,
                           guidance: guidance, mapSnapshot: mapSnapshot, headingText: headingText,
                           bms: bms, currentA: currentA, media: media, notched: avoidsTopRightOrb)
            drawHalfWidget(in: g, rect: botRect, kind: bottomSmall, palette: palette,
                           guidance: guidance, mapSnapshot: mapSnapshot, headingText: headingText,
                           bms: bms, currentA: currentA, media: media)
        }
    }

    // MARK: - Unified Modular Card Shell (No CGContext.setShadow)
    private static func modularCardPath(_ rect: CGRect, notched: Bool, cornerRadius: CGFloat = 14) -> UIBezierPath {
        let bounds = rect.insetBy(dx: 0.5, dy: 0.5)
        guard notched else { return UIBezierPath(roundedRect: bounds, cornerRadius: cornerRadius) }
        let r: CGFloat = 14, nr: CGFloat = 12
        let left = bounds.minX, top = bounds.minY, right = bounds.maxX, bottom = bounds.maxY
        let nx = rect.maxX - YadeaInstrumentProfile.notchWidth
        let ny = rect.minY + YadeaInstrumentProfile.notchDepth
        let path = UIBezierPath()
        path.move(to: CGPoint(x: left + r, y: top))
        path.addLine(to: CGPoint(x: nx - nr, y: top))
        path.addQuadCurve(to: CGPoint(x: nx, y: top + nr), controlPoint: CGPoint(x: nx, y: top))
        path.addCurve(to: CGPoint(x: right - nr, y: ny), controlPoint1: CGPoint(x: nx, y: ny - 4),
                      controlPoint2: CGPoint(x: nx + 20, y: ny))
        path.addQuadCurve(to: CGPoint(x: right, y: ny + nr), controlPoint: CGPoint(x: right, y: ny))
        path.addLine(to: CGPoint(x: right, y: bottom - r))
        path.addQuadCurve(to: CGPoint(x: right - r, y: bottom), controlPoint: CGPoint(x: right, y: bottom))
        path.addLine(to: CGPoint(x: left + r, y: bottom))
        path.addQuadCurve(to: CGPoint(x: left, y: bottom - r), controlPoint: CGPoint(x: left, y: bottom))
        path.addLine(to: CGPoint(x: left, y: top + r))
        path.addQuadCurve(to: CGPoint(x: left + r, y: top), controlPoint: CGPoint(x: left, y: top))
        path.close()
        return path
    }

    private static func drawModularCardShell(in g: CGContext, rect: CGRect, palette: Palette,
                                             alertBorderColor: UIColor? = nil, alertBorderWidth: CGFloat = 1.5,
                                             notched: Bool = false) {
        let corner: CGFloat = 14
        let fill = palette.isLight
            ? palette.surface
            : UIColor(red: 0.086, green: 0.098, blue: 0.125, alpha: 1) // #161920
        let card = modularCardPath(rect, notched: notched)
        fill.setFill()
        card.fill()

        if let alertBorderColor {
            alertBorderColor.setStroke()
            card.lineWidth = alertBorderWidth
            card.stroke()
        } else {
            let border = palette.isLight
                ? palette.border
                : UIColor.white.withAlphaComponent(0.10)
            border.setStroke()
            card.lineWidth = 1.0
            card.stroke()
            if !palette.isLight {
                g.saveGState()
                card.addClip()
                UIColor.white.withAlphaComponent(0.10).setFill()
                g.fill(CGRect(x: rect.minX + corner, y: rect.minY + 0.5, width: max(0, rect.width - corner * 2), height: 1))
                g.restoreGState()
            }
        }
    }

    private static func strokeModularCardBorder(rect: CGRect, palette: Palette, notched: Bool = false) {
        let card = modularCardPath(rect, notched: notched)
        let border = palette.isLight ? palette.border : UIColor.white.withAlphaComponent(0.10)
        border.setStroke()
        card.lineWidth = 1
        card.stroke()
    }

    private static func drawVerticalSegments(in rect: CGRect, litCount: Int, palette: Palette, colorAt: (Int) -> UIColor) {
        let segs = 8
        let gap: CGFloat = 3
        let segH = (rect.height - gap * CGFloat(segs - 1)) / CGFloat(segs)
        for i in 0..<segs {
            let fromBottom = segs - 1 - i
            let sy = rect.minY + CGFloat(i) * (segH + gap)
            let active = fromBottom < litCount
            let color = active ? colorAt(fromBottom) : palette.unlitSlot.withAlphaComponent(palette.isLight ? 0.42 : 0.35)
            color.setFill()
            UIBezierPath(roundedRect: CGRect(x: rect.minX, y: sy, width: rect.width, height: segH), cornerRadius: 2.5).fill()
        }
    }

    private static func drawCapsuleStrip(in g: CGContext, rect: CGRect, palette: Palette,
                                         left: String, right: String, rightColor: UIColor? = nil) {
        let bg = palette.isLight
            ? UIColor(red: 0.863, green: 0.886, blue: 0.925, alpha: 1) // #DCE2EC
            : UIColor(red: 0.133, green: 0.153, blue: 0.200, alpha: 1) // #222733
        bg.setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: 8).fill()
        let textY = rect.minY + (rect.height - 15) / 2
        Self.draw(left, in: CGRect(x: rect.minX + 10, y: textY, width: 92, height: 15),
                  font: Self.roundedFont(size: 11.5, weight: .medium), color: palette.secondary)
        Self.draw(right, in: CGRect(x: rect.minX + 94, y: textY, width: rect.width - 104, height: 15),
                  font: Self.roundedFont(size: 11.5, weight: .semibold, monospacedDigits: true),
                  color: rightColor ?? palette.paper, alignment: .right)
    }

    private static func formatMediaTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "00:00" }
        let s = max(0, Int(min(seconds, 86_400).rounded()))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    // MARK: - Full Widget 2: PowerLoadGaugeCard (222x252)
    private func drawPowerLoadGaugeCard(in g: CGContext, rect: CGRect, bms: ANTBMSReading?, powerKW: Double?,
                                        progress: CGFloat, speedValid: Bool,
                                        inRedZone: Bool, inAmberZone: Bool, palette: Palette, notched: Bool) {
        Self.drawModularCardShell(in: g, rect: rect, palette: palette, notched: notched)
        let cardClip = Self.modularCardPath(rect, notched: notched)
        g.saveGState()
        cardClip.addClip()

        let hasBMS = bms != nil && powerKW != nil
        let kw = powerKW ?? 0
        let isRegen = hasBMS && kw < -0.05

        let titleText = hasBMS ? "实时功率" : "SPORT 负荷"
        Self.draw(titleText, in: CGRect(x: rect.minX + 14, y: rect.minY + 11, width: 140, height: 17),
                  font: Self.roundedFont(size: 12, weight: .bold), color: palette.secondary)

        let center = CGPoint(x: notched ? min(rect.midX, rect.maxX - 163) : rect.midX, y: rect.minY + 122)
        let radius: CGFloat = 88
        let mRed = palette.red
        let mBlue = palette.cyan
        let regenGreen = palette.green

        let totalTicks = 28
        let startAngle = CGFloat.pi * 0.78
        let spanAngle = CGFloat.pi * 1.44
        if hasBMS {
            let regenTicks = 6
            let driveTicks = totalTicks - regenTicks
            let regenFrac = isRegen ? CGFloat(min(abs(kw) / 1.5, 1.0)) : 0
            let driveFrac = !isRegen ? CGFloat(min(max(kw, 0) / 3.0, 1.0)) : 0
            let litRegen = Int((regenFrac * CGFloat(regenTicks)).rounded())
            let litDrive = Int((driveFrac * CGFloat(driveTicks)).rounded())
            for i in 0..<totalTicks {
                let t = CGFloat(i) / CGFloat(totalTicks - 1)
                let angle = startAngle + spanAngle * t
                let p0 = CGPoint(x: center.x + (radius - 12) * cos(angle), y: center.y + (radius - 12) * sin(angle))
                let p1 = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                let path = UIBezierPath(); path.move(to: p0); path.addLine(to: p1)
                path.lineWidth = 3.0; path.lineCapStyle = .round
                let color: UIColor
                if i < regenTicks {
                    let idxFromSplit = (regenTicks - 1) - i
                    color = idxFromSplit < litRegen ? regenGreen : palette.unlitSlot.withAlphaComponent(palette.isLight ? 0.55 : 0.45)
                } else {
                    let idxDrive = i - regenTicks
                    if idxDrive < litDrive {
                        let driveRatio = CGFloat(idxDrive) / CGFloat(max(1, driveTicks - 1))
                        color = driveRatio > 0.72 ? mRed : mBlue
                    } else {
                        color = palette.unlitSlot.withAlphaComponent(palette.isLight ? 0.55 : 0.45)
                    }
                }
                color.setStroke(); path.stroke()
            }
        } else {
            let litCount = Int((min(max(progress, 0), 1) * CGFloat(totalTicks)).rounded())
            for i in 0..<totalTicks {
                let t = CGFloat(i) / CGFloat(totalTicks - 1)
                let angle = startAngle + spanAngle * t
                let p0 = CGPoint(x: center.x + (radius - 12) * cos(angle), y: center.y + (radius - 12) * sin(angle))
                let p1 = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                let path = UIBezierPath(); path.move(to: p0); path.addLine(to: p1)
                path.lineWidth = 3.0; path.lineCapStyle = .round
                let color = i < litCount ? (i > 21 ? mRed : (inAmberZone ? palette.amber : mBlue)) : palette.unlitSlot.withAlphaComponent(palette.isLight ? 0.55 : 0.45)
                color.setStroke(); path.stroke()
            }
        }

        // Range endpoints
        Self.draw(hasBMS ? "0" : "0%", in: CGRect(x: rect.minX + 24, y: rect.minY + 184, width: 48, height: 15),
                  font: Self.roundedFont(size: 11, weight: .bold, monospacedDigits: true), color: palette.secondary)
        Self.draw(hasBMS ? "3.0" : "100%", in: CGRect(x: rect.maxX - 72, y: rect.minY + 184, width: 48, height: 15),
                  font: Self.roundedFont(size: 11, weight: .bold, monospacedDigits: true), color: palette.secondary, alignment: .right)

        let mainVal: String
        let subLabel: String
        if hasBMS {
            let watts = abs(kw) * 1000.0
            if watts < 1000.0 {
                mainVal = "\(Int(watts.rounded()))"
                subLabel = isRegen ? "回充 W" : "输出 W"
            } else {
                mainVal = String(format: "%.2f", abs(kw))
                subLabel = isRegen ? "回充 kW" : "输出 kW"
            }
        } else {
            mainVal = speedValid ? "\(Int((progress * 100).rounded()))" : "0"
            subLabel = "负荷 %"
        }
        Self.draw(mainVal, in: CGRect(x: center.x - 91, y: rect.minY + 98, width: 182, height: 44),
                  font: Self.roundedFont(size: 38, weight: .bold, monospacedDigits: true),
                  color: isRegen ? regenGreen : palette.paper, alignment: .center)
        Self.draw(subLabel, in: CGRect(x: center.x - 75, y: rect.minY + 144, width: 150, height: 17),
                  font: Self.roundedFont(size: 12.5, weight: .semibold),
                  color: isRegen ? regenGreen : palette.secondary, alignment: .center)

        // Flush bottom dark nameplate pedestal
        let pedRect = CGRect(x: rect.minX, y: rect.maxY - 40, width: rect.width, height: 40)
        palette.darkIslandBg.setFill()
        g.fill(pedRect)
        (palette.isLight ? palette.cyan : UIColor.white.withAlphaComponent(0.14)).setFill()
        g.fill(CGRect(x: pedRect.minX, y: pedRect.minY, width: pedRect.width, height: 2))

        let leftLbl = hasBMS ? "峰值功率" : "峰值负荷"
        let rightVal = hasBMS ? String(format: "%.2f kW", peakPowerKW) : String(format: "+%.2f G", emaGValue)
        Self.draw(leftLbl, in: CGRect(x: pedRect.minX + 14, y: pedRect.minY + 13, width: 88, height: 16),
                  font: Self.roundedFont(size: 12, weight: .semibold), color: palette.islandSub)
        Self.draw(rightVal, in: CGRect(x: pedRect.minX + 100, y: pedRect.minY + 12, width: pedRect.width - 114, height: 18),
                  font: Self.roundedFont(size: 14, weight: .bold, monospacedDigits: true), color: .white, alignment: .right)

        g.restoreGState()
        Self.strokeModularCardBorder(rect: rect, palette: palette, notched: notched)
    }

    // MARK: - Full Widget 3: FullMusicCard (222x252)
    private static func drawFullMusicCard(in g: CGContext, rect: CGRect, media: MediaSnapshot?, palette: Palette, notched: Bool) {
        drawModularCardShell(in: g, rect: rect, palette: palette, notched: notched)
        let coverCenter = rect.midX - (notched ? YadeaInstrumentProfile.notchWidth / 2 : 0)
        let coverRect = CGRect(x: coverCenter - 64, y: rect.minY + 18, width: 128, height: 128)
        drawMusicArtwork(in: g, rect: coverRect, cornerRadius: 14, artwork: media?.artwork, palette: palette)

        let title = media?.title ?? "等待 Apple Music"
        let artist = media?.artist ?? "仅支持 Apple Music 同步"
        drawTruncated(title, in: CGRect(x: rect.minX + 16, y: rect.minY + 158, width: rect.width - 32, height: 20),
                      font: roundedFont(size: 15, weight: .bold), color: palette.paper, alignment: .center)
        drawTruncated(artist, in: CGRect(x: rect.minX + 16, y: rect.minY + 180, width: rect.width - 32, height: 16),
                      font: roundedFont(size: 12, weight: .medium), color: palette.secondary, alignment: .center)

        let trackRect = CGRect(x: rect.minX + 18, y: rect.minY + 210, width: rect.width - 36, height: 4)
        palette.paper.withAlphaComponent(0.15).setFill()
        UIBezierPath(roundedRect: trackRect, cornerRadius: 2).fill()
        let ratio: CGFloat = (media != nil && media!.duration > 0) ? CGFloat(min(max(media!.elapsed / media!.duration, 0), 1)) : 0
        if ratio > 0.005 {
            palette.cyan.setFill()
            UIBezierPath(roundedRect: CGRect(x: trackRect.minX, y: trackRect.minY, width: max(4, trackRect.width * ratio), height: 4), cornerRadius: 2).fill()
        }

        let elapsedStr = media != nil ? formatMediaTime(media!.elapsed) : "00:00"
        let durStr = (media != nil && media!.duration > 0) ? formatMediaTime(media!.duration) : "00:00"
        draw(elapsedStr, in: CGRect(x: rect.minX + 18, y: rect.minY + 222, width: 80, height: 14),
             font: roundedFont(size: 11, weight: .medium, monospacedDigits: true), color: palette.secondary)
        draw(durStr, in: CGRect(x: rect.maxX - 98, y: rect.minY + 222, width: 80, height: 14),
             font: roundedFont(size: 11, weight: .medium, monospacedDigits: true), color: palette.secondary, alignment: .right)
    }

    private static func drawMusicArtwork(in g: CGContext, rect: CGRect, cornerRadius: CGFloat,
                                         artwork: UIImage?, palette: Palette) {
        let clip = UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius)
        g.saveGState()
        clip.addClip()
        if let artwork {
            artwork.draw(in: rect)
        } else {
            let bg = palette.isLight ? UIColor(red: 0.82, green: 0.85, blue: 0.90, alpha: 1) : UIColor(red: 0.14, green: 0.16, blue: 0.21, alpha: 1)
            bg.setFill()
            g.fill(rect)
            let vinylR = rect.width * 0.34
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let ring = UIBezierPath(ovalIn: CGRect(x: center.x - vinylR, y: center.y - vinylR, width: vinylR * 2, height: vinylR * 2))
            palette.secondary.withAlphaComponent(0.35).setStroke()
            ring.lineWidth = 2.0
            ring.stroke()
            let cfg = UIImage.SymbolConfiguration(pointSize: rect.width * 0.28, weight: .semibold)
            if let sym = UIImage(systemName: "music.note", withConfiguration: cfg)?.withTintColor(palette.cyan, renderingMode: .alwaysOriginal) {
                let sz = sym.size
                sym.draw(in: CGRect(x: center.x - sz.width / 2, y: center.y - sz.height / 2, width: sz.width, height: sz.height))
            }
        }
        g.restoreGState()
        palette.paper.withAlphaComponent(0.14).setStroke()
        clip.lineWidth = 1.0
        clip.stroke()
    }

    private static func drawTruncated(_ text: String, in rect: CGRect, font: UIFont, color: UIColor, alignment: NSTextAlignment = .left) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    // MARK: - Half Widgets (222x121)
    private func drawHalfWidget(in g: CGContext, rect: CGRect, kind: DashboardSmallWidget,
                                palette: Palette, guidance: AmapRideCue, mapSnapshot: AmapRideMapSnapshot?,
                                headingText: String?, bms: ANTBMSReading?, currentA: Double?, media: MediaSnapshot?, notched: Bool = false) {
        let safeRight = rect.maxX - (notched ? YadeaInstrumentProfile.notchWidth + 10 : 0)
        let splitX = notched ? safeRight - 56 : rect.minX + 154
        let primaryWidth = notched ? splitX - rect.minX - 18 : 134
        let secondaryX = splitX + 10
        let secondaryWidth = safeRight - secondaryX - 10
        switch kind {
        case .compactMusic:
            // Full-bleed left/top/bottom artwork (follows 14px left corners) + 1px divider
            Self.drawModularCardShell(in: g, rect: rect, palette: palette, notched: notched)
            let cardClip = Self.modularCardPath(rect, notched: notched)
            g.saveGState()
            cardClip.addClip()
            let artW: CGFloat = notched ? 76 : 90
            let artRect = CGRect(x: rect.minX, y: rect.minY, width: artW, height: rect.height)
            Self.drawMusicArtwork(in: g, rect: artRect, cornerRadius: 0, artwork: media?.artwork, palette: palette)
            palette.border.setFill()
            g.fill(CGRect(x: rect.minX + artW, y: rect.minY, width: 1, height: rect.height))

            let tx = rect.minX + artW + 12
            let tw = safeRight - tx - (notched ? 0 : 12)
            let lowerWidth = rect.maxX - tx - 12
            let title = media?.title ?? "等待播放"
            let artist = media?.artist ?? "仅支持 Apple Music"
            let timeStr = media != nil ? "\(Self.formatMediaTime(media!.elapsed)) / \(Self.formatMediaTime(media!.duration))" : "00:00 / 00:00"
            Self.drawTruncated(title, in: CGRect(x: tx, y: rect.minY + 18, width: tw, height: 22),
                               font: Self.roundedFont(size: 16, weight: .bold), color: palette.paper)
            Self.drawTruncated(artist, in: CGRect(x: tx, y: rect.minY + 42, width: tw, height: 17),
                               font: Self.roundedFont(size: 12.5, weight: .semibold), color: palette.secondary)
            Self.draw(timeStr, in: CGRect(x: tx, y: rect.minY + (notched ? 79 : 67), width: lowerWidth, height: 15),
                      font: Self.roundedFont(size: 11.5, weight: .semibold, monospacedDigits: true), color: palette.secondary)
            let bar = CGRect(x: tx, y: rect.minY + 96, width: lowerWidth, height: 5)
            palette.unlitSlot.withAlphaComponent(palette.isLight ? 0.65 : 0.35).setFill()
            UIBezierPath(roundedRect: bar, cornerRadius: 2.5).fill()
            let ratio: CGFloat = (media != nil && media!.duration > 0) ? CGFloat(min(max(media!.elapsed / media!.duration, 0), 1)) : 0
            if ratio > 0.005 {
                palette.cyan.setFill()
                UIBezierPath(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: max(5, bar.width * ratio), height: 5), cornerRadius: 2.5).fill()
            }
            g.restoreGState()
            Self.strokeModularCardBorder(rect: rect, palette: palette, notched: notched)

        case .miniTBT:
            // Solid dark/blue top island bar + pure white bold arrow & distance
            Self.drawModularCardShell(in: g, rect: rect, palette: palette, notched: notched)
            let cardClip = Self.modularCardPath(rect, notched: notched)
            g.saveGState()
            cardClip.addClip()
            let bandH: CGFloat = 74
            let guidanceWidth = notched ? safeRight - rect.minX - 60 : 148
            palette.navIslandBg.setFill()
            g.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: bandH))
            if !palette.isLight {
                palette.cyan.setFill()
                g.fill(CGRect(x: rect.minX, y: rect.minY + bandH - 2, width: rect.width, height: 2))
            }

            let active = guidance != .idle
            let symName = active ? guidance.symbol : "location.north.fill"
            let cfg = UIImage.SymbolConfiguration(pointSize: 28, weight: .bold)
            if let sym = UIImage(systemName: symName, withConfiguration: cfg)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let sz = sym.size
                sym.draw(in: CGRect(x: rect.minX + 32 - sz.width / 2, y: rect.minY + bandH / 2 - sz.height / 2, width: sz.width, height: sz.height))
            }
            if active {
                Self.drawTruncated(guidance.distance, in: CGRect(x: rect.minX + 60, y: rect.minY + 13, width: guidanceWidth, height: 30),
                                   font: Self.roundedFont(size: 25, weight: .bold, monospacedDigits: true), color: .white)
                let road = guidance.detail.isEmpty ? guidance.title : "\(guidance.title) · \(guidance.detail)"
                Self.drawTruncated(road, in: CGRect(x: rect.minX + 60, y: rect.minY + 46, width: guidanceWidth, height: 18),
                                   font: Self.roundedFont(size: 13, weight: .semibold), color: palette.islandSub)
                let remKm = (mapSnapshot?.remainingMeters ?? 0) / 1000.0
                let etaMin = max(1, Int(((mapSnapshot?.remainingMeters ?? 0) / 280.0).rounded()))
                let leftCap = mapSnapshot != nil ? String(format: "剩余 %.1f km", remKm) : "导航进行中"
                let rightCap = mapSnapshot != nil ? "约 \(etaMin) 分钟" : guidance.title
                Self.draw(leftCap, in: CGRect(x: rect.minX + 14, y: rect.minY + 89, width: 108, height: 18),
                          font: Self.roundedFont(size: 12.5, weight: .semibold), color: palette.secondary)
                Self.draw(rightCap, in: CGRect(x: rect.minX + 114, y: rect.minY + 89, width: rect.width - 128, height: 18),
                          font: Self.roundedFont(size: 13, weight: .bold), color: palette.cyan, alignment: .right)
            } else {
                Self.drawTruncated(headingText ?? "自由骑行", in: CGRect(x: rect.minX + 60, y: rect.minY + 15, width: guidanceWidth, height: 28),
                                   font: Self.roundedFont(size: 21, weight: .bold, monospacedDigits: true), color: .white)
                Self.drawTruncated("等待规划骑行路线", in: CGRect(x: rect.minX + 60, y: rect.minY + 46, width: guidanceWidth, height: 18),
                                   font: Self.roundedFont(size: 12.5, weight: .semibold), color: palette.islandSub)
                Self.draw("导航待命", in: CGRect(x: rect.minX + 14, y: rect.minY + 89, width: 100, height: 18),
                          font: Self.roundedFont(size: 12.5, weight: .semibold), color: palette.secondary)
                Self.draw(headingText ?? "GPS 就绪", in: CGRect(x: rect.minX + 114, y: rect.minY + 89, width: rect.width - 128, height: 18),
                          font: Self.roundedFont(size: 12.5, weight: .bold), color: palette.cyan, alignment: .right)
            }
            g.restoreGState()
            Self.strokeModularCardBorder(rect: rect, palette: palette, notched: notched)

        case .bmsVoltAmp:
            // 7:3 Asymmetric: Left 70% oversized primary + Right 30% vertical 8-seg current bar
            Self.drawModularCardShell(in: g, rect: rect, palette: palette, notched: notched)
            palette.hairline.setFill()
            g.fill(CGRect(x: splitX, y: rect.minY + 12, width: 1, height: rect.height - 24))
            Self.draw("总电压", in: CGRect(x: rect.minX + 14, y: rect.minY + 11, width: 120, height: 16),
                      font: Self.roundedFont(size: 12, weight: .bold), color: palette.secondary)
            let rx = secondaryX
            let rw = secondaryWidth
            if let bms, bms.reportedVoltage != nil || currentA != nil {
                let cur = currentA ?? 0
                Self.drawValueUnit(bms.reportedVoltage.map { String(format: "%.1f", $0) } ?? "--", unit: " V",
                                   in: CGRect(x: rect.minX + 14, y: rect.minY + 34, width: primaryWidth, height: 42),
                                   valueSize: 31, unitSize: 14, color: palette.paper, unitColor: palette.secondary, fitsWidth: notched)
                Self.draw(currentA.map { _ in String(format: "MAX %.1f A", peakCurrentA) } ?? "--",
                          in: CGRect(x: rect.minX + 14, y: rect.minY + 90, width: primaryWidth, height: 18),
                          font: Self.roundedFont(size: 12, weight: .semibold, monospacedDigits: true),
                          color: peakCurrentA > 45 ? palette.red : palette.cyan)
                Self.draw(currentA.map { String(format: "%.1fA", abs($0)) } ?? "--", in: CGRect(x: rx - 4, y: rect.minY + 10, width: rw + 8, height: 15),
                          font: Self.roundedFont(size: 11, weight: .bold, monospacedDigits: true), color: palette.paper, alignment: .center)
                let lit = min(8, max(0, Int((abs(cur) / 45.0 * 8.0).rounded())))
                Self.drawVerticalSegments(in: CGRect(x: rx + 6, y: rect.minY + 30, width: rw - 12, height: 62), litCount: lit, palette: palette) { idx in
                    cur < -0.5 ? palette.green : (idx >= 6 ? palette.red : (idx >= 4 ? palette.amber : palette.cyan))
                }
            } else {
                Self.drawValueUnit("--", unit: " V", in: CGRect(x: rect.minX + 14, y: rect.minY + 34, width: primaryWidth, height: 42),
                                   valueSize: 31, unitSize: 14, color: palette.secondary, unitColor: palette.secondary)
                Self.draw(bms == nil ? "BMS 未连接" : "未提供电压或电流", in: CGRect(x: rect.minX + 14, y: rect.minY + 90, width: primaryWidth, height: 18),
                          font: Self.roundedFont(size: 12, weight: .semibold), color: palette.secondary)
                Self.draw("--", in: CGRect(x: rx - 4, y: rect.minY + 10, width: rw + 8, height: 15),
                          font: Self.roundedFont(size: 11, weight: .bold, monospacedDigits: true), color: palette.secondary, alignment: .center)
                Self.drawVerticalSegments(in: CGRect(x: rx + 6, y: rect.minY + 30, width: rw - 12, height: 62), litCount: 0, palette: palette) { _ in palette.cyan }
            }
            Self.draw("电流", in: CGRect(x: rx - 4, y: rect.minY + 97, width: rw + 8, height: 14),
                      font: Self.roundedFont(size: 10.5, weight: .semibold), color: palette.secondary, alignment: .center)

        case .bmsTempDelta:
            let cellT = bms?.maximumTemperature
            let mosT = bms?.mosTemperature
            let deltaMV = bms?.cellDelta.map { Int(($0 * 1000.0).rounded()) }
            let isDanger = (cellT ?? 0) > 60 || (mosT ?? 0) > 90 || (deltaMV ?? 0) > 100
            let isWarm = (mosT ?? 0) > 75 || (cellT ?? 0) > 50
            let alertCol: UIColor? = isDanger ? palette.red : (isWarm ? palette.amber : nil)
            Self.drawModularCardShell(in: g, rect: rect, palette: palette, alertBorderColor: alertCol, alertBorderWidth: 1.5, notched: notched)
            palette.hairline.setFill()
            g.fill(CGRect(x: splitX, y: rect.minY + 12, width: 1, height: rect.height - 24))
            Self.draw("MOS 温度", in: CGRect(x: rect.minX + 14, y: rect.minY + 11, width: 70, height: 16),
                      font: Self.roundedFont(size: 12, weight: .bold), color: palette.secondary)
            if let badgeCol = alertCol {
                let badge = CGRect(x: rect.minX + (notched ? 71 : 82), y: rect.minY + 11, width: notched ? 35 : 56, height: 17)
                badgeCol.setFill()
                UIBezierPath(roundedRect: badge, cornerRadius: 8.5).fill()
                Self.draw(isDanger ? "⚠ 高温" : "⚠ 偏高", in: CGRect(x: badge.minX, y: badge.minY + 1, width: badge.width, height: 15),
                          font: Self.roundedFont(size: notched ? 9 : 10.5, weight: .bold), color: .white, alignment: .center)
            }
            let rx = secondaryX
            let rw = secondaryWidth
            if bms != nil {
                let mosValue = mosT.map { "\(Int($0.rounded()))" } ?? "--"
                let cellValue = cellT.map { "\(Int($0.rounded()))" } ?? "--"
                let deltaValue = deltaMV.map { "\($0)" } ?? "--"
                let mosColor = isDanger ? palette.red : (isWarm ? palette.amber : palette.paper)
                Self.drawValueUnit(mosValue, unit: " °C",
                                   in: CGRect(x: rect.minX + 14, y: rect.minY + 34, width: primaryWidth, height: 42),
                                   valueSize: 32, unitSize: 15, color: mosColor, unitColor: palette.secondary, fitsWidth: notched)
                Self.draw("电芯 \(cellValue)°C · Δ\(deltaValue)mV",
                          in: CGRect(x: rect.minX + 14, y: rect.minY + 90, width: notched ? primaryWidth + 8 : 136, height: 18),
                          font: Self.roundedFont(size: notched ? 9.5 : 11.5, weight: .semibold), color: palette.secondary)
                Self.draw(mosValue + "°", in: CGRect(x: rx - 4, y: rect.minY + 10, width: rw + 8, height: 15),
                          font: Self.roundedFont(size: 11, weight: .bold, monospacedDigits: true), color: mosColor, alignment: .center)
                let lit = mosT.map { min(8, max(1, Int(($0 / 100.0 * 8.0).rounded()))) } ?? 0
                Self.drawVerticalSegments(in: CGRect(x: rx + 6, y: rect.minY + 30, width: rw - 12, height: 62), litCount: lit, palette: palette) { idx in
                    idx >= 6 ? palette.red : (idx >= 4 ? palette.amber : palette.green)
                }
            } else {
                Self.drawValueUnit("--", unit: " °C", in: CGRect(x: rect.minX + 14, y: rect.minY + 34, width: primaryWidth, height: 42),
                                   valueSize: 32, unitSize: 15, color: palette.secondary, unitColor: palette.secondary)
                Self.draw("未连接 BMS", in: CGRect(x: rect.minX + 14, y: rect.minY + 90, width: primaryWidth, height: 18),
                          font: Self.roundedFont(size: 12, weight: .semibold), color: palette.secondary)
                Self.draw("--", in: CGRect(x: rx - 4, y: rect.minY + 10, width: rw + 8, height: 15),
                          font: Self.roundedFont(size: 11, weight: .bold, monospacedDigits: true), color: palette.secondary, alignment: .center)
                Self.drawVerticalSegments(in: CGRect(x: rx + 6, y: rect.minY + 30, width: rw - 12, height: 62), litCount: 0, palette: palette) { _ in palette.green }
            }
            Self.draw("温控", in: CGRect(x: rx - 4, y: rect.minY + 97, width: rw + 8, height: 14),
                      font: Self.roundedFont(size: 10.5, weight: .semibold), color: palette.secondary, alignment: .center)

        case .accelTimer, .accelTimer30, .accelTimer40:
            let timerState: AccelTimerState
            let timerLabel: String
            switch kind {
            case .accelTimer30: timerState = accel30; timerLabel = "0–30 KM/H"
            case .accelTimer40: timerState = accel40; timerLabel = "0–40 KM/H"
            default: timerState = accel50; timerLabel = "0–50 KM/H"
            }
            Self.drawModularCardShell(in: g, rect: rect, palette: palette, notched: notched)
            palette.hairline.setFill()
            g.fill(CGRect(x: splitX, y: rect.minY + 12, width: 1, height: rect.height - 24))
            Self.draw(timerLabel, in: CGRect(x: rect.minX + 14, y: rect.minY + 11, width: notched ? 54 : 82, height: 16),
                      font: Self.roundedFont(size: notched ? 9 : 11.5, weight: .bold), color: palette.secondary)
            let badgeRect = CGRect(x: rect.minX + (notched ? 68 : 94), y: rect.minY + 11, width: notched ? 35 : 50, height: 17)
            let badgeText: String
            let badgeColor: UIColor
            switch timerState.phase {
            case .ready: badgeText = "READY"; badgeColor = palette.cyan
            case .running: badgeText = "RUN"; badgeColor = palette.red
            case .done: badgeText = "DONE"; badgeColor = palette.green
            }
            badgeColor.setFill()
            UIBezierPath(roundedRect: badgeRect, cornerRadius: 8.5).fill()
            Self.draw(badgeText, in: CGRect(x: badgeRect.minX, y: badgeRect.minY + 1, width: badgeRect.width, height: 15),
                      font: Self.roundedFont(size: notched ? 9 : 10.5, weight: .bold), color: .white, alignment: .center)
            Self.drawValueUnit(String(format: "%.2f", timerState.elapsedSeconds), unit: " s",
                               in: CGRect(x: rect.minX + 14, y: rect.minY + 35, width: primaryWidth, height: 42),
                               valueSize: 32, unitSize: 15, color: timerState.phase == .running ? badgeColor : palette.paper,
                               unitColor: palette.secondary, valueWeight: .heavy)
            let bestText = timerState.bestSeconds.map { String(format: "BEST %.2f s", $0) } ?? "待创造记录"
            Self.draw(bestText, in: CGRect(x: rect.minX + 14, y: rect.minY + 90, width: primaryWidth, height: 18),
                      font: Self.roundedFont(size: 12, weight: .bold, monospacedDigits: timerState.bestSeconds != nil), color: palette.cyan)

            let rx = secondaryX
            let rw = secondaryWidth
            Self.draw(String(format: ".%02dG", min(99, Int((emaGValue * 100).rounded()))),
                      in: CGRect(x: rx - 4, y: rect.minY + 10, width: rw + 8, height: 15),
                      font: Self.roundedFont(size: 11, weight: .bold, monospacedDigits: true), color: palette.paper, alignment: .center)
            let litG = min(8, max(0, Int((emaGValue / 0.55 * 8.0).rounded())))
            Self.drawVerticalSegments(in: CGRect(x: rx + 6, y: rect.minY + 30, width: rw - 12, height: 62), litCount: litG, palette: palette) { idx in
                idx >= 6 ? palette.red : palette.cyan
            }
            Self.draw("峰值G", in: CGRect(x: rx - 4, y: rect.minY + 97, width: rw + 8, height: 14),
                      font: Self.roundedFont(size: 10.5, weight: .semibold), color: palette.secondary, alignment: .center)

        case .bmsRangeEff:
            Self.drawModularCardShell(in: g, rect: rect, palette: palette, notched: notched)
            palette.hairline.setFill()
            g.fill(CGRect(x: splitX, y: rect.minY + 12, width: 1, height: rect.height - 24))
            Self.draw("预估真续航", in: CGRect(x: rect.minX + 14, y: rect.minY + 11, width: 120, height: 16),
                      font: Self.roundedFont(size: 12, weight: .bold), color: palette.secondary)
            let whKm = max(8.0, emaWhPerKm)
            let rx = secondaryX
            let rw = secondaryWidth
            if let bms, let remaining = bms.reportedRemaining, let voltage = bms.reportedVoltage {
                let remWh = max(0, remaining * voltage)
                let estKm = min(max(remWh / whKm, 0), 999.9)
                let grade = whKm < 28 ? "优" : (whKm < 45 ? "中" : "高")
                let gradeCol = whKm < 28 ? palette.green : (whKm < 45 ? palette.cyan : palette.amber)
                Self.drawValueUnit(String(format: "%.1f", estKm), unit: " km",
                                   in: CGRect(x: rect.minX + 14, y: rect.minY + 34, width: primaryWidth, height: 42),
                                   valueSize: 30, unitSize: 13.5, color: palette.paper, unitColor: palette.secondary, fitsWidth: notched)
                Self.draw(String(format: "%.0f Wh/km · %@", whKm, grade),
                          in: CGRect(x: rect.minX + 14, y: rect.minY + 90, width: notched ? primaryWidth : 136, height: 18),
                          font: Self.roundedFont(size: 12, weight: .semibold), color: gradeCol)
                let soc = bms.reportedCharge
                Self.draw(soc.map { "\($0)%" } ?? "--", in: CGRect(x: rx - 4, y: rect.minY + 10, width: rw + 8, height: 15),
                          font: Self.roundedFont(size: 11, weight: .bold, monospacedDigits: true), color: gradeCol, alignment: .center)
                let lit = min(8, max(0, Int((Double(soc ?? 0) / 100.0 * 8.0).rounded())))
                Self.drawVerticalSegments(in: CGRect(x: rx + 6, y: rect.minY + 30, width: rw - 12, height: 62), litCount: lit, palette: palette) { idx in
                    idx >= 5 ? palette.green : palette.cyan
                }
            } else {
                Self.drawValueUnit("--", unit: " km", in: CGRect(x: rect.minX + 14, y: rect.minY + 34, width: primaryWidth, height: 42),
                                   valueSize: 30, unitSize: 13.5, color: palette.secondary, unitColor: palette.secondary)
                Self.draw(bms == nil ? "需连接 BMS" : "未提供容量或电压", in: CGRect(x: rect.minX + 14, y: rect.minY + 90, width: primaryWidth, height: 18),
                          font: Self.roundedFont(size: 12, weight: .semibold), color: palette.secondary)
                Self.draw("--", in: CGRect(x: rx - 4, y: rect.minY + 10, width: rw + 8, height: 15),
                          font: Self.roundedFont(size: 11, weight: .bold, monospacedDigits: true), color: palette.secondary, alignment: .center)
                Self.drawVerticalSegments(in: CGRect(x: rx + 6, y: rect.minY + 30, width: rw - 12, height: 62), litCount: 0, palette: palette) { _ in palette.green }
            }
            Self.draw("能效", in: CGRect(x: rx - 4, y: rect.minY + 97, width: rw + 8, height: 14),
                      font: Self.roundedFont(size: 10.5, weight: .semibold), color: palette.secondary, alignment: .center)

        case .empty:
            break
        }
    }

    private static func drawValueUnit(_ value: String, unit: String, in rect: CGRect,
                                      valueSize: CGFloat, unitSize: CGFloat,
                                      color: UIColor, unitColor: UIColor,
                                      valueWeight: UIFont.Weight = .bold,
                                      alignment: NSTextAlignment = .left, fitsWidth: Bool = false) {
        let para = NSMutableParagraphStyle()
        para.alignment = alignment
        let numberFont = roundedFont(size: valueSize, weight: valueWeight, monospacedDigits: true)
        let unitFont = roundedFont(size: unitSize, weight: .medium)
        let scale: CGFloat
        if fitsWidth {
            let measured = (value as NSString).size(withAttributes: [.font: numberFont]).width
                + (unit as NSString).size(withAttributes: [.font: unitFont]).width
            scale = min(1, (rect.width - 2) / max(1, ceil(measured)))
        } else {
            scale = 1
        }
        let attr = NSMutableAttributedString(string: value, attributes: [
            .font: scale == 1 ? numberFont : numberFont.withSize(valueSize * scale),
            .foregroundColor: color,
            .paragraphStyle: para
        ])
        attr.append(NSAttributedString(string: unit, attributes: [
            .font: scale == 1 ? unitFont : unitFont.withSize(unitSize * scale),
            .foregroundColor: unitColor,
            .paragraphStyle: para
        ]))
        attr.draw(in: rect)
    }

    private static func drawSpeedDial(in g: CGContext, center: CGPoint, progress: CGFloat,
                                      inRedZone: Bool, inAmberZone: Bool,
                                      dialFont: DashboardDialFont, palette: Palette) {
        let outerRadius: CGFloat = 120
        let ringRadius: CGFloat = 114
        let innerWellRadius: CGFloat = 66
        let start = CGFloat.pi * 0.8333 // 150°
        let span = CGFloat.pi * 1.3333  // 240° sweep to 390° (30°)
        let clamped = min(max(progress, 0), 1)
        let end = start + span * clamped

        g.saveGState()
        let facePath = UIBezierPath(ovalIn: CGRect(x: center.x - outerRadius, y: center.y - outerRadius,
                                                   width: outerRadius * 2, height: outerRadius * 2))
        facePath.addClip()
        let faceColors: [CGColor] = palette.isLight
            ? [UIColor.white.cgColor,
               UIColor(red: 246.0 / 255, green: 248.0 / 255, blue: 251.0 / 255, alpha: 1).cgColor,
               UIColor(red: 226.0 / 255, green: 232.0 / 255, blue: 240.0 / 255, alpha: 1).cgColor]
            : [UIColor(red: 0.095, green: 0.11, blue: 0.14, alpha: 1).cgColor,
               UIColor(red: 0.04, green: 0.048, blue: 0.065, alpha: 1).cgColor]
        let faceLocations: [CGFloat] = palette.isLight ? [0, 0.78, 1] : [0, 1]
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: faceColors as CFArray, locations: faceLocations) {
            g.drawRadialGradient(grad, startCenter: center, startRadius: 12,
                                 endCenter: center, endRadius: outerRadius, options: [])
        }
        g.restoreGState()

        (palette.isLight ? UIColor(red: 100.0 / 255, green: 116.0 / 255, blue: 139.0 / 255, alpha: 1) : palette.hairline).setStroke()
        facePath.lineWidth = palette.isLight ? 2.0 : 1.0
        facePath.stroke()

        let trackArc = UIBezierPath(arcCenter: center, radius: ringRadius,
                                    startAngle: start, endAngle: start + span, clockwise: true)
        strokeWidgetArc(trackArc, width: 5.0, color: palette.unlitSlot.withAlphaComponent(palette.isLight ? 0.55 : 0.78))

        let sweepColor = inRedZone ? palette.red : (inAmberZone ? palette.amber : palette.cyan)
        if clamped > 0.002 {
            let tailSpan = min(end - start, CGFloat.pi * 0.55)
            let tailStart = end - tailSpan
            let steps = 24
            for i in 0..<steps {
                let f0 = CGFloat(i) / CGFloat(steps)
                let f1 = CGFloat(i + 1) / CGFloat(steps)
                let a0 = tailStart + tailSpan * f0
                let a1 = tailStart + tailSpan * f1
                let wedge = UIBezierPath(arcCenter: center, radius: ringRadius - 14,
                                         startAngle: a0, endAngle: a1, clockwise: true)
                wedge.lineWidth = 22
                sweepColor.withAlphaComponent((palette.isLight ? 0.14 : 0.24) * f1 * f1).setStroke()
                wedge.stroke()
            }
            let activeArc = UIBezierPath(arcCenter: center, radius: ringRadius,
                                         startAngle: start, endAngle: end, clockwise: true)
            strokeWidgetArc(activeArc, width: 5.0, color: sweepColor)
        }

        let majorPath = CGMutablePath()
        let minorPath = CGMutablePath()
        let activeMajorPath = CGMutablePath()
        for kmh in stride(from: 0, through: 60, by: 2) {
            let frac = CGFloat(kmh) / 60.0
            let angle = start + span * frac
            let isMajor = kmh % 10 == 0
            let isMedium = !isMajor && kmh % 5 == 0
            let outerR = ringRadius - 5
            let innerR = outerR - (isMajor ? 11 : (isMedium ? 7 : 4))
            let p0 = CGPoint(x: center.x + innerR * cos(angle), y: center.y + innerR * sin(angle))
            let p1 = CGPoint(x: center.x + outerR * cos(angle), y: center.y + outerR * sin(angle))
            let lit = clamped > 0 && frac <= clamped + 0.002
            if isMajor {
                let target = lit ? activeMajorPath : majorPath
                target.move(to: p0); target.addLine(to: p1)
                let lblR = ringRadius - 24
                let lblPt = CGPoint(x: center.x + lblR * cos(angle), y: center.y + lblR * sin(angle))
                let lblColor: UIColor = kmh >= 40
                    ? (lit ? palette.red : palette.red.withAlphaComponent(0.68))
                    : (lit ? palette.paper : palette.secondary)
                Self.draw("\(kmh)", in: CGRect(x: lblPt.x - 14, y: lblPt.y - 7.5, width: 28, height: 15),
                          font: dialFont.font(size: 12.5, weight: .semibold),
                          color: lblColor, alignment: .center)
            } else {
                minorPath.move(to: p0); minorPath.addLine(to: p1)
            }
        }
        g.saveGState()
        g.setLineCap(.round)
        g.setLineWidth(palette.isLight ? 1.5 : 1.1)
        g.setStrokeColor(palette.secondary.withAlphaComponent(palette.isLight ? 0.62 : 0.32).cgColor)
        g.addPath(minorPath)
        g.strokePath()
        g.setLineWidth(palette.isLight ? 3.2 : 2.4)
        g.setStrokeColor((palette.isLight ? palette.paper : palette.secondary.withAlphaComponent(0.62)).cgColor)
        g.addPath(majorPath)
        g.strokePath()
        g.setStrokeColor(palette.paper.cgColor)
        g.addPath(activeMajorPath)
        g.strokePath()
        g.restoreGState()

        let wellPath = UIBezierPath(ovalIn: CGRect(x: center.x - innerWellRadius, y: center.y - innerWellRadius,
                                                   width: innerWellRadius * 2, height: innerWellRadius * 2))
        let wellFill = palette.isLight
            ? palette.surface
            : UIColor(red: 0.032, green: 0.038, blue: 0.050, alpha: 1)
        wellFill.setFill()
        wellPath.fill()
        (palette.isLight ? palette.unlitSlot : palette.hairline).setStroke()
        wellPath.lineWidth = palette.isLight ? 1.5 : 1.0
        wellPath.stroke()

        if clamped > 0 {
            let needleColor = inRedZone ? palette.red : (palette.isLight ? palette.paper : UIColor.white)
            let pInner = CGPoint(x: center.x + (innerWellRadius + 2) * cos(end),
                                 y: center.y + (innerWellRadius + 2) * sin(end))
            let pOuter = CGPoint(x: center.x + (ringRadius + 3) * cos(end),
                                 y: center.y + (ringRadius + 3) * sin(end))
            let needle = UIBezierPath()
            needle.move(to: pInner)
            needle.addLine(to: pOuter)
            needle.lineWidth = palette.isLight ? 3.8 : 3.2
            needle.lineCapStyle = .round
            needleColor.setStroke()
            needle.stroke()
        }
    }

    private static func drawSpeedBattery(center: CGPoint, percent: Int?,
                                         dialFont: DashboardDialFont, palette: Palette) {
        // Hugs the bottom of the inner well (wellR = 66 -> arc radius = 74, bottom Y = 314)
        // with ⚡ XX% right below (Y = 322...342), keeping completely clear of Yadea's bottom-center green circle (Y≈348+).
        let start = CGFloat.pi * 0.78
        let end = CGFloat.pi * 0.22
        let radius: CGFloat = 74
        guard let percent else {
            // Neither BMS nor phone battery available: draw clean M tri-color stripes (no -- placeholder)
            let stripes: [UIColor] = [
                UIColor(red: 0.11, green: 0.52, blue: 0.90, alpha: 1),
                UIColor(red: 0.20, green: 0.12, blue: 0.62, alpha: 1),
                UIColor(red: 0.86, green: 0.09, blue: 0.13, alpha: 1)
            ]
            let yTop = center.y + 82
            let yBot = yTop + 12
            let w: CGFloat = 7
            let skew: CGFloat = 5
            let startX = center.x - 13
            for (idx, c) in stripes.enumerated() {
                let sx = startX + CGFloat(idx) * (w + 1)
                fillPolygon([
                    CGPoint(x: sx + skew, y: yTop),
                    CGPoint(x: sx + w + skew, y: yTop),
                    CGPoint(x: sx + w, y: yBot),
                    CGPoint(x: sx, y: yBot)
                ], color: c)
            }
            return
        }
        let batteryColor: UIColor = percent <= 20 ? palette.red : (percent <= 40 ? palette.amber : palette.green)
        let track = UIBezierPath(arcCenter: center, radius: radius,
                                 startAngle: start, endAngle: end, clockwise: false)
        strokeWidgetArc(track, width: 4.5, color: palette.unlitSlot.withAlphaComponent(palette.isLight ? 0.55 : 0.78))
        if percent > 0 {
            let fraction = CGFloat(min(percent, 100)) / 100
            let progressArc = UIBezierPath(arcCenter: center, radius: radius,
                                           startAngle: start, endAngle: start + (end - start) * fraction, clockwise: false)
            strokeWidgetArc(progressArc, width: 4.5, color: batteryColor)
        }

        let value = "\(percent)%"
        let font = dialFont.font(size: 16.5, weight: .semibold)
        let width = ceil((value as NSString).size(withAttributes: [.font: font]).width)
        let left = center.x - (13 + 5 + width) / 2
        let top = center.y + 83
        Self.fillPolygon([
            CGPoint(x: left + 7.5, y: top),
            CGPoint(x: left + 7.5, y: top + 6.5),
            CGPoint(x: left + 13, y: top + 6.5),
            CGPoint(x: left + 5.5, y: top + 16.5),
            CGPoint(x: left + 5.5, y: top + 9.5),
            CGPoint(x: left, y: top + 9.5)
        ], color: batteryColor)
        Self.draw(value, in: CGRect(x: left + 18, y: top - 2, width: width + 4, height: 22),
                  font: font, color: palette.paper)
    }

    private static func drawWidget(in g: CGContext, _ rect: CGRect, cornerRadius: CGFloat = 22,
                                   borderColor: UIColor? = nil, borderWidth: CGFloat = 1.0,
                                   palette: Palette, notched: Bool = false) {
        let card = modularCardPath(rect, notched: notched, cornerRadius: cornerRadius)
        palette.surface.setFill()
        card.fill()

        // Top 1px metallic specular highlight in dark mode
        if !palette.isLight {
            g.saveGState()
            card.addClip()
            UIColor.white.withAlphaComponent(0.14).setFill()
            g.fill(CGRect(x: rect.minX + cornerRadius, y: rect.minY + 1,
                          width: max(0, rect.width - cornerRadius * 2), height: 1))
            g.restoreGState()
        }

        (borderColor ?? palette.hairline).setStroke()
        card.lineWidth = borderWidth
        card.stroke()
    }

    private static func strokeWidgetArc(_ path: UIBezierPath, width: CGFloat, color: UIColor) {
        path.lineWidth = width
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }

    private static func drawWidgetDial(in g: CGContext, center: CGPoint, radius: CGFloat,
                                       progress: CGFloat, accent: UIColor, track: UIColor, tickCount: Int) {
        let start = CGFloat.pi * 0.78
        let span = CGFloat.pi * 1.44
        let clamped = min(max(progress, 0), 1)
        let litCount = Int((clamped * CGFloat(tickCount)).rounded())

        let active = CGMutablePath()
        let inactive = CGMutablePath()
        for index in 0..<tickCount {
            let angle = start + span * CGFloat(index) / CGFloat(max(1, tickCount - 1))
            let outerR = radius
            let innerR = radius - (index % 7 == 0 ? 15 : 11)
            let target = index < litCount ? active : inactive
            target.move(to: CGPoint(x: center.x + innerR * cos(angle), y: center.y + innerR * sin(angle)))
            target.addLine(to: CGPoint(x: center.x + outerR * cos(angle), y: center.y + outerR * sin(angle)))
        }

        g.saveGState()
        g.setLineCap(.round)
        g.setLineWidth(4.2)
        g.setStrokeColor(track.cgColor)
        g.addPath(inactive)
        g.strokePath()

        g.setLineWidth(4.2)
        g.setStrokeColor(accent.cgColor)
        g.addPath(active)
        g.strokePath()
        g.restoreGState()
    }

    private static func drawCompassRuler(in g: CGContext, rect: CGRect, course: CLLocationDirection, palette: Palette) {
        let trackY = rect.midY
        palette.hairline.setFill()
        g.fill(CGRect(x: rect.minX, y: trackY - 0.5, width: rect.width, height: 1))

        let tickCount = 12
        for i in 0...tickCount {
            let x = rect.minX + rect.width * CGFloat(i) / CGFloat(tickCount)
            let isMajor = i % 3 == 0
            let h: CGFloat = isMajor ? 7 : 4
            palette.secondary.withAlphaComponent(isMajor ? 0.55 : 0.30).setFill()
            g.fill(CGRect(x: x - 0.5, y: trackY - h / 2, width: 1, height: h))
        }

        let frac = CGFloat((course.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 360.0)
        let dotX = rect.minX + rect.width * frac
        palette.paper.setFill()
        UIBezierPath(ovalIn: CGRect(x: dotX - 3, y: trackY - 3, width: 6, height: 6)).fill()
    }

    private static func drawNavVectorGlyph(in g: CGContext, symbol: String, center: CGPoint,
                                           size: CGFloat, lineWidth: CGFloat, color: UIColor) {
        g.saveGState()
        g.translateBy(x: center.x, y: center.y)
        g.setStrokeColor(color.cgColor)
        g.setFillColor(color.cgColor)
        g.setLineWidth(lineWidth)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        let r = size * 0.42

        switch symbol {
        case "arrow.turn.up.right":
            g.move(to: CGPoint(x: -r * 0.50, y: r * 0.88))
            g.addLine(to: CGPoint(x: -r * 0.50, y: -r * 0.10))
            g.addQuadCurve(to: CGPoint(x: -r * 0.14, y: -r * 0.44), control: CGPoint(x: -r * 0.50, y: -r * 0.44))
            g.addLine(to: CGPoint(x: r * 0.80, y: -r * 0.44))
            g.strokePath()
            g.move(to: CGPoint(x: r * 0.36, y: -r * 0.88))
            g.addLine(to: CGPoint(x: r * 0.86, y: -r * 0.44))
            g.addLine(to: CGPoint(x: r * 0.36, y: r * 0.0))
            g.strokePath()
        case "arrow.turn.up.left":
            g.move(to: CGPoint(x: r * 0.50, y: r * 0.88))
            g.addLine(to: CGPoint(x: r * 0.50, y: -r * 0.10))
            g.addQuadCurve(to: CGPoint(x: r * 0.14, y: -r * 0.44), control: CGPoint(x: r * 0.50, y: -r * 0.44))
            g.addLine(to: CGPoint(x: -r * 0.80, y: -r * 0.44))
            g.strokePath()
            g.move(to: CGPoint(x: -r * 0.36, y: -r * 0.88))
            g.addLine(to: CGPoint(x: -r * 0.86, y: -r * 0.44))
            g.addLine(to: CGPoint(x: -r * 0.36, y: r * 0.0))
            g.strokePath()
        case "arrow.up.right":
            g.move(to: CGPoint(x: -r * 0.42, y: r * 0.82))
            g.addLine(to: CGPoint(x: -r * 0.42, y: r * 0.12))
            g.addLine(to: CGPoint(x: r * 0.62, y: -r * 0.72))
            g.strokePath()
            g.move(to: CGPoint(x: r * 0.06, y: -r * 0.76))
            g.addLine(to: CGPoint(x: r * 0.68, y: -r * 0.76))
            g.addLine(to: CGPoint(x: r * 0.58, y: -r * 0.16))
            g.strokePath()
        case "arrow.up.left":
            g.move(to: CGPoint(x: r * 0.42, y: r * 0.82))
            g.addLine(to: CGPoint(x: r * 0.42, y: r * 0.12))
            g.addLine(to: CGPoint(x: -r * 0.62, y: -r * 0.72))
            g.strokePath()
            g.move(to: CGPoint(x: -r * 0.06, y: -r * 0.76))
            g.addLine(to: CGPoint(x: -r * 0.68, y: -r * 0.76))
            g.addLine(to: CGPoint(x: -r * 0.58, y: -r * 0.16))
            g.strokePath()
        case "arrow.uturn.left":
            g.move(to: CGPoint(x: r * 0.48, y: r * 0.84))
            g.addLine(to: CGPoint(x: r * 0.48, y: -r * 0.24))
            g.addArc(center: CGPoint(x: 0, y: -r * 0.24), radius: r * 0.48,
                     startAngle: 0, endAngle: .pi, clockwise: true)
            g.addLine(to: CGPoint(x: -r * 0.48, y: r * 0.56))
            g.strokePath()
            g.move(to: CGPoint(x: -r * 0.84, y: r * 0.24))
            g.addLine(to: CGPoint(x: -r * 0.48, y: r * 0.64))
            g.addLine(to: CGPoint(x: -r * 0.12, y: r * 0.24))
            g.strokePath()
        case "arrow.up":
            g.move(to: CGPoint(x: 0, y: r * 0.88))
            g.addLine(to: CGPoint(x: 0, y: -r * 0.80))
            g.strokePath()
            g.move(to: CGPoint(x: -r * 0.54, y: -r * 0.26))
            g.addLine(to: CGPoint(x: 0, y: -r * 0.86))
            g.addLine(to: CGPoint(x: r * 0.54, y: -r * 0.26))
            g.strokePath()
        case "flag.checkered":
            g.move(to: CGPoint(x: -r * 0.48, y: r * 0.88))
            g.addLine(to: CGPoint(x: -r * 0.48, y: -r * 0.82))
            g.strokePath()
            g.move(to: CGPoint(x: -r * 0.48, y: -r * 0.78))
            g.addLine(to: CGPoint(x: r * 0.76, y: -r * 0.46))
            g.addLine(to: CGPoint(x: -r * 0.48, y: r * 0.08))
            g.closePath()
            g.fillPath()
        case "arrow.clockwise":
            let rad = r * 0.66
            let arc = UIBezierPath(arcCenter: .zero, radius: rad,
                                   startAngle: .pi * 0.25, endAngle: .pi * 1.75, clockwise: true)
            arc.lineWidth = lineWidth
            arc.lineCapStyle = .round
            color.setStroke()
            arc.stroke()
            let ex = rad * 0.7071
            let ey = -rad * 0.7071
            let wing = r * 0.42
            g.move(to: CGPoint(x: ex - wing, y: ey))
            g.addLine(to: CGPoint(x: ex, y: ey))
            g.addLine(to: CGPoint(x: ex, y: ey - wing))
            g.strokePath()
        case "exclamationmark.circle", "location.slash":
            g.addEllipse(in: CGRect(x: -r * 0.76, y: -r * 0.76, width: r * 1.52, height: r * 1.52))
            g.strokePath()
            g.move(to: CGPoint(x: 0, y: -r * 0.36))
            g.addLine(to: CGPoint(x: 0, y: r * 0.12))
            g.strokePath()
            g.fillEllipse(in: CGRect(x: -1.6, y: r * 0.32, width: 3.2, height: 3.2))
        default:
            // Minimal navigation compass pointer
            g.move(to: CGPoint(x: r * 0.68, y: -r * 0.68))
            g.addLine(to: CGPoint(x: -r * 0.72, y: -r * 0.08))
            g.addLine(to: CGPoint(x: -r * 0.10, y: r * 0.10))
            g.addLine(to: CGPoint(x: r * 0.08, y: r * 0.72))
            g.closePath()
            g.strokePath()
        }
        g.restoreGState()
    }

    private static func drawRadarBackdrop(in g: CGContext, mapRect: CGRect, anchor: CGPoint,
                                          coneColor: UIColor, palette: Palette) {
        let mapBg = palette.isLight
            ? UIColor(red: 242.0 / 255, green: 245.0 / 255, blue: 250.0 / 255, alpha: 1)
            : UIColor(red: 13.0 / 255, green: 16.0 / 255, blue: 22.0 / 255, alpha: 1)
        mapBg.setFill()
        g.fill(mapRect)

        // 24px reference grid
        let gridColor = palette.isLight
            ? UIColor(red: 18.0 / 255, green: 26.0 / 255, blue: 41.0 / 255, alpha: 0.045)
            : UIColor.white.withAlphaComponent(0.035)
        gridColor.setStroke()
        let gridPath = CGMutablePath()
        var gx = mapRect.minX + 18
        while gx < mapRect.maxX {
            gridPath.move(to: CGPoint(x: gx, y: mapRect.minY))
            gridPath.addLine(to: CGPoint(x: gx, y: mapRect.maxY))
            gx += 24
        }
        var gy = mapRect.minY + 12
        while gy < mapRect.maxY {
            gridPath.move(to: CGPoint(x: mapRect.minX, y: gy))
            gridPath.addLine(to: CGPoint(x: mapRect.maxX, y: gy))
            gy += 24
        }
        g.setLineWidth(1.0)
        g.addPath(gridPath)
        g.strokePath()

        // Concentric distance rings (r = 40, 80) centered on rider anchor
        let ringColor = palette.isLight
            ? UIColor(red: 18.0 / 255, green: 26.0 / 255, blue: 41.0 / 255, alpha: 0.07)
            : UIColor.white.withAlphaComponent(0.06)
        ringColor.setStroke()
        for r in [40.0, 80.0] as [CGFloat] {
            let ring = UIBezierPath(ovalIn: CGRect(x: anchor.x - r, y: anchor.y - r, width: r * 2, height: r * 2))
            ring.lineWidth = 1.0
            ring.stroke()
        }

        // Forward 56° radar FOV cone (r = 74, 14% -> 0% fade)
        let coneRadius: CGFloat = 74
        let halfAngle: CGFloat = 28.0 * .pi / 180.0
        let cone = UIBezierPath()
        cone.move(to: anchor)
        cone.addArc(withCenter: anchor, radius: coneRadius,
                    startAngle: -.pi / 2 - halfAngle, endAngle: -.pi / 2 + halfAngle, clockwise: true)
        cone.close()
        g.saveGState()
        cone.addClip()
        let coneColors = [
            coneColor.withAlphaComponent(palette.isLight ? 0.12 : 0.14).cgColor,
            coneColor.withAlphaComponent(0.0).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: coneColors, locations: [0, 1]) {
            g.drawLinearGradient(grad, start: anchor,
                                 end: CGPoint(x: anchor.x, y: anchor.y - coneRadius), options: [])
        }
        g.restoreGState()
    }

    private static func drawRoadChevrons(in g: CGContext, points: [CGPoint], spacing: CGFloat = 28) {
        guard points.count >= 2 else { return }
        var carry: CGFloat = spacing * 0.6
        g.saveGState()
        g.setStrokeColor(UIColor.white.withAlphaComponent(0.75).cgColor)
        g.setLineWidth(1.4)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        for i in 0..<(points.count - 1) {
            let p0 = points[i]
            let p1 = points[i + 1]
            let dx = p1.x - p0.x
            let dy = p1.y - p0.y
            let segLen = hypot(dx, dy)
            guard segLen > 1 else { continue }
            let ux = dx / segLen
            let uy = dy / segLen
            var d = carry
            while d < segLen - 6 {
                let cx = p0.x + ux * d
                let cy = p0.y + uy * d
                // 5x5 chevron pointing along (ux, uy)
                let tip = CGPoint(x: cx + ux * 2.5, y: cy + uy * 2.5)
                let left = CGPoint(x: cx - ux * 2.2 - uy * 2.6, y: cy - uy * 2.2 + ux * 2.6)
                let right = CGPoint(x: cx - ux * 2.2 + uy * 2.6, y: cy - uy * 2.2 - ux * 2.6)
                g.move(to: left)
                g.addLine(to: tip)
                g.addLine(to: right)
                g.strokePath()
                d += spacing
            }
            carry = max(6, d - segLen)
        }
        g.restoreGState()
    }

    private static func drawRiderCursor(at anchor: CGPoint, palette: Palette) {
        let cursor = UIBezierPath()
        cursor.move(to: CGPoint(x: anchor.x, y: anchor.y - 9.5))
        cursor.addLine(to: CGPoint(x: anchor.x + 8, y: anchor.y + 8.5))
        cursor.addLine(to: CGPoint(x: anchor.x, y: anchor.y + 4.5))
        cursor.addLine(to: CGPoint(x: anchor.x - 8, y: anchor.y + 8.5))
        cursor.close()
        palette.paper.setFill()
        cursor.fill()
        (palette.isLight ? UIColor(white: 0.15, alpha: 0.85) : UIColor(red: 0.05, green: 0.06, blue: 0.09, alpha: 0.95)).setStroke()
        cursor.lineWidth = 1.8
        cursor.stroke()
    }

    private static func drawRideGuidance(in g: CGContext, rect: CGRect, guidance: AmapRideCue,
                                         mapSnapshot: AmapRideMapSnapshot?, courseDegrees: Double?,
                                         headingText: String?, gpsTag: String, rideTrail: [CGPoint],
                                         currentKmh: Double, palette: Palette, notched: Bool) {
        let extra = rect.width - 222
        let headerTextWidth: CGFloat = notched ? rect.maxX - YadeaInstrumentProfile.notchWidth - 10 - 94 : 154 + extra
        let distance = parseNavigationDistance(guidance.distance)
        let hasDistance = !distance.value.isEmpty
        let isArrived = !hasDistance && guidance.symbol == "flag.checkered"
        let isPlanning = !hasDistance && guidance.symbol == "arrow.clockwise"
        let isAlert = !hasDistance && (guidance.symbol == "exclamationmark.circle" || guidance.symbol == "location.slash")
        let isDegraded = isPlanning || isAlert
        let isTurn = guidance.symbol != "arrow.up" && guidance.symbol != "flag.checkered"
        let imminent = hasDistance && isTurn && (distance.meters ?? .infinity) <= 60
        let isIdle = !hasDistance && !isArrived && !isDegraded

        let accent: UIColor
        if imminent { accent = palette.amber }
        else if hasDistance { accent = palette.cyan }
        else if isArrived { accent = palette.green }
        else if isDegraded { accent = guidance.symbol == "exclamationmark.circle" ? palette.red : palette.amber }
        else { accent = palette.cyan }

        // Outer card shell (230x248, r=22; symmetric with right power card)
        let cardBorder = imminent
            ? palette.amber.withAlphaComponent(palette.isLight ? 0.70 : 0.85)
            : palette.hairline
        Self.drawWidget(in: g, rect, cornerRadius: 22, borderColor: cardBorder,
                        borderWidth: imminent ? 1.4 : 1.0, palette: palette, notched: notched)

        // MARK: Zone 1 — Top TBT / Free-Ride Header (Y = 114...184, h = 70)
        if imminent {
            g.saveGState()
            let outerClip = modularCardPath(rect.insetBy(dx: 0.5, dy: 0.5), notched: notched, cornerRadius: 21)
            outerClip.addClip()
            palette.amber.withAlphaComponent(palette.isLight ? 0.08 : 0.10).setFill()
            g.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 70))
            g.restoreGState()
        }

        let badgeRect = CGRect(x: 40, y: 127, width: 44, height: 44)
        let badgeFill: UIColor
        if imminent { badgeFill = palette.amber.withAlphaComponent(0.22) }
        else if hasDistance { badgeFill = palette.cyan.withAlphaComponent(0.16) }
        else if isArrived { badgeFill = palette.green.withAlphaComponent(0.18) }
        else if isDegraded { badgeFill = accent.withAlphaComponent(0.16) }
        else { badgeFill = palette.cyan.withAlphaComponent(0.14) }
        badgeFill.setFill()
        UIBezierPath(roundedRect: badgeRect, cornerRadius: 12).fill()

        let badgeGlyphColor: UIColor = isIdle ? palette.cyan
            : (imminent ? palette.amber : (palette.isLight ? accent : palette.paper))
        Self.drawNavVectorGlyph(in: g, symbol: guidance.symbol,
                                center: CGPoint(x: 62, y: 149), size: 26, lineWidth: 3.0,
                                color: badgeGlyphColor)

        if hasDistance {
            let numSize: CGFloat = distance.value.count >= 4 ? 24 : 28
            let numFont = Self.roundedFont(size: numSize, weight: .bold, monospacedDigits: true)
            let unitFont = Self.roundedFont(size: 13.5, weight: .medium)
            let distAttr = NSMutableAttributedString(string: distance.value, attributes: [
                .font: numFont, .foregroundColor: palette.paper
            ])
            if !distance.unit.isEmpty {
                distAttr.append(NSAttributedString(string: " \(distance.unit)", attributes: [
                    .font: unitFont, .foregroundColor: palette.secondary
                ]))
            }
            distAttr.draw(in: CGRect(x: 94, y: 154 - numFont.ascender, width: headerTextWidth, height: 34))

            let actionPara = NSMutableParagraphStyle()
            actionPara.lineBreakMode = .byTruncatingTail
            let line2 = NSMutableAttributedString(string: guidance.title, attributes: [
                .font: Self.roundedFont(size: 13.5, weight: .medium),
                .foregroundColor: imminent ? palette.amber : palette.paper,
                .paragraphStyle: actionPara
            ])
            if !guidance.detail.isEmpty {
                line2.append(NSAttributedString(string: " · \(guidance.detail)", attributes: [
                    .font: Self.roundedFont(size: 13.5, weight: .medium),
                    .foregroundColor: palette.silver,
                    .paragraphStyle: actionPara
                ]))
            }
            line2.draw(in: CGRect(x: 94, y: 160, width: headerTextWidth, height: 18))
        } else if isArrived {
            Self.draw("已到达", in: CGRect(x: 94, y: 132, width: headerTextWidth, height: 26),
                      font: Self.roundedFont(size: 21, weight: .bold), color: palette.green)
            Self.draw(guidance.detail, in: CGRect(x: 94, y: 160, width: headerTextWidth, height: 18),
                      font: Self.roundedFont(size: 13.5, weight: .medium),
                      color: palette.silver, lineBreakMode: .byTruncatingTail)
        } else if isDegraded {
            let statusHeadline = guidance.symbol == "location.slash" ? "定位信号弱" : "偏航重算中…"
            Self.draw(statusHeadline, in: CGRect(x: 94, y: 134, width: headerTextWidth, height: 24),
                      font: Self.roundedFont(size: 16.5, weight: .semibold), color: accent,
                      lineBreakMode: .byTruncatingTail)
            Self.draw(guidance.detail, in: CGRect(x: 94, y: 160, width: headerTextWidth, height: 18),
                      font: Self.roundedFont(size: 12.5, weight: .medium),
                      color: palette.secondary, lineBreakMode: .byTruncatingTail)
        } else {
            // Free-Ride Radar Header: live heading + GPS accuracy
            let primaryHeading = headingText ?? "自由骑行"
            Self.draw(primaryHeading, in: CGRect(x: 94, y: 129, width: headerTextWidth, height: 28),
                      font: Self.roundedFont(size: 24, weight: .bold, monospacedDigits: true), color: palette.paper,
                      lineBreakMode: .byTruncatingTail)
            Self.draw("自由骑行 · \(gpsTag)", in: CGRect(x: 94, y: 160, width: headerTextWidth, height: 18),
                      font: Self.roundedFont(size: 12.5, weight: .medium, monospacedDigits: true),
                      color: palette.secondary, lineBreakMode: .byTruncatingTail)
        }

        // Top hairline (Y = 184)
        palette.hairline.setFill()
        g.fill(CGRect(x: 40, y: 184, width: 206 + extra, height: 1))

        // MARK: Zone 2 — Middle Vector Mini-Map / Free-Ride Radar (X = 29...257, Y = 185...324, 228x139)
        let mapRect = CGRect(x: 29, y: 185, width: 228 + extra - (extra > 0 ? 8 : 0), height: 139)
        let anchor = CGPoint(x: mapRect.midX, y: 296)
        g.saveGState()
        g.clip(to: mapRect)

        Self.drawRadarBackdrop(in: g, mapRect: mapRect, anchor: anchor,
                               coneColor: imminent ? palette.amber : palette.cyan, palette: palette)

        if hasDistance, let snap = mapSnapshot {
            let headingDeg = courseDegrees ?? snap.routeHeadingDegrees
            let rad = headingDeg * .pi / 180.0
            let cosH = cos(rad)
            let sinH = sin(rad)
            let viewRadius: Double = (currentKmh < 18.0 || imminent) ? 90.0 : 180.0
            let scale = 104.0 / viewRadius

            func project(_ pt: CGPoint) -> CGPoint {
                let east = Double(pt.x)
                let north = Double(pt.y)
                let rx = east * cosH - north * sinH
                let ry = east * sinH + north * cosH
                return CGPoint(x: anchor.x + CGFloat(rx * scale),
                               y: anchor.y - CGFloat(ry * scale))
            }

            let projPassed = snap.passedPoints.map(project)
            let projUpcoming = snap.upcomingPoints.map(project)
            let fullRoad = projPassed + (projPassed.isEmpty ? projUpcoming : Array(projUpcoming.dropFirst()))

            // Layer 1: 14px Road Casing (gives real road width)
            if fullRoad.count >= 2 {
                let casingPath = CGMutablePath()
                casingPath.move(to: fullRoad[0])
                for pt in fullRoad.dropFirst() { casingPath.addLine(to: pt) }
                g.setLineCap(.round)
                g.setLineJoin(.round)
                g.setLineWidth(14.0)
                let casingColor = palette.isLight
                    ? UIColor(red: 214.0 / 255, green: 222.0 / 255, blue: 235.0 / 255, alpha: 1)
                    : UIColor(red: 34.0 / 255, green: 40.0 / 255, blue: 52.0 / 255, alpha: 1)
                g.setStrokeColor(casingColor.cgColor)
                g.addPath(casingPath)
                g.strokePath()
            }

            // Passed route inside casing (3px secondary 30%)
            if projPassed.count >= 2 {
                let path = CGMutablePath()
                path.move(to: projPassed[0])
                for pt in projPassed.dropFirst() { path.addLine(to: pt) }
                g.setLineCap(.round)
                g.setLineJoin(.round)
                g.setLineWidth(3.0)
                g.setStrokeColor(palette.secondary.withAlphaComponent(0.30).cgColor)
                g.addPath(path)
                g.strokePath()
            }

            // Layer 2 & 3: Upcoming 10px soft glow band + 5px bright core (zero setShadow)
            if projUpcoming.count >= 2 {
                let path = CGMutablePath()
                path.move(to: projUpcoming[0])
                for pt in projUpcoming.dropFirst() { path.addLine(to: pt) }
                g.setLineCap(.round)
                g.setLineJoin(.round)

                let routeColor = imminent ? palette.amber : palette.cyan
                g.setLineWidth(10.0)
                g.setStrokeColor(routeColor.withAlphaComponent(imminent ? 0.22 : 0.18).cgColor)
                g.addPath(path)
                g.strokePath()

                g.setLineWidth(5.0)
                g.setStrokeColor(routeColor.cgColor)
                g.addPath(path)
                g.strokePath()

                // Layer 4: Directional chevrons every 28px
                Self.drawRoadChevrons(in: g, points: projUpcoming, spacing: 28)
            }

            // Nearest turn vertex emphasis (4.5px dot)
            if let turnPt = snap.nextTurnPoint {
                let sp = project(turnPt)
                let dotColor = imminent ? palette.amber : palette.paper
                dotColor.setFill()
                UIBezierPath(ovalIn: CGRect(x: sp.x - 4.5, y: sp.y - 4.5, width: 9, height: 9)).fill()
            }

            Self.drawRiderCursor(at: anchor, palette: palette)

            // Floating "随后" secondary turn pill (X = 38, Y = 193, h = 22)
            if let sec = snap.secondaryTurn {
                let prefixFont = Self.roundedFont(size: 11, weight: .medium)
                let distFont = Self.roundedFont(size: 11, weight: .semibold, monospacedDigits: true)
                let prefixW = ceil(("随后" as NSString).size(withAttributes: [.font: prefixFont]).width)
                let distW = ceil((sec.distance as NSString).size(withAttributes: [.font: distFont]).width)
                let pillW = min(206, 8 + prefixW + 5 + 11 + 5 + distW + 8)
                let pillRect = CGRect(x: 38, y: 193, width: pillW, height: 22)
                let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: 7)
                let pillBg = palette.isLight
                    ? UIColor.white.withAlphaComponent(0.92)
                    : UIColor(red: 22.0 / 255, green: 25.0 / 255, blue: 32.0 / 255, alpha: 0.88)
                pillBg.setFill()
                pillPath.fill()
                palette.hairline.setStroke()
                pillPath.lineWidth = 1.0
                pillPath.stroke()

                Self.draw("随后", in: CGRect(x: pillRect.minX + 8, y: pillRect.minY + 4, width: prefixW + 2, height: 14),
                          font: prefixFont, color: palette.secondary)
                Self.drawNavVectorGlyph(in: g, symbol: sec.symbol,
                                        center: CGPoint(x: pillRect.minX + 8 + prefixW + 5 + 5.5, y: pillRect.midY),
                                        size: 11, lineWidth: 1.6, color: palette.paper)
                Self.draw(sec.distance, in: CGRect(x: pillRect.minX + 8 + prefixW + 21, y: pillRect.minY + 4, width: distW + 4, height: 14),
                          font: distFont, color: palette.paper)
            }
        } else if isArrived {
            let center = CGPoint(x: mapRect.midX, y: mapRect.midY - 4)
            for radius in [36.0, 22.0] as [CGFloat] {
                let ring = UIBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                       width: radius * 2, height: radius * 2))
                palette.green.withAlphaComponent(radius > 28 ? 0.18 : 0.36).setStroke()
                ring.lineWidth = 1.6
                ring.stroke()
            }
            Self.drawNavVectorGlyph(in: g, symbol: "flag.checkered", center: center,
                                    size: 26, lineWidth: 2.6, color: palette.green)
        } else if isDegraded {
            let center = CGPoint(x: mapRect.midX, y: mapRect.midY - 12)
            Self.drawNavVectorGlyph(in: g, symbol: guidance.symbol, center: center,
                                    size: 28, lineWidth: 2.4, color: accent)
            let msg = guidance.symbol == "location.slash" ? "等待 GPS 信号恢复" : "正在重新规划路线"
            Self.draw(msg, in: CGRect(x: mapRect.minX + 12, y: center.y + 22, width: mapRect.width - 24, height: 18),
                      font: Self.roundedFont(size: 12, weight: .medium),
                      color: palette.secondary, alignment: .center)
        } else {
            // Free-Ride Radar: rotating compass letters + recent 200m GPS trail
            let hdg = courseDegrees ?? 0
            let rad = hdg * .pi / 180.0
            let cosH = cos(rad)
            let sinH = sin(rad)
            let compassRadius: CGFloat = 92
            for (deg, lbl) in [(0.0, "N"), (90.0, "E"), (180.0, "S"), (270.0, "W")] {
                let rel = (deg - hdg) * .pi / 180.0
                let cx = anchor.x + compassRadius * CGFloat(sin(rel))
                let cy = anchor.y - compassRadius * CGFloat(cos(rel))
                if mapRect.insetBy(dx: 10, dy: 8).contains(CGPoint(x: cx, y: cy)) {
                    Self.draw(lbl, in: CGRect(x: cx - 8, y: cy - 6, width: 16, height: 12),
                              font: Self.roundedFont(size: 10, weight: .semibold),
                              color: lbl == "N" ? palette.cyan.withAlphaComponent(0.80) : palette.secondary.withAlphaComponent(0.55),
                              alignment: .center)
                }
            }

            if rideTrail.count >= 2 {
                let scale = 104.0 / 160.0
                let projTrail: [CGPoint] = rideTrail.map { pt in
                    let rx = Double(pt.x) * cosH - Double(pt.y) * sinH
                    let ry = Double(pt.x) * sinH + Double(pt.y) * cosH
                    return CGPoint(x: anchor.x + CGFloat(rx * scale),
                                   y: anchor.y - CGFloat(ry * scale))
                }
                let trailPath = CGMutablePath()
                trailPath.move(to: projTrail[0])
                for pt in projTrail.dropFirst() { trailPath.addLine(to: pt) }
                g.setLineCap(.round)
                g.setLineJoin(.round)
                g.setLineWidth(6.0)
                g.setStrokeColor(palette.cyan.withAlphaComponent(0.18).cgColor)
                g.addPath(trailPath)
                g.strokePath()
                g.setLineWidth(3.0)
                g.setStrokeColor(palette.cyan.withAlphaComponent(0.85).cgColor)
                g.addPath(trailPath)
                g.strokePath()
            } else {
                let halo = UIBezierPath(ovalIn: CGRect(x: anchor.x - 16, y: anchor.y - 16, width: 32, height: 32))
                palette.cyan.withAlphaComponent(0.42).setStroke()
                halo.lineWidth = 1.5
                halo.stroke()
            }

            Self.drawRiderCursor(at: anchor, palette: palette)
        }
        g.restoreGState()

        // MARK: Zone 3 — Bottom Trip Summary Bar (Y = 324...362, h = 38)
        palette.hairline.setFill()
        g.fill(CGRect(x: 40, y: 324, width: 206 + extra, height: 1))

        if hasDistance, let snap = mapSnapshot {
            let remText = snap.remainingMeters >= 1_000
                ? String(format: "剩 %.1f km", snap.remainingMeters / 1_000)
                : "剩 \(max(0, Int((snap.remainingMeters / 10).rounded()) * 10)) m"
            let etaMin = max(1, Int((snap.remainingMeters / 260.0).rounded()))
            Self.draw(remText, in: CGRect(x: 40, y: 330, width: 124, height: 18),
                      font: Self.roundedFont(size: 13.5, weight: .semibold, monospacedDigits: true),
                      color: palette.paper)
            Self.draw("约 \(etaMin) 分", in: CGRect(x: 168 + extra, y: 331, width: 78, height: 16),
                      font: Self.roundedFont(size: 12, weight: .medium, monospacedDigits: true),
                      color: palette.secondary, alignment: .right)

            let frac = CGFloat(min(1, max(0, 1.0 - snap.remainingMeters / max(1, snap.totalMeters))))
            let barRect = CGRect(x: 40, y: 352, width: 206 + extra, height: 4)
            palette.unlitSlot.setFill()
            UIBezierPath(roundedRect: barRect, cornerRadius: 2).fill()
            let fillColor = snap.remainingMeters <= 120 ? palette.green : palette.cyan
            fillColor.setFill()
            UIBezierPath(roundedRect: CGRect(x: 40, y: 352, width: max(6, (206 + extra) * frac), height: 4),
                         cornerRadius: 2).fill()
        } else if isArrived {
            Self.draw(guidance.detail, in: CGRect(x: 40, y: 330, width: 136, height: 18),
                      font: Self.roundedFont(size: 13.5, weight: .semibold),
                      color: palette.paper, lineBreakMode: .byTruncatingTail)
            Self.draw("已到达", in: CGRect(x: 180 + extra, y: 331, width: 66, height: 16),
                      font: Self.roundedFont(size: 12, weight: .medium),
                      color: palette.green, alignment: .right)
            palette.green.setFill()
            UIBezierPath(roundedRect: CGRect(x: 40, y: 352, width: 206 + extra, height: 4), cornerRadius: 2).fill()
        } else if isDegraded {
            Self.draw("等待定位", in: CGRect(x: 40, y: 330, width: 206 + extra, height: 18),
                      font: Self.roundedFont(size: 12.5, weight: .medium), color: palette.secondary)
            palette.unlitSlot.setFill()
            UIBezierPath(roundedRect: CGRect(x: 40, y: 352, width: 206 + extra, height: 4), cornerRadius: 2).fill()
        } else {
            // Free-Ride standby footer
            Self.draw("手机端发起导航", in: CGRect(x: 40, y: 335, width: 132, height: 18),
                      font: Self.roundedFont(size: 12.5, weight: .medium), color: palette.silver)
            let pill = CGRect(x: 182 + extra, y: 333, width: 64, height: 20)
            palette.cyan.withAlphaComponent(palette.isLight ? 0.12 : 0.16).setFill()
            UIBezierPath(roundedRect: pill, cornerRadius: 6).fill()
            Self.draw("导航待命", in: CGRect(x: pill.minX, y: pill.minY + 2.5, width: pill.width, height: 15),
                      font: Self.roundedFont(size: 11, weight: .semibold),
                      color: palette.cyan, alignment: .center)
        }
    }

    private static func draw(_ text: String, in rect: CGRect, font: UIFont, color: UIColor,
                             alignment: NSTextAlignment = .left,
                             lineBreakMode: NSLineBreakMode = .byClipping) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = lineBreakMode
        (text as NSString).draw(in: rect, withAttributes: [
            .font: font, .foregroundColor: color, .paragraphStyle: style
        ])
    }

    private func configureView() {
        title = "骑行仪表"

        // MARK: Header (Apple HIG large-title hierarchy + active theme capsule)
        headingLabel.text = "YadaFlow"
        headingLabel.font = .systemFont(ofSize: 28, weight: .bold)
        headingLabel.adjustsFontForContentSizeCategory = true
        headingLabel.accessibilityTraits.insert(.header)

        styleBadgeLabel.text = "  \(style.title)  "
        styleBadgeLabel.font = .preferredFont(forTextStyle: .footnote)
        styleBadgeLabel.adjustsFontForContentSizeCategory = true
        styleBadgeLabel.textAlignment = .center
        styleBadgeLabel.layer.cornerRadius = 11
        styleBadgeLabel.layer.cornerCurve = .continuous
        styleBadgeLabel.clipsToBounds = true
        styleBadgeLabel.setContentHuggingPriority(.required, for: .horizontal)
        styleBadgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        styleBadgeLabel.translatesAutoresizingMaskIntoConstraints = false

        let badgeContainer = UIView()
        badgeContainer.addSubview(styleBadgeLabel)
        NSLayoutConstraint.activate([
            styleBadgeLabel.leadingAnchor.constraint(equalTo: badgeContainer.leadingAnchor),
            styleBadgeLabel.trailingAnchor.constraint(equalTo: badgeContainer.trailingAnchor),
            styleBadgeLabel.topAnchor.constraint(equalTo: badgeContainer.topAnchor),
            styleBadgeLabel.bottomAnchor.constraint(equalTo: badgeContainer.bottomAnchor),
            styleBadgeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 86),
            styleBadgeLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 24)
        ])

        let headerRow = UIStackView(arrangedSubviews: [headingLabel, UIView(), badgeContainer])
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 10

        // MARK: Hero Live Preview Card (continuous corners, subtle border)
        previewCard.layer.cornerRadius = 18
        previewCard.layer.cornerCurve = .continuous
        previewCard.layer.borderWidth = 0.5
        previewCard.clipsToBounds = true

        preview.contentMode = .scaleAspectFit
        preview.layer.cornerRadius = 14
        preview.layer.cornerCurve = .continuous
        preview.clipsToBounds = true
        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.isUserInteractionEnabled = true
        preview.isAccessibilityElement = true
        preview.accessibilityLabel = "仪表实时预览"
        preview.accessibilityHint = "轻点\(closeButtonTitle)"
        preview.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(stopProjection)))
        previewCard.addSubview(preview)
        NSLayoutConstraint.activate([
            preview.leadingAnchor.constraint(equalTo: previewCard.leadingAnchor, constant: 6),
            preview.trailingAnchor.constraint(equalTo: previewCard.trailingAnchor, constant: -6),
            preview.topAnchor.constraint(equalTo: previewCard.topAnchor, constant: 6),
            preview.bottomAnchor.constraint(equalTo: previewCard.bottomAnchor, constant: -6)
        ])
        updatePreviewAspect()

        // MARK: Primary Action (Prominent Filled iOS CTA)
        var navigationStyle = UIButton.Configuration.filled()
        navigationStyle.title = "骑行导航"
        navigationStyle.image = UIImage(systemName: "location.fill")
        navigationStyle.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        navigationStyle.imagePadding = 8
        navigationStyle.cornerStyle = .large
        navigationStyle.baseBackgroundColor = .systemBlue
        navigationStyle.baseForegroundColor = .white
        navigationStyle.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.preferredFont(forTextStyle: .headline)
            return out
        }
        navigationButton.configuration = navigationStyle
        navigationButton.addTarget(self, action: #selector(openNavigation), for: .touchUpInside)

        // MARK: Segmented & Pop-up Controls
        styleControl.selectedSegmentIndex = style.segmentIndex
        styleControl.accessibilityLabel = "表盘主题"
        styleControl.addTarget(self, action: #selector(styleControlChanged), for: .valueChanged)

        themeControl.selectedSegmentIndex = themeMode.rawValue
        themeControl.accessibilityLabel = "表盘外观"
        themeControl.addTarget(self, action: #selector(themeControlChanged), for: .valueChanged)


        leftModeControl.addTarget(self, action: #selector(leftModeChanged), for: .valueChanged)
        rightModeControl.addTarget(self, action: #selector(rightModeChanged), for: .valueChanged)

        configurePopupButton(trackBootModeButton)
        configurePopupButton(trackRightModeButton)
        configurePopupButton(trackLimitButton)
        trackLeftSlotButtons.forEach(configurePopupButton)
        trackBottomSlotButtons.forEach(configurePopupButton)
        configurePopupButton(dialFontButton)
        configurePopupButton(presetButton)
        configurePopupButton(leftLargeButton)
        configurePopupButton(leftTopButton)
        configurePopupButton(leftBottomButton)
        configurePopupButton(rightLargeButton)
        configurePopupButton(rightTopButton)
        configurePopupButton(rightBottomButton)

        sectionLabels.removeAll()

        // MARK: Grouped Card 1 — 表盘设置
        speedCap25Switch.isOn = speedCap25Enabled
        speedCap25Switch.addTarget(self, action: #selector(speedCap25Changed), for: .valueChanged)
        let speedCapRowView = makeSwitchRow(icon: "speedometer", tint: .systemGreen, title: "最高 25 km/h 显示", toggle: speedCap25Switch)

        let dialFontRowView = makePopupRow(icon: "textformat", tint: .systemPurple, title: "圆盘字体", button: dialFontButton)
        let dialFontSep = makeHairline()
        dialFontRow = dialFontRowView
        dialFontHairline = dialFontSep

        let displayCard = makeGroupedCard(rows: [
            makeSegmentedRow(icon: "dial.medium.fill", tint: .systemBlue, title: "主题", control: styleControl),
            makeHairline(),
            makeSegmentedRow(icon: "circle.lefthalf.filled", tint: .systemIndigo, title: "外观", control: themeControl),
            makeHairline(),
            speedCapRowView,
            dialFontSep,
            dialFontRowView
        ])
        let displaySection = makeSection(title: "表盘设置", card: displayCard)

        trackEffectsToggle.isOn = trackConfig.performanceMode
        trackEffectsToggle.accessibilityLabel = "流光与动效"
        trackEffectsToggle.addTarget(self, action: #selector(trackPerformanceModeChanged), for: .valueChanged)

        trackPresetControl.addTarget(self, action: #selector(trackPresetChanged), for: .valueChanged)

        trackLyricsToggle.isOn = trackConfig.showMusicLyrics
        trackLyricsToggle.addTarget(self, action: #selector(trackLyricsChanged), for: .valueChanged)

        var bootPreviewCfg = UIButton.Configuration.tinted()
        bootPreviewCfg.title = "预览开机动画"
        bootPreviewCfg.image = UIImage(systemName: "play.fill")
        bootPreviewCfg.imagePadding = 5
        bootPreviewCfg.baseForegroundColor = .systemRed
        bootPreviewCfg.baseBackgroundColor = .systemRed
        bootPreviewCfg.cornerStyle = .medium
        trackBootPreviewButton.configuration = bootPreviewCfg
        trackBootPreviewButton.addTarget(self, action: #selector(trackBootPreviewTapped), for: .touchUpInside)

        var resetCfg = UIButton.Configuration.tinted()
        resetCfg.title = "清零 0-50 与峰值 G"
        resetCfg.image = UIImage(systemName: "arrow.counterclockwise")
        resetCfg.imagePadding = 6
        resetCfg.baseForegroundColor = .systemRed
        resetCfg.baseBackgroundColor = .systemRed
        resetCfg.cornerStyle = .medium
        trackResetRecordsButton.configuration = resetCfg
        trackResetRecordsButton.addTarget(self, action: #selector(trackResetRecordsTapped), for: .touchUpInside)

        let trackLegendLabel = UILabel()
        trackLegendLabel.text = "布局分区：左侧 L1–L3  |  中央车速  |  右侧主卡  |  底部 B1–B4"
        trackLegendLabel.font = .preferredFont(forTextStyle: .caption1)
        trackLegendLabel.textColor = .secondaryLabel
        trackLegendLabel.textAlignment = .center
        trackLegendLabel.numberOfLines = 0

        let trackQuickCard = makeGroupedCard(rows: [
            makeSwitchRow(icon: "bolt.fill", tint: .systemRed, title: "流光与动效", toggle: trackEffectsToggle),
            makeHairline(),
            makePopupRow(icon: "sparkles.tv.fill", tint: .systemRed, title: "开机动画", button: trackBootModeButton),
            makeHairline(),
            makeSegmentedRow(icon: "wand.and.stars", tint: .systemOrange, title: "一键预设", control: trackPresetControl),
            makeHairline(),
            makePopupRow(icon: "rectangle.righthalf.filled", tint: .systemCyan, title: "右侧主卡", button: trackRightModeButton),
            makeHairline(),
            makeActionButtonRow(button: trackBootPreviewButton),
            makeHairline(),
            makeActionButtonRow(button: trackResetRecordsButton)
        ])

        let trackMappingCard = makeGroupedCard(rows: [
            makePopupRow(icon: "1.square.fill", tint: .systemRed, title: "左侧 L1", button: trackLeftSlotButtons[0]),
            makeHairline(),
            makePopupRow(icon: "2.square.fill", tint: .systemCyan, title: "左侧 L2", button: trackLeftSlotButtons[1]),
            makeHairline(),
            makePopupRow(icon: "3.square.fill", tint: .systemGray, title: "左侧 L3", button: trackLeftSlotButtons[2]),
            makeHairline(),
            makeSwitchRow(icon: "music.note.list", tint: .systemPink, title: "右侧音乐显示歌词", toggle: trackLyricsToggle),
            makeHairline(),
            makePopupRow(icon: "rectangle.bottomthird.inset.filled", tint: .systemBlue, title: "底部 B1", button: trackBottomSlotButtons[0]),
            makeHairline(),
            makePopupRow(icon: "rectangle.bottomthird.inset.filled", tint: .systemBlue, title: "底部 B2", button: trackBottomSlotButtons[1]),
            makeHairline(),
            makePopupRow(icon: "rectangle.bottomthird.inset.filled", tint: .systemBlue, title: "底部 B3", button: trackBottomSlotButtons[2]),
            makeHairline(),
            makePopupRow(icon: "rectangle.bottomthird.inset.filled", tint: .systemBlue, title: "底部 B4", button: trackBottomSlotButtons[3]),
            makeHairline(),
            makePopupRow(icon: "speedometer", tint: .systemRed, title: "超速阈值", button: trackLimitButton)
        ])

        let trackSettings = UIStackView(arrangedSubviews: [
            makeSection(title: "F1 快捷控制台", card: trackQuickCard),
            trackLegendLabel,
            makeSection(title: "F1 槽位与阈值", card: trackMappingCard)
        ])
        trackSettings.axis = .vertical
        trackSettings.spacing = 10
        trackSection = trackSettings
        refreshTrackSettings()

        // MARK: Grouped Card 2 — 小组件自定义 (M Power)
        let lLarge = makePopupRow(icon: "square.grid.2x2.fill", tint: .systemBlue, title: "左侧组件", button: leftLargeButton)
        let lTop = makePopupRow(icon: "rectangle.tophalf.filled", tint: .systemBlue, title: "左上组件", button: leftTopButton)
        let lBot = makePopupRow(icon: "rectangle.bottomhalf.filled", tint: .systemBlue, title: "左下组件", button: leftBottomButton)
        leftLargeRow = lLarge
        leftTopRow = lTop
        leftBottomRow = lBot

        let rLarge = makePopupRow(icon: "square.grid.2x2.fill", tint: .systemOrange, title: "右侧组件", button: rightLargeButton)
        let rTop = makePopupRow(icon: "rectangle.tophalf.filled", tint: .systemOrange, title: "右上组件", button: rightTopButton)
        let rBot = makePopupRow(icon: "rectangle.bottomhalf.filled", tint: .systemOrange, title: "右下组件", button: rightBottomButton)
        rightLargeRow = rLarge
        rightTopRow = rTop
        rightBottomRow = rBot

        let widgetsCard = makeGroupedCard(rows: [
            makePopupRow(icon: "wand.and.stars", tint: .systemBlue, title: "一键预设", button: presetButton),
            makeHairline(),
            makeSegmentedRow(icon: "sidebar.left", tint: .systemBlue, title: "左侧布局", control: leftModeControl),
            lLarge,
            lTop,
            lBot,
            makeHairline(),
            makeSegmentedRow(icon: "sidebar.right", tint: .systemOrange, title: "右侧布局", control: rightModeControl),
            rLarge,
            rTop,
            rBot
        ])
        widgetsSectionStack.axis = .vertical
        widgetsSectionStack.spacing = 8
        widgetsSectionStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        widgetsSectionStack.addArrangedSubview(makeSectionHeader("小组件自定义"))
        widgetsSectionStack.addArrangedSubview(widgetsCard)

        // MARK: Footer Hint + Secondary Action
        statusLabel.text = projectionStatus
        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.numberOfLines = 0

        var stopStyle = UIButton.Configuration.plain()
        stopStyle.title = closeButtonTitle
        stopStyle.image = UIImage(systemName: "arrow.uturn.backward")
        stopStyle.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        stopStyle.imagePadding = 8
        stopStyle.cornerStyle = .capsule
        stopStyle.baseForegroundColor = .label
        stopStyle.background.visualEffect = UIBlurEffect(style: .systemChromeMaterial)
        stopStyle.background.strokeColor = UIColor.separator.withAlphaComponent(0.45)
        stopStyle.background.strokeWidth = 0.5
        stopStyle.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.preferredFont(forTextStyle: .headline)
            return out
        }
        stopButton.configuration = stopStyle
        stopButton.layer.shadowColor = UIColor.black.cgColor
        stopButton.layer.shadowOpacity = 0.28
        stopButton.layer.shadowRadius = 14
        stopButton.layer.shadowOffset = CGSize(width: 0, height: 6)
        stopButton.addTarget(self, action: #selector(stopProjection), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [
            headerRow,
            previewCard,
            navigationButton,
            displaySection,
            makeNavSection(),
            trackSettings,
            widgetsSectionStack,
            statusLabel
        ])
        stack.axis = .vertical
        stack.spacing = 16
        stack.setCustomSpacing(12, after: headerRow)
        stack.setCustomSpacing(14, after: previewCard)
        stack.setCustomSpacing(10, after: widgetsSectionStack)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = true
        scroll.contentInset.bottom = 76
        scroll.verticalScrollIndicatorInsets.bottom = 76
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)

        // Pure floating capsule button directly over the scroll view (no outer bar frame)
        stopButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stopButton)

        let preferredWidth = stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        preferredWidth.priority = UILayoutPriority(999)
        let stopPreferredWidth = stopButton.widthAnchor.constraint(equalTo: view.safeAreaLayoutGuide.widthAnchor, constant: -32)
        stopPreferredWidth.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            stack.centerXAnchor.constraint(equalTo: scroll.contentLayoutGuide.centerXAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(lessThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
            preferredWidth,
            navigationButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 50),

            stopButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stopButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),
            stopButton.widthAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.widthAnchor, constant: -32),
            stopButton.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
            stopPreferredWidth,
            stopButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 50)
        ])

        refreshDialFontControl()
        refreshWidgetControls()
        updateDynamicSectionsVisibility()
        applyChromeTheme()
    }

    private func configurePopupButton(_ button: UIButton) {
        var config = UIButton.Configuration.plain()
        config.baseForegroundColor = .secondaryLabel
        config.image = UIImage(systemName: "chevron.up.chevron.down")
        config.imagePlacement = .trailing
        config.imagePadding = 5
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 8, bottom: 10, trailing: 0)
        config.titleLineBreakMode = .byTruncatingTail
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.preferredFont(forTextStyle: .subheadline)
            return out
        }
        button.configuration = config
        button.showsMenuAsPrimaryAction = true
        button.contentHorizontalAlignment = .trailing
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    private func makeSectionHeader(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .footnote)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        sectionLabels.append(label)
        return label
    }

    private func makeSection(title: String, card: UIView) -> UIStackView {
        let section = UIStackView(arrangedSubviews: [makeSectionHeader(title), card])
        section.axis = .vertical
        section.spacing = 8
        return section
    }

    private func makeGroupedCard(rows: [UIView]) -> UIView {
        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 16
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true

        let inner = UIStackView(arrangedSubviews: rows)
        inner.axis = .vertical
        inner.spacing = 0
        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            inner.topAnchor.constraint(equalTo: card.topAnchor),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])
        return card
    }

    private func makeSwitchRow(icon: String, tint: UIColor, title: String, toggle: UISwitch) -> UIView {
        let row = UIView()
        let badge = makeIconBadge(symbol: icon, tint: tint)
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .body)
        label.textColor = .label
        label.adjustsFontForContentSizeCategory = true
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        let stack = UIStackView(arrangedSubviews: [badge, label, toggle])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: row.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -9),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 48)
        ])
        return row
    }

    private func makeActionButtonRow(button: UIButton) -> UIView {
        let container = UIView()
        button.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            button.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            button.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            button.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 40)
        ])
        return container
    }

    private func makeDualActionButtonRow(left: UIButton, right: UIButton) -> UIView {
        let container = UIView()
        let pair = UIStackView(arrangedSubviews: [left, right])
        pair.axis = .horizontal
        pair.distribution = .fillEqually
        pair.spacing = 10
        pair.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(pair)
        NSLayoutConstraint.activate([
            pair.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            pair.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            pair.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            pair.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
            pair.heightAnchor.constraint(greaterThanOrEqualToConstant: 40)
        ])
        return container
    }

    @objc private func trackPerformanceModeChanged() {
        resetTrackStreams()
        trackConfig.performanceMode = trackEffectsToggle.isOn
        trackConfig.save()
        lastRenderKey = nil
        renderFrame()
    }

    @objc private func trackBootPreviewTapped() {
        let modeForLog = trackConfig.bootMode == .off ? TrackBootMode.lights.title : trackConfig.bootMode.title
        trackRenderer.triggerBootAnimation(mode: trackConfig.bootMode, currentSpeedKmh: 0, forceFull: true)
        onLog("[F1] 手动预览开机动画：\(modeForLog)")
        lastRenderKey = nil
        renderFrame()
    }

    @objc private func trackPresetChanged() {
        guard let preset = TrackV4Preset(rawValue: trackPresetControl.selectedSegmentIndex) else { return }
        trackConfig.apply(preset)
        trackConfig.save()
        refreshTrackSettings()
        lastRenderKey = nil
        renderFrame()
    }

    @objc private func trackLyricsChanged() {
        trackConfig.showMusicLyrics = trackLyricsToggle.isOn
        trackConfig.save()
        lastRenderKey = nil
        renderFrame()
    }

    @objc private func trackResetRecordsTapped() {
        peakG = 0
        accel50.reset()
        trackAnimator.resetRecords()
        onLog("[赛道] 已清零本趟 0-50 计时成绩与峰值 G 值")
        lastRenderKey = nil
        renderFrame()
    }

    private func refreshTrackSettings() {
        trackEffectsToggle.isOn = trackConfig.performanceMode
        trackLyricsToggle.isOn = trackConfig.showMusicLyrics
        trackPresetControl.selectedSegmentIndex = trackConfig.matchingPreset?.rawValue ?? UISegmentedControl.noSegment

        trackBootModeButton.configuration?.title = trackConfig.bootMode.title
        trackBootModeButton.menu = UIMenu(children: TrackBootMode.allCases.map { mode in
            UIAction(title: mode.title, state: mode == trackConfig.bootMode ? .on : .off) { [weak self] _ in
                guard let self else { return }
                self.trackConfig.bootMode = mode
                self.trackConfig.save()
                self.refreshTrackSettings()
                if mode != .off {
                    self.trackRenderer.triggerBootAnimation(mode: mode, currentSpeedKmh: 0, forceFull: true)
                } else {
                    self.trackRenderer.stopBootAnimation()
                }
                self.lastRenderKey = nil
                self.renderFrame()
            }
        })

        trackRightModeButton.configuration?.title = trackConfig.rightCardMode.title
        trackRightModeButton.menu = UIMenu(children: TrackRightCardMode.allCases.map { mode in
            UIAction(title: mode.title, state: mode == trackConfig.rightCardMode ? .on : .off) { [weak self] _ in
                guard let self else { return }
                self.trackConfig.rightCardMode = mode
                self.trackConfig.save()
                self.refreshTrackSettings()
                self.lastRenderKey = nil
                self.renderFrame()
            }
        })

        for idx in 0..<3 {
            let current = trackConfig.leftSlots[idx]
            let button = trackLeftSlotButtons[idx]
            button.configuration?.title = current.title
            button.menu = UIMenu(children: TrackMetricSlot.leftCases.map { slot in
                UIAction(title: slot.title, state: slot == current ? .on : .off) { [weak self] _ in
                    guard let self else { return }
                    self.trackConfig.leftSlots[idx] = slot
                    self.trackConfig.save()
                    self.refreshTrackSettings()
                    self.lastRenderKey = nil
                    self.renderFrame()
                }
            })
        }

        for idx in 0..<4 {
            let current = trackConfig.bottomSlots[idx]
            let button = trackBottomSlotButtons[idx]
            button.configuration?.title = current.title
            button.menu = UIMenu(children: TrackMetricSlot.bottomCases.map { slot in
                UIAction(title: slot.title, state: slot == current ? .on : .off) { [weak self] _ in
                    guard let self else { return }
                    self.trackConfig.bottomSlots[idx] = slot
                    self.trackConfig.save()
                    self.refreshTrackSettings()
                    self.lastRenderKey = nil
                    self.renderFrame()
                }
            })
        }

        trackLimitButton.configuration?.title = "\(trackConfig.overspeedThreshold) km/h"
        trackLimitButton.menu = UIMenu(children: TrackV4Config.overspeedOptions.map { speed in
            UIAction(title: "\(speed) km/h", state: speed == trackConfig.overspeedThreshold ? .on : .off) { [weak self] _ in
                guard let self else { return }
                self.trackConfig.overspeedThreshold = speed
                self.trackConfig.save()
                self.refreshTrackSettings()
                self.lastRenderKey = nil
                self.renderFrame()
            }
        })
    }

    @objc private func speedCap25Changed() {
        speedCap25Enabled = speedCap25Switch.isOn
        UserDefaults.standard.set(speedCap25Enabled, forKey: Self.speedCap25StorageKey)
        lastRenderKey = nil
        renderFrame()
    }

    private func makeHairline() -> UIView {
        let container = UIView()
        let line = UIView()
        line.backgroundColor = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            line.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            line.topAnchor.constraint(equalTo: container.topAnchor),
            line.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            line.heightAnchor.constraint(equalToConstant: 0.5)
        ])
        return container
    }

    private func makeIconBadge(symbol: String, tint: UIColor) -> UIView {
        let badge = UIView()
        badge.backgroundColor = tint
        badge.layer.cornerRadius = 7
        badge.layer.cornerCurve = .continuous
        badge.translatesAutoresizingMaskIntoConstraints = false
        let iv = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)))
        iv.tintColor = .white
        iv.contentMode = .scaleAspectFit
        iv.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(iv)
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: 28),
            badge.heightAnchor.constraint(equalToConstant: 28),
            iv.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            iv.centerYAnchor.constraint(equalTo: badge.centerYAnchor)
        ])
        return badge
    }

    private func makeSegmentedRow(icon: String, tint: UIColor, title: String, control: UISegmentedControl) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label

        let top = UIStackView(arrangedSubviews: [makeIconBadge(symbol: icon, tint: tint), label, UIView()])
        top.axis = .horizontal
        top.alignment = .center
        top.spacing = 10

        let stack = UIStackView(arrangedSubviews: [top, control])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        let container = UIView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12)
        ])
        return container
    }

    private func makePopupRow(icon: String, tint: UIColor, title: String, button: UIButton) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [makeIconBadge(symbol: icon, tint: tint), label, button])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false

        let container = UIView()
        container.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            row.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
            row.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
            container.heightAnchor.constraint(greaterThanOrEqualToConstant: 48)
        ])
        return container
    }

    private func buildPopupMenu(items: [String], selectedIndex: Int?, onSelect: @escaping (Int) -> Void) -> UIMenu {
        let actions = items.enumerated().map { idx, title in
            UIAction(title: title, state: selectedIndex == idx ? .on : .off) { _ in
                onSelect(idx)
            }
        }
        return UIMenu(children: actions)
    }

    private func refreshDialFontControl() {
        let items = DashboardDialFont.allCases.map(\.title)
        dialFontButton.configuration?.title = dialFont.title
        dialFontButton.menu = buildPopupMenu(items: items, selectedIndex: dialFont.rawValue) { [weak self] idx in
            guard let next = DashboardDialFont(rawValue: idx) else { return }
            self?.setDialFont(next, persist: true)
        }
    }

    private func refreshWidgetControls() {
        let cfg = sideWidgetsConfig
        let matchedPreset = DashboardWidgetPreset.allCases.first { $0.config == cfg }
        presetButton.configuration?.title = matchedPreset?.title ?? "自定义"
        presetButton.menu = buildPopupMenu(
            items: DashboardWidgetPreset.allCases.map(\.title),
            selectedIndex: matchedPreset?.rawValue
        ) { [weak self] idx in
            guard let preset = DashboardWidgetPreset(rawValue: idx) else { return }
            self?.setSideWidgetsConfig(preset.config, persist: true)
        }

        leftModeControl.selectedSegmentIndex = cfg.leftMode.rawValue
        rightModeControl.selectedSegmentIndex = cfg.rightMode.rawValue

        let largeCases = DashboardLargeWidget.allCases
        let largeTitles = largeCases.map(\.title)
        let smallCases = DashboardSmallWidget.allCases
        let smallTitles = smallCases.map(\.title)

        leftLargeButton.configuration?.title = cfg.leftLarge.title
        leftLargeButton.menu = buildPopupMenu(items: largeTitles, selectedIndex: largeCases.firstIndex(of: cfg.leftLarge)) { [weak self] idx in
            guard let self, largeCases.indices.contains(idx) else { return }
            var next = self.sideWidgetsConfig
            next.leftLarge = largeCases[idx]
            next.autoSwitchRightBottomToBMS = false
            self.setSideWidgetsConfig(next, persist: true)
        }

        leftTopButton.configuration?.title = cfg.leftTop.title
        leftTopButton.menu = buildPopupMenu(items: smallTitles, selectedIndex: smallCases.firstIndex(of: cfg.leftTop)) { [weak self] idx in
            guard let self, smallCases.indices.contains(idx) else { return }
            var next = self.sideWidgetsConfig
            next.leftTop = smallCases[idx]
            next.autoSwitchRightBottomToBMS = false
            self.setSideWidgetsConfig(next, persist: true)
        }

        leftBottomButton.configuration?.title = cfg.leftBottom.title
        leftBottomButton.menu = buildPopupMenu(items: smallTitles, selectedIndex: smallCases.firstIndex(of: cfg.leftBottom)) { [weak self] idx in
            guard let self, smallCases.indices.contains(idx) else { return }
            var next = self.sideWidgetsConfig
            next.leftBottom = smallCases[idx]
            next.autoSwitchRightBottomToBMS = false
            self.setSideWidgetsConfig(next, persist: true)
        }

        rightLargeButton.configuration?.title = cfg.rightLarge.title
        rightLargeButton.menu = buildPopupMenu(items: largeTitles, selectedIndex: largeCases.firstIndex(of: cfg.rightLarge)) { [weak self] idx in
            guard let self, largeCases.indices.contains(idx) else { return }
            var next = self.sideWidgetsConfig
            next.rightLarge = largeCases[idx]
            next.autoSwitchRightBottomToBMS = false
            self.setSideWidgetsConfig(next, persist: true)
        }

        rightTopButton.configuration?.title = cfg.rightTop.title
        rightTopButton.menu = buildPopupMenu(items: smallTitles, selectedIndex: smallCases.firstIndex(of: cfg.rightTop)) { [weak self] idx in
            guard let self, smallCases.indices.contains(idx) else { return }
            var next = self.sideWidgetsConfig
            next.rightTop = smallCases[idx]
            next.autoSwitchRightBottomToBMS = false
            self.setSideWidgetsConfig(next, persist: true)
        }

        rightBottomButton.configuration?.title = cfg.rightBottom.title
        rightBottomButton.menu = buildPopupMenu(items: smallTitles, selectedIndex: smallCases.firstIndex(of: cfg.rightBottom)) { [weak self] idx in
            guard let self, smallCases.indices.contains(idx) else { return }
            var next = self.sideWidgetsConfig
            next.rightBottom = smallCases[idx]
            next.autoSwitchRightBottomToBMS = false
            self.setSideWidgetsConfig(next, persist: true)
        }

        leftLargeRow?.isHidden = cfg.leftMode != .single
        leftTopRow?.isHidden = cfg.leftMode != .split
        leftBottomRow?.isHidden = cfg.leftMode != .split
        rightLargeRow?.isHidden = cfg.rightMode != .single
        rightTopRow?.isHidden = cfg.rightMode != .split
        rightBottomRow?.isHidden = cfg.rightMode != .split
    }

    private func makeNavSection() -> UIView {
        [navMapButton, navPresetButton, navSlotAButton, navSlotBButton, navLimitButton].forEach(configurePopupButton)
        let card = makeGroupedCard(rows: [
            makePopupRow(icon: "map.fill", tint: .systemBlue, title: "导航底图", button: navMapButton),
            makeHairline(),
            makePopupRow(icon: "rectangle.3.group", tint: .systemIndigo, title: "组件预设", button: navPresetButton),
            makeHairline(),
            makePopupRow(icon: "sidebar.left", tint: .systemTeal, title: "左栏 A", button: navSlotAButton),
            makeHairline(),
            makePopupRow(icon: "sidebar.right", tint: .systemTeal, title: "右栏 B", button: navSlotBButton),
            makeHairline(),
            makePopupRow(icon: "speedometer", tint: .systemRed, title: "超速阈值", button: navLimitButton)
        ])
        let section = makeSection(title: "领航 · 4.3 寸仅显示 A 摘要", card: card)
        navSection = section
        return section
    }

    private func refreshNavSettings() {
        let modes = NavMapBackgroundMode.allCases
        let presets = NavWidgetPreset.allCases
        let kinds = NavWidgetKind.allCases
        navMapButton.configuration?.title = navConfig.mapBgMode.title
        navMapButton.menu = buildPopupMenu(items: modes.map(\.title), selectedIndex: modes.firstIndex(of: navConfig.mapBgMode)) { [weak self] i in
            self?.navConfig.mapBgMode = modes[i]
            self?.saveNavSettings()
        }
        navPresetButton.configuration?.title = navConfig.preset?.rawValue ?? "自定义"
        navPresetButton.menu = buildPopupMenu(items: presets.map(\.rawValue), selectedIndex: presets.firstIndex { $0 == navConfig.preset }) { [weak self] i in
            guard let self else { return }
            (self.navConfig.slotA, self.navConfig.slotB) = presets[i].slots
            self.saveNavSettings()
        }
        for (button, isA) in [(navSlotAButton, true), (navSlotBButton, false)] {
            let slot = isA ? navConfig.slotA : navConfig.slotB
            button.configuration?.title = slot.title
            button.menu = buildPopupMenu(items: kinds.map(\.title), selectedIndex: kinds.firstIndex(of: slot)) { [weak self] i in
                self?.navConfig.select(kinds[i], forA: isA)
                self?.saveNavSettings()
            }
        }
        let options = TrackV4Config.overspeedOptions
        navLimitButton.configuration?.title = "\(trackConfig.overspeedThreshold) km/h"
        navLimitButton.menu = buildPopupMenu(items: options.map { "\($0) km/h" }, selectedIndex: options.firstIndex(of: trackConfig.overspeedThreshold)) { [weak self] i in
            guard let self else { return }
            self.trackConfig.overspeedThreshold = options[i]
            self.trackConfig.save()
            self.refreshTrackSettings()
            self.refreshNavSettings()
        }
    }

    private func saveNavSettings() {
        navConfig.save()
        refreshNavSettings()
        lastRenderKey = nil
        renderFrame()
    }


    private func updateDynamicSectionsVisibility() {
        let isMPower = style == .mPower
        dialFontRow?.isHidden = !isMPower
        dialFontHairline?.isHidden = !isMPower
        widgetsSectionStack.isHidden = !isMPower
        trackSection?.isHidden = style != .track
        navSection?.isHidden = style != .navFirst
        if style == .navFirst { refreshNavSettings() }
    }
}
