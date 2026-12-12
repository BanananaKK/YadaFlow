import CoreGraphics
import CoreLocation
import Foundation
import Security

struct AmapRidePlace {
    let name: String
    let address: String
    let coordinate: AmapRideCoordinate
}

struct AmapRideSecondaryTurn: Equatable {
    let symbol: String
    let distance: String
}

struct AmapRideMapSnapshot: Equatable {
    let passedPoints: [CGPoint]
    let upcomingPoints: [CGPoint]
    let nextTurnPoint: CGPoint?
    let routeHeadingDegrees: Double
    let secondaryTurn: AmapRideSecondaryTurn?
    let remainingMeters: Double
    let totalMeters: Double
}

struct AmapRideCue: Equatable {
    let symbol: String
    let title: String
    let distance: String
    let detail: String

    static let idle = Self(symbol: "location", title: "未开始导航", distance: "", detail: "在手机上选目的地")
    static let planning = Self(symbol: "arrow.clockwise", title: "正在规划", distance: "", detail: "电动自行车路线")
    static let locating = Self(symbol: "location.slash", title: "等待定位", distance: "", detail: "定位恢复后继续")
    static let offRoute = Self(symbol: "arrow.clockwise", title: "正在重新规划", distance: "", detail: "已偏离路线")
    static let retry = Self(symbol: "exclamationmark.circle", title: "路线待恢复", distance: "", detail: "检查蜂窝数据")
}

struct AmapRideCoordinate {
    let longitude: Double
    let latitude: Double

    init(longitude: Double, latitude: Double) {
        self.longitude = longitude
        self.latitude = latitude
    }

    init?(_ text: String?) {
        let parts = text?.split(separator: ",") ?? []
        guard parts.count == 2,
              let longitude = Double(parts[0]), let latitude = Double(parts[1]),
              (-180...180).contains(longitude), (-90...90).contains(latitude) else { return nil }
        self.longitude = longitude
        self.latitude = latitude
    }

    init(gps: CLLocationCoordinate2D) {
        let lng = gps.longitude
        let lat = gps.latitude
        // Core Location uses WGS-84; the mainland Amap Web API uses GCJ-02.
        guard (72.004...137.8347).contains(lng), (0.8293...55.8271).contains(lat) else {
            longitude = lng
            latitude = lat
            return
        }
        let x = lng - 105
        let y = lat - 35
        let wave = (20 * sin(6 * x * .pi) + 20 * sin(2 * x * .pi)) * 2 / 3
        var dLat = -100 + 2 * x + 3 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x)) + wave
        dLat += (20 * sin(y * .pi) + 40 * sin(y * .pi / 3)) * 2 / 3
        dLat += (160 * sin(y * .pi / 12) + 320 * sin(y * .pi / 30)) * 2 / 3
        var dLng = 300 + x + 2 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x)) + wave
        dLng += (20 * sin(x * .pi) + 40 * sin(x * .pi / 3)) * 2 / 3
        dLng += (150 * sin(x * .pi / 12) + 300 * sin(x * .pi / 30)) * 2 / 3
        let radians = lat * .pi / 180
        let e = 0.006693421622965943
        let a = 6_378_245.0
        let s = sin(radians)
        let f = 1 - e * s * s
        latitude = lat + dLat * 180 / (a * (1 - e) / (f * sqrt(f)) * .pi)
        longitude = lng + dLng * 180 / (a / sqrt(f) * cos(radians) * .pi)
    }

    var query: String {
        String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), longitude, latitude)
    }

    func offset(from origin: Self) -> (x: Double, y: Double) {
        let metersPerDegree = 111_195.0
        return ((longitude - origin.longitude) * metersPerDegree * cos(origin.latitude * .pi / 180),
                (latitude - origin.latitude) * metersPerDegree)
    }
}

enum AmapRideError: LocalizedError {
    case storage
    case response
    case noRoute
    case service(String)

    var errorDescription: String? {
        switch self {
        case .storage: return "无法访问本机钥匙串。请解锁 iPhone 后重试。"
        case .response: return "高德服务响应异常，请重试。"
        case .noRoute: return "高德没有返回可用的电动自行车路线。"
        case .service(let code):
            if ["10001", "10002", "10009", "10013"].contains(code) {
                return "高德 Key 无效或未开通所需服务。请核对 Web 服务 Key（\(code)）。"
            }
            return "高德服务暂不可用（\(code)）。"
        }
    }
}

