import UIKit
import CoreLocation

@MainActor
final class AeroNavDashboardRenderer {
    struct Frame {
        let profile: YadeaInstrumentProfile
        let config: NavFirstConfig
        let light: Bool
        let time: TimeInterval
        let speed, needle, actual: Double?
        let limit: Int
        let parked: Bool
        let fix: CLLocation?
        let cue: AmapRideCue
        let route: AmapRideMapSnapshot?
        let clock: String
        let heading: String?
        let distance: Double
        let elapsed: Int
        let maximum: Double
        let sprint: Double?
        let forwardG: Double
        let bms: ANTBMSReading?
        let whPerKm: Double?
        let media: DashboardViewController.MediaSnapshot?
    }

    private let snapshots = NavSnapshotCache()
    private let streetMap: NavStaticMapCache?
    var streetFrameReady: (() -> Void)? {
        get { streetMap?.frameReady }
        set { streetMap?.frameReady = newValue }
    }

    init(streetMapSource: NavStreetMapSource? = nil) {
        streetMap = streetMapSource.map { NavStaticMapCache(source: $0) }
    }

    private var bootStart: TimeInterval?
    private var lastStart = -Double.infinity
    private var nav3DScrollPhase: CGFloat = 0
    private var nav3DLastTime: TimeInterval?
    private var day = false
    private var small = false
    private var ink: UIColor { color(0xF8FAFC, 0x0F172A) }
    private var sub: UIColor { color(0xA8B5CB, 0x45556A) }
    private var deck: UIColor { color(0x050608, 0xEDF0F5) }
    private var blue: UIColor { color(0x38BDF8, 0x007AFF) }
    private var green: UIColor { color(0x30D158, 0x16A34A) }
    private var red: UIColor { color(0xFF3B30, 0xDC2626) }
    private var orange: UIColor { color(0xFF9F0A, 0xF97316) }
    private var island: UIColor { color(0x06070A, 0x11141A) }

