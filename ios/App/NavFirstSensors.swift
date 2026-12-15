import CoreLocation
import CoreMotion
import MapKit
import UIKit

/// Project gravity-free acceleration along the current GPS heading for the G display.
@MainActor
final class YadeaRideMotion {
    private let manager = CMMotionManager()
    private var lastSample: TimeInterval = 0
    private(set) var forwardG: Double?

    func start() {
        guard !manager.isDeviceMotionActive, manager.isDeviceMotionAvailable,
              CMMotionManager.availableAttitudeReferenceFrames().contains(.xTrueNorthZVertical) else { return }
        manager.deviceMotionUpdateInterval = 0.05
        manager.startDeviceMotionUpdates(using: .xTrueNorthZVertical)
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        lastSample = 0
        forwardG = nil
    }

    func update(gpsSpeedKmh: Double?, fix: CLLocation?, now: TimeInterval) {
        let dt = now - lastSample
        lastSample = now
        guard let gpsSpeedKmh, gpsSpeedKmh > 3, let fix,
              (0...360).contains(fix.course), abs(fix.timestamp.timeIntervalSinceNow) < 1.2,
              let motion = manager.deviceMotion, abs(motion.timestamp - now) < 0.3,
              motion.magneticField.accuracy != .uncalibrated, (0...0.25).contains(dt) else {
            forwardG = nil
            return
        }
        let a = motion.userAcceleration
        let r = motion.attitude.rotationMatrix
        let north = r.m11 * a.x + r.m21 * a.y + r.m31 * a.z
        let west = r.m12 * a.x + r.m22 * a.y + r.m32 * a.z
        let heading = fix.course * .pi / 180
        let g = north * cos(heading) - west * sin(heading)
        forwardG = (forwardG ?? 0) * 0.7 + max(-1, min(1, g)) * 0.3
    }
}

extension AmapRideCoordinate {
    // MapKit in Mainland China uses AutoNavi (GCJ-02) tiles, search, and directions,
    // matching AmapRideCoordinate (GCJ-02 inside Mainland China, WGS-84 outside).
    var mapCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

@MainActor
final class NavSnapshotCache {
    private struct Entry {
        let center: CLLocation
        let heading: Double
        let light: Bool
        let snapshot: MKMapSnapshotter.Snapshot
        let received: TimeInterval
    }

    private var cache: Entry?
    private var request: MKMapSnapshotter?
    private var retryAfter: TimeInterval = 0
    private var awaitingUnlockRefresh = false
    var isAwaitingUnlockRefresh: Bool { awaitingUnlockRefresh }

    func stop() {
        request?.cancel()
        request = nil
        cache = nil
        retryAfter = 0
        awaitingUnlockRefresh = false
    }

    private func startSnapshot(center: CLLocationCoordinate2D, location: CLLocation, heading: Double, light: Bool) {
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: center, latitudinalMeters: 1000, longitudinalMeters: 1000)
        options.size = CGSize(width: 1152, height: 1152)
        options.scale = 1
        options.traitCollection = UITraitCollection(userInterfaceStyle: light ? .light : .dark)
        let job = MKMapSnapshotter(options: options)
        request = job
        job.start(with: .main) { [weak self, weak job] snapshot, _ in
            guard let self, let job, self.request === job else { return }
            self.request = nil
            guard UIApplication.shared.applicationState == .active else { return }
            if let snapshot {
                self.cache = Entry(center: location, heading: heading, light: light, snapshot: snapshot,
                                   received: ProcessInfo.processInfo.systemUptime)
                self.awaitingUnlockRefresh = false
            } else {
                self.retryAfter = ProcessInfo.processInfo.systemUptime + 12
            }
        }
    }

    /// Returns true only when active in foreground AND a valid, non-stale snapshot is ready.
    /// While locked/backgrounded—and after unlock until the refreshed snapshot arrives—returns false
    /// so the renderer stays on 3D vector navigation without flickering.
    func prepareForegroundSnapshot(center: CLLocationCoordinate2D, heading: Double, light: Bool, now: TimeInterval) -> Bool {
        guard CLLocationCoordinate2DIsValid(center) else { stop(); return false }
        if UIApplication.shared.applicationState != .active {
            if let current = request {
                request = nil
                current.cancel()
            }
            awaitingUnlockRefresh = true
            return false
        }
        if let entry = cache, now < entry.received || now - entry.received >= 90 { cache = nil }
        let location = CLLocation(latitude: center.latitude, longitude: center.longitude)
        let distance = cache?.center.distance(from: location) ?? .infinity

        if request == nil, now >= retryAfter,
           awaitingUnlockRefresh || cache?.light != light || distance >= 100 {
            startSnapshot(center: center, location: location, heading: heading, light: light)
        }
        if awaitingUnlockRefresh { return false }
        guard let cache, cache.light == light else { return false }
        let snapshot = cache.snapshot
        let p = snapshot.point(for: center)
        var north = center
        north.latitude += 100 / 111195.0
        let scale = (p.y - snapshot.point(for: north).y) / 100
        guard scale.isFinite, scale > 0, p.x.isFinite, p.y.isFinite else { return false }
        let size = snapshot.image.size
        let margin = min(min(p.x, p.y), min(size.width - p.x, size.height - p.y))
        return margin >= 200 * scale
    }