enum AmapRideKey {
    private static let query: [String: String] = [
        kSecClass as String: kSecClassGenericPassword as String,
        kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "YadaFlow") + ".amap",
        kSecAttrAccount as String: "web-service"
    ]

    static func load() throws -> String? {
        var item: [String: Any] = query
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else { throw AmapRideError.storage }
        return key
    }

    static func save(_ key: String) throws {
        let data = Data(key.utf8)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item: [String: Any] = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw AmapRideError.storage }
    }
}

struct AmapRideService {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.allowsCellularAccess = true
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 18
        return URLSession(configuration: config)
    }()

    let key: String

    func search(_ keyword: String, near origin: AmapRideCoordinate) async throws -> [AmapRidePlace] {
        let common = ["keywords": keyword, "page_size": "6"]
        let local = try await request("place/around", common.merging([
            "location": origin.query, "radius": "30000", "sortrule": "weight"
        ]) { first, _ in first })
        let places = Self.places(in: local)
        if !places.isEmpty { return places }
        return Self.places(in: try await request("place/text", common))
    }

    func route(from origin: AmapRideCoordinate, to place: AmapRidePlace) async throws -> AmapRideRoute {
        let result = try await request("direction/electrobike", [
            "origin": origin.query, "destination": place.coordinate.query, "show_fields": "navi,polyline"
        ])
        let route = result["route"] as? [String: Any]
        let paths = route?["paths"] as? [[String: Any]]
        guard let steps = paths?.first?["steps"] as? [[String: Any]],
              let route = AmapRideRoute(steps: steps) else { throw AmapRideError.noRoute }
        return route
    }

    private static func places(in result: [String: Any]) -> [AmapRidePlace] {
        (result["pois"] as? [[String: Any]] ?? []).compactMap { entry in
            guard let name = entry["name"] as? String, !name.isEmpty,
                  let coordinate = AmapRideCoordinate(entry["location"] as? String) else { return nil }
            let address = ["cityname", "adname", "address"].compactMap { entry[$0] as? String }
                .filter { !$0.isEmpty }.joined(separator: " ")
            return AmapRidePlace(name: name, address: address, coordinate: coordinate)
        }
    }

    private func request(_ path: String, _ arguments: [String: String]) async throws -> [String: Any] {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "restapi.amap.com"
        components.path = "/v5/" + path
        components.queryItems = arguments.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "key", value: key)]
        guard let url = components.url else { throw AmapRideError.response }
        let (data, response) = try await Self.session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw AmapRideError.response
        }
        guard json["status"] as? String == "1" else {
            throw AmapRideError.service(json["infocode"] as? String ?? "未知错误")
        }
        return json
    }
}

struct AmapRideRoute {
    private struct Segment {
        let origin: AmapRideCoordinate
        let x: Double
        let y: Double
        let start: Double
        let length: Double
    }

    private struct Turn {
        let at: Double
        let symbol: String
        let label: String
        let road: String
    }

    private var segments: [Segment] = []
    private var turns: [Turn] = []
    private(set) var length = 0.0

    init?(steps: [[String: Any]]) {
        for step in steps {
            let points = (step["polyline"] as? String ?? "").split(separator: ";")
                .compactMap { AmapRideCoordinate(String($0)) }
            let stepStart = length
            for (origin, end) in zip(points, points.dropFirst()) {
                let (x, y) = end.offset(from: origin)
                let distance = hypot(x, y)
                guard distance >= 0.5 else { continue }
                segments.append(Segment(origin: origin, x: x, y: y, start: length, length: distance))
                length += distance
            }
            guard length > stepStart else { continue }
            let navigation = step["navi"] as? [String: Any]
            let action = navigation?["action"] as? String ?? step["action"] as? String ?? ""
            let assistant = navigation?["assistant_action"] as? String ?? step["assistant_action"] as? String ?? ""
            let instruction = step["instruction"] as? String ?? ""
            let direction = action.isEmpty || action == "无"
                ? assistant + instruction : action + assistant
            if let (symbol, label) = Self.turnDirection(direction) {
                let road = step["road_name"] as? String ?? step["road"] as? String ?? ""
                turns.append(Turn(at: length, symbol: symbol, label: label, road: road))
            }
        }
        guard !segments.isEmpty else { return nil }
        turns.removeAll { length - $0.at < 8 }
        turns.append(Turn(at: length, symbol: "flag.checkered", label: "目的地", road: ""))
    }