    func startBoot() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastStart > 0.6 else { return }
        lastStart = now
        bootStart = now
    }

    func stop() {
        bootStart = nil
        lastStart = -.infinity
        nav3DScrollPhase = 0
        nav3DLastTime = nil
        snapshots.stop()
        streetMap?.stop()
    }

    private func color(_ dark: Int, _ light: Int) -> UIColor {
        let n = day ? light : dark
        return UIColor(red: CGFloat(n >> 16) / 255, green: CGFloat((n >> 8) & 255) / 255,
                       blue: CGFloat(n & 255) / 255, alpha: 1)
    }

    private func fill(_ g: CGContext, _ r: CGRect, _ c: UIColor, _ radius: CGFloat = 0) {
        g.setFillColor(c.cgColor)
        if radius == 0 { g.fill(r); return }
        g.addPath(UIBezierPath(roundedRect: r, cornerRadius: radius).cgPath)
        g.fillPath()
    }

    private func gradient(_ g: CGContext, _ r: CGRect, _ colors: [UIColor], diagonal: Bool = false) {
        guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                    colors: colors.map(\.cgColor) as CFArray, locations: nil) else { return }
        g.drawLinearGradient(grad, start: r.origin, end: CGPoint(x: diagonal ? r.maxX : r.minX, y: r.maxY), options: [])
    }

    private func card(_ g: CGContext, _ r: CGRect, warning: Bool = false) {
        let radius: CGFloat = small ? 12 : 14
        g.saveGState()
        UIBezierPath(roundedRect: r, cornerRadius: radius).addClip()
        gradient(g, r, [color(0x161922, 0xFFFFFF), color(0x0D0F15, 0xF8FAFC)])
        if warning { fill(g, r, red.withAlphaComponent(0.15)) }
        fill(g, CGRect(x: r.minX + radius, y: r.minY + 1, width: r.width - 2 * radius, height: 1),
             UIColor.white.withAlphaComponent(day ? 0.9 : 0.12))
        g.addPath(UIBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: radius).cgPath)
        g.setLineWidth(1)
        g.replacePathWithStrokedPath()
        g.clip()
        gradient(g, r, [UIColor.white.withAlphaComponent(day ? 1 : 0.28),
                        day ? color(0, 0xBFC9DB) : blue.withAlphaComponent(0.16)], diagonal: true)
        g.restoreGState()
    }

    private enum Face { case body, number, badge, display }

    private func text(_ str: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ size: CGFloat,
                      _ c: UIColor, _ face: Face = .body, _ align: NSTextAlignment = .center) {
        guard width > 1, !str.isEmpty else { return }
        let fallback = UIFont.systemFont(ofSize: size, weight: .heavy)
        let font: UIFont
        let useDisplay = face == .display && !small && size >= 13
        if useDisplay {
            font = UIFont(name: "ZCOOLQingKeHuangYou-Regular", size: size) ?? fallback
        } else if face == .number {
            font = UIFont(name: "ChakraPetch-BoldItalic", size: size) ?? fallback
        } else if face == .badge {
            font = UIFont(name: "Michroma-Regular", size: size) ?? fallback
        } else {
            font = fallback
        }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = align
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: c, .paragraphStyle: style]
        if useDisplay {
            attrs[.strokeWidth] = -45 / size
            attrs[.strokeColor] = c
        }
        let height = ceil(font.lineHeight) + 2
        let rect = CGRect(x: x, y: (y - height / 2).rounded(), width: width, height: height)
        (str.replacingOccurrences(of: "\n", with: " ") as NSString).draw(in: rect, withAttributes: attrs)
    }

    private func icon(_ name: String, _ r: CGRect, _ c: UIColor) {
        let config = UIImage.SymbolConfiguration(pointSize: r.height, weight: .bold)
        guard let image = UIImage(systemName: name, withConfiguration: config)?.withTintColor(c, renderingMode: .alwaysOriginal) else { return }
        let scale = min(r.width / image.size.width, r.height / image.size.height)
        let w = scale * image.size.width, h = scale * image.size.height
        image.draw(in: CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h))
    }

    private func bar(_ g: CGContext, _ r: CGRect, _ value: CGFloat, _ c: UIColor) {
        fill(g, r, sub.withAlphaComponent(0.22), 2)
        fill(g, CGRect(x: r.minX, y: r.minY, width: r.width * min(1, max(0, value)), height: r.height), c, 2)
    }

    func draw(in g: CGContext, frame f: Frame) {
        let profile = f.profile
        day = f.light
        small = profile == .fourThreeInch
        let five = profile == .fiveInch
        let seven = profile == .sevenInch
        let area = profile.navArea
        let canvas = CGRect(x: 0, y: 0, width: profile.width, height: five ? 480 : profile.height)
        fill(g, canvas, deck)
        let usable = CGRect(x: area.left, y: area.top + (five ? 48 : 0),
                            width: profile.width - area.left - area.right, height: profile.height - area.top - area.bottom)
        g.saveGState()
        defer { g.restoreGState() }
        g.clip(to: usable)
        // Keep a complete logical layout even for unusually large user-defined insets.
        let scale = min(1, min(usable.width / (small ? 480 : five ? 800 : 936),
                               usable.height / (small ? 272 : five ? 384 : 368)))
        g.translateBy(x: usable.minX, y: usable.minY)
        g.scaleBy(x: scale, y: scale)
        let w = usable.width / scale, h = usable.height / scale
        let bounds = CGRect(x: 0, y: 0, width: w, height: h)
        var left: CGFloat = small ? 204 : five ? 226 : (w * 0.265).rounded()
        var right: CGFloat = small ? 0 : five ? 222 : left
        if five {
            left = max(0, min(left, (334 - usable.minX) / scale))
            right = max(0, min(right, (usable.maxX - 466) / scale))
            if left < 190 || right < 190 {
                left = 226
                right = 222
            }
        }
        let map = CGRect(x: left, y: 0, width: w - left - right, height: h)
        let top: CGFloat = small ? 130 : five ? 10 : seven ? 36 : 34
        let pad: CGFloat = small ? 8 : 10
        let available = h - top - pad
        let slotH: CGFloat = small ? 0 : min(84, max(58, (available * 0.27).rounded()))
        let dial = CGRect(x: pad, y: top, width: left - 2 * pad, height: available - (small ? 0 : slotH + 8))
        let center = CGPoint(x: dial.midX, y: dial.minY + (small ? 22 : 24) + (dial.height - (small ? 30 : 32)) * (small ? 0.53 : 0.51))
        let radius = min((dial.width - 2 * pad - 4) * 0.45, (dial.height - (small ? 30 : 32)) * 0.49)
        if (f.actual ?? 0) > 5 { bootStart = nil }
        let tick = bootStart.map { min(30, max(0, Int((f.time - $0) * 10))) } ?? 30
        if tick == 30 { bootStart = nil }
        let t = min(1, max(0, CGFloat(tick - 12) / 10))
        let slide = t < 0.5 ? 4 * t * t * t : 1 - pow(2 - 2 * t, 3) / 2
        let reveal = min(1, max(0, CGFloat(tick - 22) / 7))
        let over = (f.actual ?? 0) > Double(f.limit)
        let flash = Int(f.time * 10) % 4 < 2
        if f.config.mapBgMode != .appleSnapshot || f.fix == nil || f.cue == .offRoute {
            snapshots.stop()
            streetMap?.stop()
        } else if f.route == nil {
            streetMap?.stop()
        }

        if tick >= 12 {
            g.saveGState()
            g.setAlpha(slide)
            drawMap(g, map, f)
            fill(g, CGRect(x: 0, y: 0, width: left, height: h), deck)
            fill(g, CGRect(x: left - 1, y: 0, width: 1, height: h), sub.withAlphaComponent(0.22))
            card(g, dial, warning: over)
            if small {
                turn(g, CGRect(x: 8, y: 8, width: left - 16, height: 114), f)
            } else {
                widget(g, CGRect(x: pad, y: dial.maxY + 8, width: dial.width, height: slotH), f.config.slotA, f, reveal)
                let x = map.maxX + 10, rw = right - 20
                fill(g, CGRect(x: map.maxX, y: 0, width: right, height: h), deck)
                fill(g, CGRect(x: map.maxX, y: 0, width: 1, height: h), sub.withAlphaComponent(0.22))
                let clearance: CGFloat = five ? 10 : seven ? 116 : 106
                if !five {
                    let mini = CGRect(x: x, y: 10, width: rw - (seven ? 110 : 100), height: clearance - 18)
                    card(g, mini)
                    let slots = [f.config.slotA, f.config.slotB]
                    text(slots.contains(.clock) ? "YADAFLOW" : f.clock, x + 9, 30, mini.width - 18, 19, ink, .number, .left)
                    if !slots.contains(.trip) {
                        text(String(format: "本次 %.1f km", f.distance), x + 9, 52, mini.width - 18, 12, sub, .body, .left)
                    }
                    text(slots.contains(.clock) ? profile.title : (f.heading ?? "航向待定"), x + 9, 73, mini.width - 18, 12, blue, .body, .left)
                }
                let avail = h - clearance - 10 - (five ? 72 : 0)
                let turnH = (avail * 0.56).rounded()
                turn(g, CGRect(x: x, y: clearance, width: rw, height: turnH), f)
                widget(g, CGRect(x: x, y: clearance + turnH + 8, width: rw,
                                 height: avail - turnH - (five ? 0 : 8)), f.config.slotB, f, reveal)
                if five { eta(g, CGRect(x: x, y: h - 66, width: rw, height: 56), f, reveal) }
            }
            g.restoreGState()
        }
        if tick < 22 {
            let p = CGPoint(x: w / 2 + (center.x - w / 2) * slide, y: h / 2 + (center.y - h / 2) * slide)
            let initial = min(h * 0.36, 128)
            bootRing(g, p, initial + (radius - initial) * slide, min(1, CGFloat(tick + 1) / 12), slide)
        }
        if tick >= 12 {
            g.saveGState()
            g.setAlpha(slide)
            speed(g, dial, center, radius, f, over, flash, slide, reveal)
            g.restoreGState()
        }
        if tick >= 22 && tick < 29 {
            g.saveGState()
            g.translateBy(x: (w + h + 120) * reveal - 80, y: 0)
            g.rotate(by: .pi / 4)
            let stripe = CGRect(x: -40, y: -w, width: 80, height: (w + h) * 2)
            g.clip(to: stripe)
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: [UIColor.white.withAlphaComponent(0).cgColor, UIColor.white.withAlphaComponent(0.22).cgColor,
                                              UIColor.white.withAlphaComponent(0).cgColor] as CFArray, locations: nil) {
                g.drawLinearGradient(grad, start: CGPoint(x: -40, y: 0), end: CGPoint(x: 40, y: 0), options: [])
            }
            g.restoreGState()
        }
        if over {
            g.setStrokeColor(red.withAlphaComponent(flash ? 1 : 0.55).cgColor)
            g.setLineWidth(5)
            g.stroke(bounds.insetBy(dx: 2.5, dy: 2.5))
            for y in stride(from: Int(top), to: Int(h), by: 16) {
                g.move(to: CGPoint(x: 1, y: y + 8))
                g.addLine(to: CGPoint(x: 8, y: y))
                g.strokePath()
            }
        }
        if five {
            // Keep the 5-inch center-bottom P-gear cutout (x: 344..456, y: 354..384) strictly clear.
            fill(g, CGRect(x: w / 2 - 56, y: h - 30, width: 112, height: 30), deck)
        }
    }

    private func polar(_ p: CGPoint, _ r: CGFloat, _ a: CGFloat) -> CGPoint {
        CGPoint(x: p.x + cos(a) * r, y: p.y + sin(a) * r)
    }

    private func arc(_ g: CGContext, _ p: CGPoint, _ r: CGFloat, _ a: CGFloat, _ b: CGFloat, _ c: UIColor, _ line: CGFloat) {
        g.setLineWidth(line)
        g.setStrokeColor(c.cgColor)
        g.addArc(center: p, radius: r, startAngle: a, endAngle: b, clockwise: false)
        g.strokePath()
    }

    private func disc(_ g: CGContext, _ p: CGPoint, _ r: CGFloat) {
        let colors = [color(0x374458, 0xFFFFFF), color(0x101621, 0xEEF4FA), color(0x070B11, 0xCFD9E5)]
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map(\.cgColor) as CFArray, locations: nil) else { return }
        g.drawRadialGradient(gradient, startCenter: CGPoint(x: p.x, y: p.y - r * 0.38), startRadius: 0,
                             endCenter: p, endRadius: r, options: [])
        arc(g, p, r, 0, .pi * 2, sub.withAlphaComponent(0.28), 1)
    }

    private func bootRing(_ g: CGContext, _ p: CGPoint, _ r: CGFloat, _ progress: CGFloat, _ slide: CGFloat) {
        g.saveGState()
        g.setAlpha(1 - slide)
        disc(g, p, r * 0.78)
        for i in 0..<60 {
            let a = CGFloat(i) * .pi / 30 - .pi / 2
            g.setStrokeColor((CGFloat(min(i, 60 - i)) <= progress * 30 ? blue : sub.withAlphaComponent(0.2)).cgColor)
            g.setLineWidth(i % 5 == 0 ? 3 : 1)
            g.move(to: polar(p, r * (i % 5 == 0 ? 0.83 : 0.9), a))
            g.addLine(to: polar(p, r, a))
            g.strokePath()
        }
        arc(g, p, r * 0.8, -.pi / 2 - .pi * progress, -.pi / 2 + .pi * progress, blue, 2)
        text("YADAFLOW", p.x - r, p.y - 10, 2 * r, r * 0.12, ink, .badge)
        text("领航", p.x - r, p.y + 16, 2 * r, r * 0.2, blue, .display)
        g.restoreGState()
    }

    private func speed(_ g: CGContext, _ r: CGRect, _ p: CGPoint, _ radius: CGFloat, _ f: Frame,
                       _ over: Bool, _ flash: Bool, _ slide: CGFloat, _ reveal: CGFloat) {
        let y = r.minY + (small ? 13 : 15)
        let status = over ? "超速" : f.parked ? "P 驻车" : f.speed == nil ? "GPS 待定位" : "● GPS"
        let label = f.profile.navID + "″ · 领航"
        text(small ? status : label, r.minX + 10, y, 85, 11, small && f.parked ? green : sub, .body, .left)
        if small {
            text(widgetData(f.config.slotA, f).value, r.midX - 9, y, r.width / 2, 11, ink, .body, .right)
        } else {
            let badge = CGRect(x: r.maxX - 83, y: y - 10, width: 73, height: 20)
            if over || f.parked { fill(g, badge, over ? red.withAlphaComponent(flash ? 1 : 0.72) : green, 10) }
            let c: UIColor = over || f.parked ? .white : f.speed == nil ? sub : green
            text(status, badge.minX, y, badge.width, 11, c)
        }
        let count = small ? 36 : 48
        let range = CGFloat(max(60, f.limit))
        let ratio = min(1, CGFloat(f.needle ?? 0) / range)
        let progress = slide * (1 - reveal) + ratio * reveal
        let start = CGFloat.pi * 145 / 180
        let sweep = CGFloat.pi * 250 / 180
        let accent = over ? red : blue
        let activeRadius = radius * (over && flash ? 1.035 : 1)
        g.setLineCap(.round)
        for i in 0..<count {
            let t = CGFloat(i) / CGFloat(count - 1)
            let angle = start + t * sweep
            let major = i % 4 == 0 || i == count - 1
            let lit = over ? red : t < 0.35 ? color(0x2563EB, 0x007AFF) : t < 0.72 ? blue : color(0xBAE6FD, 0x0284C7)
            g.setStrokeColor((t <= progress ? lit : sub.withAlphaComponent(0.32)).cgColor)
            g.setLineWidth(major ? 2.5 : 1.25)
            g.move(to: polar(p, activeRadius * (major ? 0.8 : 0.87), angle))
            g.addLine(to: polar(p, activeRadius, angle))
            g.strokePath()
        }
        disc(g, p, radius * 0.72)
        let angle = start + progress * sweep
        arc(g, p, radius * 0.765, start, angle, accent, small ? 2 : 3)
        let dot = polar(p, radius * 0.765, angle)
        fill(g, CGRect(x: dot.x - 3, y: dot.y - 3, width: 6, height: 6), day ? blue : .white, 3)
        let speed = f.speed.map { String(format: "%.0f", $0) } ?? "—"
        let font: CGFloat = small ? 35 : min(62, max(54, radius * 0.67))
        text(speed, p.x - radius, p.y - (small ? 5 : 8), 2 * radius, font, over ? red : ink, .number)
        text("KM/H", p.x - radius, p.y + (small ? 17 : 27), radius * 2, small ? 8 : 9, sub, .badge)
    }

    private func turn(_ g: CGContext, _ r: CGRect, _ f: Frame) {
        card(g, r)
        let cue = f.cue
        let near = (f.route?.nextManeuverMeters ?? .infinity) <= 80 || cue == .offRoute
        let c = near ? orange : blue
        let size: CGFloat = small ? 38 : 44
        let y = r.minY + r.height * 0.255
        icon(cue.symbol, CGRect(x: r.minX + 12, y: y - size / 2, width: size, height: size), c)
        let x = r.minX + size + 20
        text(cue.distance.isEmpty ? cue.title : cue.distance, x, y, r.maxX - x - 7,
             cue.distance.isEmpty ? (small ? 16 : 19) : (small ? 30 : 36), ink,
             cue.distance.isEmpty ? .display : .number, .left)
        text(cue.detail, r.minX + 10, r.minY + r.height * 0.56, r.width - 20, small ? 16 : 20, ink, .display)
        let bh: CGFloat = small ? 22 : 28
        let capsule = CGRect(x: r.minX + 9, y: r.maxY - bh - 8, width: r.width - 18, height: bh)
        fill(g, capsule, color(0x1D2432, 0xE2E8F0), bh / 2)
        g.setLineWidth(1)
        g.setStrokeColor(sub.withAlphaComponent(0.3).cgColor)
        g.addPath(UIBezierPath(roundedRect: capsule, cornerRadius: bh / 2).cgPath)
        g.strokePath()
        if let next = f.route?.secondaryTurn {
            icon(next.symbol, CGRect(x: capsule.minX + 8, y: capsule.midY - 7, width: 14, height: 14), c)
            text("随后 \(next.distance) · \(next.road.isEmpty ? next.title : next.road)", capsule.minX + 26,
                 capsule.midY, capsule.width - 32, small ? 11 : 13, ink, .body, .left)
        } else {
            text(cue.distance.isEmpty ? "高德骑行导航" : cue.title, capsule.minX + 5, capsule.midY,
                 capsule.width - 10, 12.5, c)
        }
    }

    private func eta(_ g: CGContext, _ r: CGRect, _ f: Frame, _ reveal: CGFloat) {
        let floating = f.profile != .fiveInch
        if floating { fill(g, r, island, r.height / 2) } else { card(g, r) }
        let c = floating ? UIColor.white : ink
        guard let route = f.route else {
            text(f.cue == .idle ? "自由骑行" : f.cue.title, r.minX + 8, r.midY, r.width - 16, 14, c)
            return
        }
        let km = String(format: "%.1f km", route.remainingMeters / 1000)
        let time = route.remainingSeconds.map { "约 \(Int(ceil($0 / 60))) 分钟" } ?? "时间待定"
        text("\(km)   ·   \(time)", r.minX + 6, r.midY - (floating ? 1 : 5), r.width - 12, floating ? 13 : 15, c)
        bar(g, CGRect(x: r.minX + 16, y: r.maxY - (floating ? 4 : 12), width: r.width - 32, height: 3),
            CGFloat(1 - route.remainingMeters / route.totalMeters) * reveal, green)
    }

    private struct Widget {
        let value: String
        let detail: String
        let ratio: CGFloat?
        let tint: UIColor
    }

    private func widgetData(_ kind: NavWidgetKind, _ f: Frame) -> Widget {
        switch kind {
        case .music:
            guard let m = f.media else { return Widget(value: "暂无播放", detail: "Apple Music", ratio: nil, tint: sub) }
            let ratio = m.duration > 0 && m.elapsed.isFinite ? CGFloat(m.elapsed / m.duration) : nil
            return Widget(value: m.title, detail: m.artist, ratio: ratio, tint: blue)
        case .accel:
            let value = f.sprint.map { String(format: "%.2f s", $0) } ?? "— s"
            return Widget(value: value, detail: String(format: "%+.2f G", f.forwardG),
                          ratio: CGFloat(f.forwardG), tint: blue)
        case .trip:
            return Widget(value: String(format: "%.2f km", f.distance),
                          detail: String(format: "%d 分钟 · 极速 %.0f km/h", f.elapsed / 60, f.maximum), ratio: nil, tint: blue)
        case .clock:
            return Widget(value: f.clock, detail: f.heading ?? "航向待定", ratio: nil, tint: blue)
        case .bmsRange, .bmsPower, .bmsTemp:
            guard let b = f.bms else { return Widget(value: "BMS 未连接", detail: "可切换纯手机预设", ratio: nil, tint: sub) }
            if kind == .bmsRange {
                let soc = b.available.contains("charge") ? "\(b.stateOfCharge)%" : "—%"
                var range = "— km"
                if let wh = f.whPerKm, b.available.isSuperset(of: ["remaining", "voltage"]) {
                    range = String(format: "%.1f km", b.remainingAh * b.voltage / wh)
                }
                let cost = f.whPerKm.map { String(format: "均耗 %.1f Wh/km", $0) } ?? "等待行程电耗"
                return Widget(value: "\(soc)  ·  \(range)", detail: cost,
                              ratio: b.available.contains("charge") ? CGFloat(b.stateOfCharge) / 100 : nil, tint: green)
            }
            if kind == .bmsPower {
                let power = b.available.contains("power") ? "\(b.power) W" : "— W"
                let volt = b.available.contains("voltage") ? String(format: "%.1f V", b.voltage) : "— V"
                let amps = b.available.contains("current") ? String(format: "%+.1f A", b.current) : "— A"
                let load = b.available.contains("power") ? abs(CGFloat(b.power)) / 5000 : nil
                return Widget(value: power, detail: "\(volt)  ·  \(amps)", ratio: load, tint: b.power < 0 ? green : blue)
            }
            let delta = b.cellDelta.map { String(format: "%.0f mV", $0 * 1000) } ?? "— mV"
            let temp = b.maximumTemperature.map { String(format: "最高 %.0f°C", $0) } ?? "最高 —°C"
            let balance = b.extraDetails["均衡"] ?? "—"
            return Widget(value: delta, detail: "\(temp) · 均衡 \(balance)", ratio: nil, tint: b.hasAlarm ? red : green)
        }
    }

    private func widget(_ g: CGContext, _ r: CGRect, _ kind: NavWidgetKind, _ f: Frame, _ reveal: CGFloat) {
        card(g, r)
        let item = widgetData(kind, f)
        let music = kind == .music
        let x = r.minX + 12, w = r.width - 24
        if music {
            icon("opticaldisc", CGRect(x: x, y: r.minY + 7, width: 16, height: 16), item.tint)
        }
        text(kind.title, x + (music ? 22 : 0), r.minY + 15, w - (music ? 22 : 0), 12, sub, .body, .left)
        let size: CGFloat = music ? 18 : 24
        text(item.value, x, r.midY - 1, w, size, ink, music ? .display : .number, .left)
        text(item.detail, x, r.maxY - 18, w, 12, sub, .body, .left)
        guard let ratio = item.ratio else { return }
        let track = CGRect(x: x, y: r.maxY - 8, width: w, height: 3)
        if kind == .accel {
            fill(g, track, sub.withAlphaComponent(0.25), 1.5)
            let length = min(1, abs(ratio)) * w / 2
            fill(g, CGRect(x: track.midX - (ratio < 0 ? length : 0), y: track.minY, width: length, height: 3), ratio < 0 ? orange : blue, 1.5)
        } else {
            bar(g, track, ratio * reveal, item.tint)
        }
    }

    private enum Nav3DTurn { case straight, left, right, uTurn }

    private func nav3DTurn(for cue: AmapRideCue, hasRoute: Bool) -> Nav3DTurn {
        guard hasRoute else { return .straight }
        switch cue.symbol {
        case "arrow.turn.up.left", "arrow.up.left": return .left
        case "arrow.turn.up.right", "arrow.up.right": return .right
        case "arrow.uturn.left": return .uTurn
        default: return .straight
        }
    }

    /// Pure CPU CoreGraphics 2D perspective 3D navigation view (no shadows, no Metal, no blur).
    /// Driven by real speed (stationary when parked/stopped) and existing MKDirections/AmapRoute cues.
    private func drawNav3D(_ g: CGContext, _ r: CGRect, _ f: Frame, isLockFallback: Bool) {
        let scale = r.height / 384
        let cx = r.midX
        let egoY = r.minY + 312 * scale
        let horY = r.minY + 58 * scale

        struct Proj { let x, y, s: CGFloat }
        func project(_ wx: CGFloat, _ wz: CGFloat) -> Proj {
            let persp = 1 / (1 + wz * 2.35)
            let sy = horY + (egoY - horY) * persp + (1 - persp) * 6 * scale
            let sx = cx + wx * persp * scale
            return Proj(x: sx, y: sy, s: persp)
        }
        func drawQuad(_ p1: Proj, _ p2: Proj, _ p3: Proj, _ p4: Proj,
                      fill fillColor: UIColor?, stroke strokeColor: UIColor? = nil, lw: CGFloat = 1) {
            g.beginPath()
            g.move(to: CGPoint(x: p1.x, y: p1.y))
            g.addLine(to: CGPoint(x: p2.x, y: p2.y))
            g.addLine(to: CGPoint(x: p3.x, y: p3.y))
            g.addLine(to: CGPoint(x: p4.x, y: p4.y))
            g.closePath()
            if let fillColor {
                g.setFillColor(fillColor.cgColor)
                if let strokeColor {
                    g.setStrokeColor(strokeColor.cgColor)
                    g.setLineWidth(lw)
                    g.drawPath(using: .fillStroke)
                } else {
                    g.fillPath()
                }
            } else if let strokeColor {
                g.setStrokeColor(strokeColor.cgColor)
                g.setLineWidth(lw)
                g.strokePath()
            }
        }

        let dt = nav3DLastTime.map { max(0, min(0.25, f.time - $0)) } ?? 0
        nav3DLastTime = f.time
        let speedKmh = max(0, f.actual ?? f.speed ?? 0)
        if !f.parked && speedKmh >= 0.8 {
            nav3DScrollPhase = (nav3DScrollPhase + CGFloat(dt * (speedKmh / 25.0) / 2.4))
                .truncatingRemainder(dividingBy: 1)
        }
        let frameTick = Int((f.time * 10).rounded(.down))
        let chevPhase = CGFloat(((frameTick % 10) + 10) % 10) / 10

        let hasRoute = f.route != nil && f.cue != .offRoute
        let turn = nav3DTurn(for: f.cue, hasRoute: hasRoute)
        let distMeters = f.route?.nextManeuverMeters ?? 260
        let close = hasRoute && distMeters <= 80
        let zJ = CGFloat(min(0.68, max(0.17, 0.14 + (distMeters / 360.0) * 0.56)))
        let roadHalfW: CGFloat = 72
        let crossHalfZ: CGFloat = 0.11
        let zJ0 = max(-0.05, zJ - crossHalfZ)
        let zJ1 = min(1.02, zJ + crossHalfZ)
        let isLeft = turn == .left
        let isRight = turn == .right
        let isUTurn = turn == .uTurn

        // 1. Ground
        fill(g, r, color(0x0C1018, 0xE8EDF3))

        // 2. 3D scrolling city block footprints (stationary when stopped)
        let blockFill = color(0x131926, 0xF4F7FB)
        let blockTop = color(0x171F2E, 0xFFFFFF)
        let blockEdge = color(0x1F2A3D, 0xD4DDE8)
        for i in 0..<6 {
            let z0 = ((CGFloat(i) + (1 - nav3DScrollPhase)) / 6) * 1.12 - 0.10
            let z1 = z0 + 0.12
            if z1 < -0.05 || z0 > 1.05 { continue }
            if hasRoute && (isLeft || isRight) {
                if !(z1 < zJ - crossHalfZ - 0.03 || z0 > zJ + crossHalfZ + 0.03) { continue }
            }
            for side: CGFloat in [-1, 1] {
                let innerX = side * (roadHalfW + 18)
                let outerX = side * (roadHalfW + 150)
                let za = max(-0.08, z0), zb = min(1.05, z1)
                let a = project(innerX, za), b = project(outerX, za)
                let c = project(outerX, zb), d = project(innerX, zb)
                drawQuad(a, b, c, d, fill: blockFill, stroke: blockEdge, lw: 0.8 * scale)
                let lift0 = 4 * a.s * scale, lift1 = 4 * d.s * scale
                drawQuad(
                    Proj(x: a.x, y: a.y - lift0, s: a.s),
                    Proj(x: b.x, y: b.y - lift0, s: b.s),
                    Proj(x: c.x, y: c.y - lift1, s: c.s),
                    Proj(x: d.x, y: d.y - lift1, s: d.s),
                    fill: blockTop, stroke: blockEdge, lw: 0.7 * scale
                )
            }
        }

        // 3. Main avenue + 4-way cross street
        let roadFill = color(0x1B2333, 0xFFFFFF)
        let roadCasing = color(0x28344A, 0xCAD4E2)
        drawQuad(project(-roadHalfW, -0.18), project(roadHalfW, -0.18),
                 project(roadHalfW, 1.08), project(-roadHalfW, 1.08), fill: roadFill)
        if hasRoute && !isUTurn {
            drawQuad(project(-360, zJ0), project(360, zJ0),
                     project(360, zJ1), project(-360, zJ1), fill: roadFill)
        }
        g.setStrokeColor(roadCasing.cgColor)
        g.setLineWidth(1.5 * scale)
        for side: CGFloat in [-1, 1] {
            let x = side * roadHalfW
            if !hasRoute || isUTurn {
                let p0 = project(x, -0.18), p1 = project(x, 1.08)
                g.move(to: CGPoint(x: p0.x, y: p0.y))
                g.addLine(to: CGPoint(x: p1.x, y: p1.y))
                g.strokePath()
            } else {
                let p0 = project(x, -0.18), p1 = project(x, zJ0)
                let p2 = project(x, zJ1), p3 = project(x, 1.08)
                let cOut0 = project(side * 360, zJ0), cOut1 = project(side * 360, zJ1)
                g.move(to: CGPoint(x: p0.x, y: p0.y))
                g.addLine(to: CGPoint(x: p1.x, y: p1.y))
                g.addLine(to: CGPoint(x: cOut0.x, y: cOut0.y))
                g.strokePath()
                g.move(to: CGPoint(x: cOut1.x, y: cOut1.y))
                g.addLine(to: CGPoint(x: p2.x, y: p2.y))
                g.addLine(to: CGPoint(x: p3.x, y: p3.y))
                g.strokePath()
            }
        }
        if hasRoute && isUTurn {
            let medCol = color(0x0F1520, 0xD8E0EB)
            drawQuad(project(-7, -0.18), project(7, -0.18), project(7, zJ - 0.06), project(-7, zJ - 0.06),
                     fill: medCol, stroke: roadCasing, lw: 1 * scale)
            drawQuad(project(-7, zJ + 0.14), project(7, zJ + 0.14), project(7, 1.08), project(-7, 1.08),
                     fill: medCol, stroke: roadCasing, lw: 1 * scale)
        }

        // 4. Dual perspective lane dashes + zebra crosswalk & stop line
        let laneCol = color(0x334155, 0xCBD5E1)
        let laneXs: [CGFloat] = (hasRoute && isUTurn) ? [-38, 38] : [-24, 24]
        g.setLineCap(.round)
        for i in 0..<7 {
            let zd0 = ((CGFloat(i) + (1 - nav3DScrollPhase)) / 7) * 1.05 - 0.08
            let zd1 = zd0 + 0.045
            if zd1 < -0.05 || zd0 > 1.02 { continue }
            if hasRoute && !isUTurn && !(zd1 < zJ0 - 0.04 || zd0 > zJ1 + 0.02) { continue }
            for lx in laneXs {
                let a = project(lx, zd0), b = project(lx, zd1)
                g.setStrokeColor(laneCol.cgColor)
                g.setLineWidth(max(1, 2 * a.s * scale))
                g.move(to: CGPoint(x: a.x, y: a.y))
                g.addLine(to: CGPoint(x: b.x, y: b.y))
                g.strokePath()
            }
        }
        if hasRoute && !isUTurn {
            let cwZ0 = zJ0 - 0.036, cwZ1 = zJ0 - 0.008
            if cwZ0 > -0.08 {
                let zebraCol = close
                    ? orange.withAlphaComponent(day ? 0.50 : 0.45)
                    : color(0x94A3B8, 0x94A3B8).withAlphaComponent(day ? 0.42 : 0.24)
                for wx in stride(from: CGFloat(-54), through: 54, by: 18) {
                    drawQuad(project(wx - 5, cwZ0), project(wx + 5, cwZ0),
                             project(wx + 5, cwZ1), project(wx - 5, cwZ1), fill: zebraCol)
                }
                let sL = project(-roadHalfW + 8, cwZ0 - 0.012)
                let sR = project(roadHalfW - 8, cwZ0 - 0.012)
                g.setStrokeColor((close ? orange : color(0xCBD5E1, 0x64748B).withAlphaComponent(0.55)).cgColor)
                g.setLineWidth((close ? 2.5 : 1.5) * scale)
                g.move(to: CGPoint(x: sL.x, y: sL.y))
                g.addLine(to: CGPoint(x: sR.x, y: sR.y))
                g.strokePath()
            }
        }

        // 5. Cased 3D navigation route ribbon + flowing white chevrons (when navigating)
        let routeMain = color(0x22C55E, 0x16A34A)
        let routeCasing = color(0x14532D, 0x15803D)
        if hasRoute {
            var worldPts: [(CGFloat, CGFloat)] = []
            if isLeft || isRight {
                let sgn: CGFloat = isLeft ? -1 : 1
                let turnR: CGFloat = 0.08
                for i in 0...14 {
                    worldPts.append((0, -0.10 + (CGFloat(i) / 14) * ((zJ - turnR) + 0.10)))
                }
                let p0z = zJ - turnR
                for i in 1...12 {
                    let u = CGFloat(i) / 12, v1 = 1 - u
                    worldPts.append((u * u * sgn * 52, v1 * v1 * p0z + 2 * v1 * u * zJ + u * u * zJ))
                }
                for i in 1...12 {
                    worldPts.append((sgn * (52 + (CGFloat(i) / 12) * 280), zJ))
                }
            } else if isUTurn {
                for i in 0...14 { worldPts.append((32, -0.10 + (CGFloat(i) / 14) * (zJ + 0.10))) }
                for i in 1...14 {
                    let ang = CGFloat(i) / 14 * .pi
                    worldPts.append((cos(ang) * 32, zJ + sin(ang) * 0.11))
                }
                for i in 1...12 { worldPts.append((-32, zJ - (CGFloat(i) / 12) * (zJ + 0.08))) }
            } else {
                for i in 0...24 { worldPts.append((0, -0.10 + (CGFloat(i) / 24) * 1.15)) }
            }
            let routePts = worldPts.map { project($0.0, $0.1) }
            func strokeRibbon(_ baseHalfW: CGFloat, _ col: UIColor) {
                g.setFillColor(col.cgColor)
                for i in 0..<(routePts.count - 1) {
                    let p0 = routePts[i], p1 = routePts[i + 1]
                    let dx = p1.x - p0.x, dy = p1.y - p0.y
                    let len = max(1, hypot(dx, dy))
                    let nx = -dy / len, ny = dx / len
                    let w0 = baseHalfW * p0.s * scale
                    let w1 = baseHalfW * p1.s * scale
                    g.beginPath()
                    g.move(to: CGPoint(x: p0.x + nx * w0, y: p0.y + ny * w0))
                    g.addLine(to: CGPoint(x: p1.x + nx * w1, y: p1.y + ny * w1))
                    g.addLine(to: CGPoint(x: p1.x - nx * w1, y: p1.y - ny * w1))
                    g.addLine(to: CGPoint(x: p0.x - nx * w0, y: p0.y - ny * w0))
                    g.closePath()
                    g.fillPath()
                    g.fillEllipse(in: CGRect(x: p1.x - w1, y: p1.y - w1, width: w1 * 2, height: w1 * 2))
                }
            }
            strokeRibbon(15.5, routeCasing)
            strokeRibbon(12.2, routeMain)

            var ci = 2
            while ci < routePts.count - 3 {
                let idx = min(routePts.count - 2, Int(CGFloat(ci) + chevPhase * 4))
                let p0 = routePts[idx], p1 = routePts[idx + 1]
                let ang = atan2(p1.y - p0.y, p1.x - p0.x)
                let sc = p0.s * scale
                g.saveGState()
                g.translateBy(x: p0.x, y: p0.y)
                g.rotate(by: ang)
                g.setStrokeColor(UIColor.white.withAlphaComponent(0.82).cgColor)
                g.setLineWidth(max(1.2, 2.2 * sc))
                g.setLineCap(.round)
                g.setLineJoin(.round)
                g.move(to: CGPoint(x: -4.5 * sc, y: -5.5 * sc))
                g.addLine(to: CGPoint(x: 2.5 * sc, y: 0))
                g.addLine(to: CGPoint(x: -4.5 * sc, y: 5.5 * sc))
                g.strokePath()
                g.restoreGState()
                ci += 4
            }

            // 6. Iconic bold white turn arrow locked on the intersection
            if turn != .straight {
                let jCenter = project(0, zJ)
                let sc = max(0.58, min(1.05, jCenter.s * 1.15)) * scale
                let blink: CGFloat = (close && (frameTick / 2) % 2 == 0) ? 1.07 : 1.0
                let outline = close ? orange : routeCasing
                g.saveGState()
                g.translateBy(x: jCenter.x, y: jCenter.y)
                g.scaleBy(x: sc * blink, y: sc * blink)
                let arrow = CGMutablePath()
                if isLeft || isRight {
                    if isRight { g.scaleBy(x: -1, y: 1) }
                    arrow.move(to: CGPoint(x: 7, y: 30))
                    arrow.addLine(to: CGPoint(x: 7, y: 4))
                    arrow.addQuadCurve(to: CGPoint(x: -5, y: -8), control: CGPoint(x: 7, y: -8))
                    arrow.addLine(to: CGPoint(x: -22, y: -8))
                    arrow.addLine(to: CGPoint(x: -22, y: -18))
                    arrow.addLine(to: CGPoint(x: -44, y: 0))
                    arrow.addLine(to: CGPoint(x: -22, y: 18))
                    arrow.addLine(to: CGPoint(x: -22, y: 8))
                    arrow.addLine(to: CGPoint(x: -5, y: 8))
                    arrow.addQuadCurve(to: CGPoint(x: -7, y: 10), control: CGPoint(x: -7, y: 8))
                    arrow.addLine(to: CGPoint(x: -7, y: 30))
                    arrow.closeSubpath()
                } else {
                    arrow.move(to: CGPoint(x: 22, y: 24))
                    arrow.addLine(to: CGPoint(x: 22, y: -4))
                    arrow.addCurve(to: CGPoint(x: -22, y: -4), control1: CGPoint(x: 22, y: -26), control2: CGPoint(x: -22, y: -26))
                    arrow.addLine(to: CGPoint(x: -22, y: 6))
                    arrow.addLine(to: CGPoint(x: -32, y: 6))
                    arrow.addLine(to: CGPoint(x: -16, y: 26))
                    arrow.addLine(to: CGPoint(x: 0, y: 6))
                    arrow.addLine(to: CGPoint(x: -10, y: 6))
                    arrow.addLine(to: CGPoint(x: -10, y: -4))
                    arrow.addCurve(to: CGPoint(x: 10, y: -4), control1: CGPoint(x: -10, y: -12), control2: CGPoint(x: 10, y: -12))
                    arrow.addLine(to: CGPoint(x: 10, y: 24))
                    arrow.closeSubpath()
                }
                g.setLineJoin(.round)
                g.setStrokeColor(outline.cgColor)
                g.setLineWidth(close ? 5.5 : 4)
                g.addPath(arrow)
                g.strokePath()
                g.setFillColor(UIColor.white.cgColor)
                g.addPath(arrow)
                g.fillPath()
                g.restoreGState()
            }

            // 7. Mini road-name badge on target branch
            if (isLeft || isRight) && !f.cue.detail.isEmpty {
                let sgn: CGFloat = isLeft ? -1 : 1
                let lblPt = project(sgn * 138, zJ)
                let pillW = 86 * scale, pillH = 22 * scale
                let px = max(r.minX + 8, min(r.maxX - pillW - 8, lblPt.x - pillW / 2))
                let py = max(r.minY + 42 * scale, min(egoY - pillH - 22 * scale, lblPt.y - 30 * scale))
                let badge = CGRect(x: px, y: py, width: pillW, height: pillH)
                fill(g, badge, color(0x0B1019, 0xFFFFFF), 6 * scale)
                g.setStrokeColor((close ? orange : routeMain).cgColor)
                g.setLineWidth(1.2 * scale)
                g.addPath(UIBezierPath(roundedRect: badge.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 6 * scale).cgPath)
                g.strokePath()
                text(f.cue.detail, badge.minX + 4, badge.midY, badge.width - 8, 11.5 * scale, ink, .body)
            }
        }

        // 8. Ego-vehicle navigation puck at y = 312 (42px above 5-inch P-gear cutout)
        let egoX = (hasRoute && isUTurn) ? project(32, 0).x : cx
        let fanR = 52 * scale
        if let coneGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: [green.withAlphaComponent(0.32).cgColor,
                                              green.withAlphaComponent(0).cgColor] as CFArray,
                                     locations: [0, 1]) {
            g.saveGState()
            g.move(to: CGPoint(x: egoX, y: egoY))
            g.addArc(center: CGPoint(x: egoX, y: egoY), radius: fanR,
                     startAngle: -.pi * 0.72, endAngle: -.pi * 0.28, clockwise: false)
            g.closePath()
            g.clip()
            g.drawRadialGradient(coneGrad, startCenter: CGPoint(x: egoX, y: egoY), startRadius: 6 * scale,
                                 endCenter: CGPoint(x: egoX, y: egoY - 10 * scale), endRadius: fanR, options: [])
            g.restoreGState()
        }
        let discR = 16 * scale
        let discRect = CGRect(x: egoX - discR, y: egoY - discR, width: discR * 2, height: discR * 2)
        g.setFillColor(UIColor.white.cgColor)
        g.fillEllipse(in: discRect)
        g.setStrokeColor((day ? color(0, 0x0F172A).withAlphaComponent(0.18) : blue.withAlphaComponent(0.45)).cgColor)
        g.setLineWidth(1.5 * scale)
        g.strokeEllipse(in: discRect)
        g.setFillColor(color(0x16A34A, 0x16A34A).cgColor)
        g.addLines(between: [
            CGPoint(x: egoX, y: egoY - 9 * scale),
            CGPoint(x: egoX + 7.5 * scale, y: egoY + 6.5 * scale),
            CGPoint(x: egoX, y: egoY + 3 * scale),
            CGPoint(x: egoX - 7.5 * scale, y: egoY + 6.5 * scale),
        ])
        g.closePath()
        g.fillPath()

        // 9. Horizon sky vignette, bottom P-gear fade & <=80m side amber pulse strip
        let skyH = 88 * scale
        let skyCol = color(0x06080D, 0xDBE3EE)
        if let skyGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                    colors: [skyCol.cgColor,
                                             skyCol.withAlphaComponent(0.78).cgColor,
                                             skyCol.withAlphaComponent(0).cgColor] as CFArray,
                                    locations: [0, 0.45, 1]) {
            g.saveGState()
            g.clip(to: CGRect(x: r.minX, y: r.minY, width: r.width, height: skyH))
            g.drawLinearGradient(skyGrad, start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: r.minY + skyH), options: [])
            g.restoreGState()
        }
        let bot0 = r.minY + 338 * scale, bot1 = r.minY + 354 * scale
        if let botGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                    colors: [deck.withAlphaComponent(0).cgColor, deck.cgColor] as CFArray,
                                    locations: [0, 1]) {
            g.saveGState()
            g.clip(to: CGRect(x: r.minX, y: bot0, width: r.width, height: r.maxY - bot0))
            g.drawLinearGradient(botGrad, start: CGPoint(x: 0, y: bot0), end: CGPoint(x: 0, y: bot1), options: [])
            g.restoreGState()
        }
        if close && (frameTick / 2) % 2 == 0 {
            let ex = isRight ? r.maxX - 3 : r.minX
            if let edgeGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: [orange.withAlphaComponent(0).cgColor,
                                                  orange.withAlphaComponent(0.95).cgColor,
                                                  orange.withAlphaComponent(0).cgColor] as CFArray,
                                         locations: [0, 0.5, 1]) {
                func drawStrip(_ x: CGFloat) {
                    g.saveGState()
                    g.clip(to: CGRect(x: x, y: r.minY + 50 * scale, width: 3, height: 290 * scale))
                    g.drawLinearGradient(edgeGrad, start: CGPoint(x: 0, y: r.minY + 50 * scale),
                                         end: CGPoint(x: 0, y: r.minY + 340 * scale), options: [])
                    g.restoreGState()
                }
                drawStrip(ex)
                if turn == .straight { drawStrip(r.maxX - 3) }
            }
        }

        // Top obsidian pill with live status dot
        let showClock = f.config.slotA != .clock && (small || f.config.slotB != .clock) && !f.profile.isWide
        let modeTitle = isLockFallback ? "锁屏 3D" : "3D 拟真"
        let status = f.fix == nil ? "等待定位" : (showClock ? "\(modeTitle) · \(f.clock)" : modeTitle)
        let pillW: CGFloat = showClock ? 172 : 132
        let pill = CGRect(x: r.midX - pillW / 2, y: r.minY + 10, width: pillW, height: 28)
        fill(g, pill, island, 14)
        g.setStrokeColor((day ? color(0, 0x0F172A).withAlphaComponent(0.16) : UIColor.white.withAlphaComponent(0.14)).cgColor)
        g.setLineWidth(1)
        g.addPath(UIBezierPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 14).cgPath)
        g.strokePath()
        let dotCol = f.fix == nil ? orange : green
        g.setFillColor(dotCol.cgColor)
        g.fillEllipse(in: CGRect(x: pill.minX + 13.6, y: pill.midY - 3.4, width: 6.8, height: 6.8))
        text(status, pill.minX + 13, pill.midY, pill.width - 16, 12.5, .white)

        if f.profile != .fiveInch {
            let width = min(r.width - 24, 230)
            eta(g, CGRect(x: r.midX - width / 2, y: r.maxY - 36, width: width, height: 28), f, 1)
        }
    }

    private func drawMap(_ g: CGContext, _ r: CGRect, _ f: Frame) {
        g.saveGState()
        g.clip(to: r)
        let five = f.profile == .fiveInch
        let course = f.fix.flatMap { (0...360).contains($0.course) ? $0.course : nil }
        let heading = course ?? f.route?.routeHeadingDegrees ?? 0
        let anchor = f.fix == nil ? nil : (f.route?.origin ?? f.fix.map { AmapRideCoordinate(gps: $0.coordinate) })?.mapCoordinate

        // Full-time 3D mode (power saving), or automatic seamless 3D fallback when locked/backgrounded
        // (staying on 3D after unlock until a fresh foreground snapshot arrives to prevent flashing).
        if streetMap == nil {
            if f.config.mapBgMode == .nav3D {
                drawNav3D(g, r, f, isLockFallback: false)
                g.restoreGState()
                return
            }
            if f.config.mapBgMode == .appleSnapshot {
                let isLockedOrBg = UIApplication.shared.applicationState != .active
                if f.cue != .offRoute, let anchor {
                    let snapshotReady = snapshots.prepareForegroundSnapshot(center: anchor, heading: heading, light: day, now: f.time)
                    if !snapshotReady && (isLockedOrBg || snapshots.isAwaitingUnlockRefresh) {
                        drawNav3D(g, r, f, isLockFallback: true)
                        g.restoreGState()
                        return
                    }
                } else if isLockedOrBg {
                    drawNav3D(g, r, f, isLockFallback: true)
                    g.restoreGState()
                    return
                }
            }
        }

        fill(g, r, color(0x0D1016, 0xE8ECF2))
        let normalRider = CGPoint(x: r.midX, y: r.minY + r.height * (five ? 0.67 : 0.65))
        let near = (f.route?.nextManeuverMeters ?? .infinity) <= 80
        var street: NavStaticMapCache.Pose?
        if let streetMap, f.config.mapBgMode != .pureVector, let route = f.route, f.fix != nil,
           f.cue != .offRoute, f.cue != .planning, f.cue != .locating {
            // Reserve the existing title, ETA and 5-inch P cutout outside the image.
            let area = CGRect(x: r.minX + 4, y: r.minY + 44, width: r.width - 8,
                              height: r.height - 44 - (five ? 76 : 44))
            street = streetMap.draw(in: area, center: route.origin, routeID: route.routeID)
        } else { streetMap?.stop() }
        let rider = street?.rider ?? normalRider
        let scale: CGFloat = street?.scale ?? (small ? 0.93 : near ? 1.58 : 1.24)
        g.saveGState()
        if let street { g.clip(to: street.overlay) }
        g.translateBy(x: rider.x, y: rider.y)
        if street == nil { g.rotate(by: -CGFloat(heading) * .pi / 180) }
        g.scaleBy(x: scale, y: scale)
        var hasMap = street != nil
        if streetMap == nil, f.config.mapBgMode == .appleSnapshot, let anchor, f.cue != .offRoute {
            hasMap = snapshots.draw(center: anchor, heading: heading, light: day, now: f.time)
        }
        if !hasMap {
            g.setStrokeColor(sub.withAlphaComponent(0.13).cgColor)
            g.setLineWidth(0.8 / scale)
            for i in stride(from: -500, through: 500, by: 50) {
                g.move(to: CGPoint(x: -500, y: i))
                g.addLine(to: CGPoint(x: 500, y: i))
                g.move(to: CGPoint(x: i, y: -500))
                g.addLine(to: CGPoint(x: i, y: 500))
            }
            g.strokePath()
            if anchor != nil {
                for radius: CGFloat in [100, 200] {
                    arc(g, .zero, radius, 0, 2 * .pi, blue.withAlphaComponent(0.32), 1 / scale)
                }
            }
        }
        if let route = f.route {
            func line(_ points: [CGPoint], _ c: UIColor, _ width: CGFloat) {
                guard points.count >= 2 else { return }
                g.setStrokeColor(c.cgColor)
                g.setLineJoin(.round)
                g.setLineCap(.round)
                g.setLineWidth(width / scale)
                g.addLines(between: points.map { CGPoint(x: $0.x, y: -$0.y) })
                g.strokePath()
            }
            line(route.passedPoints, sub.withAlphaComponent(0.8), 6)
            line(route.upcomingPoints, island.withAlphaComponent(0.75), small ? 10 : 14)
            line(route.upcomingPoints, near ? orange : green, small ? 7 : 10)
            for (a, b) in zip(route.upcomingPoints, route.upcomingPoints.dropFirst()) {
                let length = hypot(b.x - a.x, b.y - a.y)
                guard length > 35 else { continue }
                let ux = (b.x - a.x) / length, uy = (a.y - b.y) / length
                for d in stride(from: CGFloat(26), to: min(length, 400), by: 50) {
                    let x = a.x + ux * d, y = -a.y + uy * d
                    g.setStrokeColor(UIColor.white.cgColor)
                    g.setLineWidth(2 / scale)
                    g.move(to: CGPoint(x: x - 3 * uy, y: y + 3 * ux))
                    g.addLine(to: CGPoint(x: x + 4 * ux, y: y + 4 * uy))
                    g.addLine(to: CGPoint(x: x + 3 * uy, y: y - 3 * ux))
                    g.strokePath()
                }
            }
            if let p = route.nextTurnPoint {
                arc(g, CGPoint(x: p.x, y: -p.y), 7 / scale, 0, 2 * .pi, .white, 2 / scale)
            }
        }
        g.restoreGState()
        if anchor != nil {
            if !hasMap {
                for m in [100, 200] {
                    let y = rider.y - CGFloat(m) * scale
                    if y > 52 { text("\(m)m", rider.x + 12, y, 48, 10, sub, .body, .left) }
                }
            }
            g.saveGState()
            g.translateBy(x: rider.x, y: rider.y)
            if street != nil { g.rotate(by: CGFloat(heading) * .pi / 180) }
            g.setLineJoin(.round)
            g.setLineWidth(3)
            g.setStrokeColor(UIColor.white.cgColor)
            g.setFillColor(color(0x0A84FF, 0x007AFF).cgColor)
            if course == nil && f.route == nil {
                g.addEllipse(in: CGRect(x: -8, y: -8, width: 16, height: 16))
            } else {
                g.addLines(between: [CGPoint(x: 0, y: -21), CGPoint(x: 15, y: 15),
                                     CGPoint(x: 0, y: 9), CGPoint(x: -15, y: 15)])
                g.closePath()
            }
            g.drawPath(using: .fillStroke)
            g.restoreGState()
        }
        let showClock = f.config.slotA != .clock && (small || f.config.slotB != .clock) && !f.profile.isWide
        let title = street != nil ? "示例图 · 北向上" : (hasMap ? "Apple 地图" : "纯矢量")
        let status = anchor == nil ? "等待定位" : (showClock ? "\(title)   ·   \(f.clock)" : title)
        let width: CGFloat = showClock ? 172 : 132
        let pill = CGRect(x: r.midX - width / 2, y: r.minY + 10, width: width, height: 28)
        fill(g, pill, island, 14)
        text(status, pill.minX + 5, pill.midY, pill.width - 10, 13, .white)
        if street == nil && f.route != nil && !f.cue.detail.isEmpty {
            let width = min(r.width - 24, CGFloat(f.cue.detail.count * 16 + 38))
            let road = CGRect(x: r.midX - width / 2, y: rider.y + 26, width: width, height: 27)
            fill(g, road, island, 13.5)
            text(f.cue.detail, road.minX + 8, road.midY, road.width - 16, small ? 13 : 16, .white, .display)
        }
        if !five {
            let width = min(r.width - 24, 230)
            eta(g, CGRect(x: r.midX - width / 2, y: r.maxY - 36, width: width, height: 28), f, 1)
        }
        g.restoreGState()
    }
}
