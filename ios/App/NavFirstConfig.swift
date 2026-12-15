import Foundation

enum NavMapBackgroundMode: String, Codable, CaseIterable {
    case appleSnapshot = "apple_snapshot"
    case nav3D = "nav_3d"
    case pureVector = "pure_vector"

    var title: String {
        switch self {
        case .appleSnapshot: return "Apple 地图（锁屏切 3D）"
        case .nav3D: return "3D 拟真（省电）"
        case .pureVector: return "纯矢量"
        }
    }
}

enum NavWidgetKind: String, Codable, CaseIterable {
    case bmsRange, bmsPower, bmsTemp, music, accel, trip, clock

    var title: String {
        switch self {
        case .bmsRange: return "续航与电耗"
        case .bmsPower: return "电压与功率"
        case .bmsTemp: return "温度与压差"
        case .music: return "Apple Music"
        case .accel: return "0–40 加速"
        case .trip: return "本次行程"
        case .clock: return "时钟与航向"
        }
    }
}

enum NavWidgetPreset: String, CaseIterable {
    case commute = "通勤全能", bmsPro = "改装 BMS", sport = "性能骑行", phoneOnly = "纯手机无 BMS"

    var slots: (NavWidgetKind, NavWidgetKind) {
        switch self {
        case .commute: return (.bmsRange, .music)
        case .bmsPro: return (.bmsPower, .bmsTemp)
        case .sport: return (.accel, .trip)
        case .phoneOnly: return (.trip, .music)
        }
    }
}

struct NavFirstConfig: Codable {
    var mapBgMode: NavMapBackgroundMode = .appleSnapshot
    var slotA: NavWidgetKind = .bmsRange
    var slotB: NavWidgetKind = .music

    var preset: NavWidgetPreset? {
        NavWidgetPreset.allCases.first { $0.slots == (slotA, slotB) }
    }

    mutating func select(_ value: NavWidgetKind, forA: Bool) {
        if forA {
            if slotB == value { slotB = slotA }
            slotA = value
        } else {
            if slotA == value { slotA = slotB }
            slotB = value
        }
    }

    static var saved: Self {
        guard let data = UserDefaults.standard.data(forKey: "navFirstConfig"),
              let config = try? JSONDecoder().decode(Self.self, from: data),
              config.slotA != config.slotB else { return Self() }
        return config
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "navFirstConfig")
    }
}

extension YadeaInstrumentProfile {
    var navID: String {
        switch self {
        case .fourThreeInch: return "4.3"
        case .fiveInch: return "5"
        case .sixInch: return "6"
        case .sevenInch: return "7"
        }
    }

    // The shared editor works in negotiated pixels. The 5" source adds 48 px on each side vertically.
    var navDefaultArea: YadeaDisplayArea {
        switch self {
        case .fourThreeInch, .fiveInch: return .init()
        case .sixInch: return .init(left: 12, right: 12, top: 8, bottom: 8)
        case .sevenInch: return .init(left: 16, right: 16, top: 12, bottom: 12)
        }
    }

    var navArea: YadeaDisplayArea {
        let key = "yadeaDisplayArea.\(rawValue)"
        guard UserDefaults.standard.array(forKey: key) != nil else { return navDefaultArea }
        return .saved(for: self)
    }
}

struct YadeaVehiclePresetBundle: Codable {
    struct Insets: Codable { let l, r, t, b: Int }
    let schema: String
    let name: String
    let profile: String
    let displayArea: Insets
    let speedCap25: Bool
    let speedLimit: Int
    let mapBgMode: NavMapBackgroundMode
    let slotA, slotB: NavWidgetKind

    init(_ model: YadeaInstrumentProfile, defaults: Bool = false) {
        schema = "yadaflow.vehicle-preset.v1"
        name = "雅迪 \(model.navID) 寸领航"
        profile = model.navID
        let area = defaults ? model.navDefaultArea : model.navArea
        let pad = model == .fiveInch ? 48 : 0
        displayArea = Insets(l: area.left, r: area.right, t: area.top + pad, b: area.bottom + pad)
        speedCap25 = defaults ? false : UserDefaults.standard.bool(forKey: "yadeaDashboardSpeedCap25")
        speedLimit = defaults ? 45 : TrackV4Config.saved.overspeedThreshold
        let config = defaults ? NavFirstConfig() : .saved
        mapBgMode = config.mapBgMode
        slotA = config.slotA
        slotB = config.slotB
    }

    enum Invalid: String, LocalizedError {
        case schema = "请选择 yadaflow.vehicle-preset.v1 格式的领航配置。"
        case area = "边距超出该仪表的可显示范围。"
        case settings = "请检查仪表尺寸、超速阈值（25–90）及两个不同的组件。"
        var errorDescription: String? { rawValue }
    }

    func validated() throws -> (YadeaInstrumentProfile, YadeaDisplayArea) {
        guard schema == "yadaflow.vehicle-preset.v1", !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Invalid.schema
        }
        guard let model = YadeaInstrumentProfile.allCases.first(where: { $0.navID == profile }),
              (25...90).contains(speedLimit), slotA != slotB else { throw Invalid.settings }
        let a = displayArea
        let pad = model == .fiveInch ? 48 : 0
        guard (0...model.width).contains(a.l), (0...model.width).contains(a.r),
              (pad...model.height + pad).contains(a.t), (pad...model.height + pad).contains(a.b),
              model.width - a.l - a.r >= 200, model.height + 2 * pad - a.t - a.b >= 140 else {
            throw Invalid.area
        }
        return (model, .init(left: a.l, right: a.r, top: a.t - pad, bottom: a.b - pad))
    }
}