    func nearest(to point: AmapRideCoordinate, progress: Double) -> (progress: Double, separation: Double)? {
        var best: (progress: Double, separation: Double)?
        // A bounded forward search keeps a crossing or parallel road from jumping to a later leg.
        for segment in segments where segment.start + segment.length >= progress - 35 && segment.start <= progress + 120 {
            let (x, y) = point.offset(from: segment.origin)
            let fraction = min(1, max(0, (x * segment.x + y * segment.y) / (segment.length * segment.length)))
            let projection = segment.start + fraction * segment.length
            guard projection >= progress - 35, projection <= progress + 120 else { continue }
            let separation = hypot(x - fraction * segment.x, y - fraction * segment.y)
            if best.map({ separation < $0.separation - 1 }) ?? true {
                best = (projection, separation)
            }
        }
        return best
    }

    func cue(at progress: Double, destination: String) -> AmapRideCue {
        guard let turn = turns.first(where: { $0.at + 6 >= progress }) ?? turns.last else { return .idle }
        let distance = max(0, turn.at - progress)
        let text = Self.formatDistance(distance)
        let straightToDestination = turn.symbol == "flag.checkered" && distance > 85
        return AmapRideCue(symbol: straightToDestination ? "arrow.up" : turn.symbol,
                           title: straightToDestination ? "直行" : turn.label, distance: text,
                           detail: turn.road.isEmpty ? destination : turn.road)
    }

    func snapshot(at progress: Double, range: Double = 250) -> AmapRideMapSnapshot? {
        guard let originInfo = pointAndHeading(at: progress) else { return nil }
        let rider = originInfo.point

        var passed: [CGPoint] = []
        var upcoming: [CGPoint] = [CGPoint.zero]

        func appendPoint(_ pt: CGPoint, to array: inout [CGPoint]) {
            if let last = array.last, hypot(pt.x - last.x, pt.y - last.y) < 2.5 { return }
            array.append(pt)
        }

        for segment in segments {
            let segEnd = segment.start + segment.length
            guard segEnd >= progress - range && segment.start <= progress + range else { continue }
            let startOffset = segment.origin.offset(from: rider)
            let p0 = CGPoint(x: startOffset.x, y: startOffset.y)
            let p1 = CGPoint(x: startOffset.x + segment.x, y: startOffset.y + segment.y)

            if segEnd <= progress {
                appendPoint(p0, to: &passed)
                appendPoint(p1, to: &passed)
            } else if segment.start >= progress {
                appendPoint(p0, to: &upcoming)
                appendPoint(p1, to: &upcoming)
            } else {
                appendPoint(p0, to: &passed)
                appendPoint(.zero, to: &passed)
                appendPoint(p1, to: &upcoming)
            }
        }
        if !passed.isEmpty, let last = passed.last, hypot(last.x, last.y) >= 0.5 {
            passed.append(.zero)
        }

        var nextTurnPoint: CGPoint?
        var secondaryTurn: AmapRideSecondaryTurn?
        if let idx = turns.firstIndex(where: { $0.at + 6 >= progress }) {
            let currentTurn = turns[idx]
            let distToCurrent = max(0, currentTurn.at - progress)
            if distToCurrent <= range, let turnInfo = pointAndHeading(at: currentTurn.at) {
                let off = turnInfo.point.offset(from: rider)
                nextTurnPoint = CGPoint(x: off.x, y: off.y)
            }
            if idx + 1 < turns.count, distToCurrent < 300 {
                let nextTurn = turns[idx + 1]
                let gap = max(0, nextTurn.at - currentTurn.at)
                secondaryTurn = AmapRideSecondaryTurn(
                    symbol: nextTurn.symbol,
                    distance: Self.formatCompactDistance(gap)
                )
            }
        }

        return AmapRideMapSnapshot(
            passedPoints: passed,
            upcomingPoints: upcoming,
            nextTurnPoint: nextTurnPoint,
            routeHeadingDegrees: originInfo.headingDegrees,
            secondaryTurn: secondaryTurn,
            remainingMeters: max(0, length - progress),
            totalMeters: max(1, length)
        )
    }

    private func pointAndHeading(at target: Double) -> (point: AmapRideCoordinate, headingDegrees: Double)? {
        guard !segments.isEmpty else { return nil }
        let clamped = min(max(0, target), length)
        let segment = segments.first(where: { clamped <= $0.start + $0.length }) ?? segments[segments.count - 1]
        let frac = segment.length > 0 ? min(1, max(0, (clamped - segment.start) / segment.length)) : 0
        let metersPerDegree = 111_195.0
        let cosLat = max(0.01, cos(segment.origin.latitude * .pi / 180))
        let lat = segment.origin.latitude + (segment.y * frac) / metersPerDegree
        let lng = segment.origin.longitude + (segment.x * frac) / (metersPerDegree * cosLat)
        var heading = atan2(segment.x, segment.y) * 180 / .pi
        if heading < 0 { heading += 360 }
        return (AmapRideCoordinate(longitude: lng, latitude: lat), heading)
    }