    // Draw north-up in the same local metre coordinates as the route before their common rotation.
    func draw(center: CLLocationCoordinate2D, heading: Double, light: Bool, now: TimeInterval) -> Bool {
        guard prepareForegroundSnapshot(center: center, heading: heading, light: light, now: now),
              let cache, cache.light == light else { return false }
        let snapshot = cache.snapshot
        let p = snapshot.point(for: center)
        var north = center
        north.latitude += 100 / 111195.0
        let scale = (p.y - snapshot.point(for: north).y) / 100
        guard scale.isFinite, scale > 0, p.x.isFinite, p.y.isFinite else { return false }
        let size = snapshot.image.size
        snapshot.image.draw(in: CGRect(x: -p.x / scale, y: -p.y / scale,
                                       width: size.width / scale, height: size.height / scale))
        return true
    }
}

// MARK: - Optional offline street layer

/// A display-only north-up frame, centred on the SAME GCJ-02 anchor as the route.
/// Only the isolated phone example supplies a synthetic image. Projection has no source.
/// No keys, URLs, network requests, file cache, or additional location manager belong here.
@MainActor
protocol NavStreetMapSource: AnyObject {
    func frame(center: AmapRideCoordinate) async -> UIImage?
}

struct NavStaticMapPolicy {
    private var nextAllowed = -Double.infinity
    private var retryDelay: TimeInterval = 15

    // The route's local projection uses 111195 metres per degree. Match that radius
    // rather than mixing raw WGS-84 and GCJ-02 or applying the China offset twice.
    // Fixture contract: north up, 256 px Web Mercator tiles, zoom 17, scale 1.
    static func metersPerPixel(latitude: Double) -> Double {
        111195.0 * 360 * cos(latitude * .pi / 180) / (256 * 131072)
    }

    mutating func beginIfDue(now: TimeInterval, distance: Double, hasImage: Bool) -> Bool {
        guard now.isFinite, now >= nextAllowed, !hasImage || distance >= 55 else { return false }
        nextAllowed = now + 8
        return true
    }

    mutating func failed(now: TimeInterval) {
        nextAllowed = max(nextAllowed, now + retryDelay)
        retryDelay = min(120, retryDelay * 2)
    }

    mutating func succeeded() { retryDelay = 15 }
}

@MainActor
final class NavStaticMapCache {
    struct Pose {
        let rider: CGPoint
        let scale: CGFloat
        let overlay: CGRect
    }

    private struct VisibleFrame {
        let image: UIImage
        let center: AmapRideCoordinate
        let received: TimeInterval
    }

    var frameReady: (() -> Void)?
    private let source: NavStreetMapSource
    private let clock: () -> TimeInterval
    private var policy = NavStaticMapPolicy()
    private var visible: VisibleFrame?
    private var route: UUID?
    private var pending: Task<Void, Never>?
    private var started: TimeInterval = 0
    private var generation: UInt = 0

    init(source: NavStreetMapSource, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.source = source
        self.clock = clock
    }

    deinit { pending?.cancel() }

    private func cancel() {
        generation &+= 1
        pending?.cancel()
        pending = nil
    }

    func stop() {
        if pending != nil { cancel() }
        visible = nil
        route = nil
        // Rapid changes of route, display mode or GPS validity must not defeat throttling.
    }

    private func request(center: AmapRideCoordinate, now: TimeInterval) {
        generation &+= 1
        let token = generation
        started = now
        pending = Task { @MainActor [weak self, source] in
            guard !Task.isCancelled else { return }
            let image = await source.frame(center: center)
            guard let self, !Task.isCancelled, self.generation == token else { return }
            self.pending = nil
            let received = self.clock()
            guard received >= now, received - now < 6, let image,
                  image.size == CGSize(width: 400, height: 256), image.scale == 1,
                  image.imageOrientation == .up else {
                self.policy.failed(now: received)
                return
            }
            self.visible = VisibleFrame(image: image, center: center, received: received)
            self.policy.succeeded()
            self.frameReady?()
        }
    }

    /// Draw the complete source rectangle. No clipping, rotation, tint or labels over attribution.
    /// Failure, invalid anchors and out-of-frame motion leave the caller's vector renderer in charge.
    func draw(in area: CGRect, center: AmapRideCoordinate, routeID: UUID) -> Pose? {
        let now = clock()
        guard now.isFinite, (-85...85).contains(center.latitude), (-180...180).contains(center.longitude),
              area.width.isFinite, area.height.isFinite, area.width >= 200, area.height >= 128 else {
            stop()
            return nil
        }
        if route != routeID {
            stop()
            route = routeID
        }
        if pending != nil, now < started || now - started >= 6 {
            cancel()
            policy.failed(now: now)
        }
        if let old = visible, now < old.received || now - old.received >= 90 { visible = nil }
        let delta = visible.map { center.offset(from: $0.center) } ?? (x: 0, y: 0)
        let pixels = min(area.width / 400, area.height / 256)
        let rect = CGRect(x: area.midX - pixels * 200, y: area.midY - pixels * 128,
                          width: pixels * 400, height: pixels * 256)
        let latitude = visible?.center.latitude ?? center.latitude
        let scale = pixels / CGFloat(NavStaticMapPolicy.metersPerPixel(latitude: latitude))
        let rider = CGPoint(x: rect.midX + CGFloat(delta.x) * scale, y: rect.midY - CGFloat(delta.y) * scale)
        let overlay = CGRect(x: rect.minX + pixels * 6, y: rect.minY + pixels * 6,
                             width: pixels * 388, height: pixels * 210)
        let inside = overlay.insetBy(dx: 24, dy: 24).contains(rider)
        if pending == nil, policy.beginIfDue(now: now, distance: hypot(delta.x, delta.y),
                                             hasImage: visible != nil && inside) {
            request(center: center, now: now)
        }
        guard let visible, inside else { return nil }
        visible.image.draw(in: rect)
        return Pose(rider: rider, scale: scale, overlay: overlay)
    }
}