    private static func formatDistance(_ distance: Double) -> String {
        distance >= 1_000
            ? String(format: "%.1f km", distance / 1_000)
            : "\(max(0, Int((distance / 5).rounded()) * 5)) m"
    }

    private static func formatCompactDistance(_ distance: Double) -> String {
        distance >= 1_000
            ? String(format: "%.1fkm", distance / 1_000)
            : "\(max(0, Int((distance / 5).rounded()) * 5))m"
    }

    private static func turnDirection(_ action: String) -> (String, String)? {
        if action.contains("掉头") || action.contains("调头") { return ("arrow.uturn.left", "掉头") }
        if action.contains("环岛") { return ("arrow.clockwise", "环岛") }
        if action.contains("左后") || action.contains("左转") { return ("arrow.turn.up.left", "左转") }
        if action.contains("右后") || action.contains("右转") { return ("arrow.turn.up.right", "右转") }
        if action.contains("靠左") || action.contains("左前方") || action == "向左" { return ("arrow.up.left", "靠左") }
        if action.contains("靠右") || action.contains("右前方") || action == "向右" { return ("arrow.up.right", "靠右") }
        if action.contains("过街") || action.contains("人行横道") { return ("figure.walk", "过街") }
        return nil
    }
}

@MainActor
final class AmapRideNavigation {
    private(set) var cue: AmapRideCue = .idle
    private(set) var destination: AmapRidePlace?
    var isFollowing: Bool { route != nil && !arrived }
    var mapSnapshot: AmapRideMapSnapshot? {
        guard let route, !arrived else { return nil }
        return route.snapshot(at: progress)
    }
    private var service: AmapRideService?
    private var route: AmapRideRoute?
    private var progress = 0.0
    private var offRouteSince: Date?
    private var lastPlan = Date.distantPast
    private var planTask: Task<Void, Never>?
    private var arrived = false

    func start(_ place: AmapRidePlace, from fix: CLLocation, service: AmapRideService) {
        stop()
        destination = place
        self.service = service
        plan(from: AmapRideCoordinate(gps: fix.coordinate), recalculate: false)
    }

    func stop() {
        planTask?.cancel()
        planTask = nil
        route = nil
        destination = nil
        service = nil
        progress = 0
        offRouteSince = nil
        arrived = false
        cue = .idle
    }

    func update(_ fix: CLLocation) {
        guard let destination, planTask == nil, !arrived, (0...40).contains(fix.horizontalAccuracy) else { return }
        let point = AmapRideCoordinate(gps: fix.coordinate)
        guard let route,
              let match = route.nearest(to: point, progress: progress),
              match.separation < max(32, fix.horizontalAccuracy + 12) else {
            if offRouteSince == nil { offRouteSince = fix.timestamp }
            if fix.timestamp.timeIntervalSince(offRouteSince ?? fix.timestamp) >= 4 {
                if Date().timeIntervalSince(lastPlan) >= 18 {
                    plan(from: point, recalculate: true)
                } else if route != nil {
                    cue = .offRoute
                }
            }
            return
        }
        offRouteSince = nil
        progress = max(progress, match.progress)
        let offset = point.offset(from: destination.coordinate)
        if route.length - progress <= 18, hypot(offset.x, offset.y) <= 35 {
            arrived = true
            cue = AmapRideCue(symbol: "flag.checkered", title: "已到达", distance: "", detail: destination.name)
        } else {
            cue = route.cue(at: progress, destination: destination.name)
        }
    }

    private func plan(from origin: AmapRideCoordinate, recalculate: Bool) {
        guard let service, let destination else { return }
        lastPlan = Date()
        cue = recalculate ? .offRoute : .planning
        planTask = Task { [weak self] in
            do {
                let route = try await service.route(from: origin, to: destination)
                guard !Task.isCancelled, let self else { return }
                self.route = route
                self.progress = 0
                self.offRouteSince = nil
                self.cue = route.cue(at: 0, destination: destination.name)
                self.planTask = nil
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.route = nil
                self.cue = AmapRideCue(symbol: AmapRideCue.retry.symbol, title: AmapRideCue.retry.title,
                                       distance: "", detail: (error as? AmapRideError)?.localizedDescription ?? AmapRideCue.retry.detail)
                self.planTask = nil
            }
        }
    }
}
