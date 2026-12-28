import Foundation
import CoreGraphics

@main
struct YadeaProfileSmoke {
    static func main() {
        let compact = YadeaInstrumentProfile.fourThreeInch
        let five = YadeaInstrumentProfile.fiveInch
        let six = YadeaInstrumentProfile.sixInch
        let seven = YadeaInstrumentProfile.sevenInch
        precondition(YadeaInstrumentProfile.settingsOrder == [compact, five, six, seven])
        precondition(five.rawValue == 0 && six.rawValue == 1)
        precondition(seven.rawValue == 2 && compact.rawValue == 3)
        precondition(compact.width == 480 && compact.height == 272 && compact.sourceHeight() == 272)
        precondition(five.width == 800 && five.height == 384 && five.sourceHeight() == 384)
        precondition(six.sourceHeight() == 384 && seven.sourceHeight() == 448)
        precondition(five.sourceHeight(useFiveInch480: true) == 480 && five.fallback.height == 384)
        for profile in [compact, six, seven] {
            precondition(profile.sourceHeight(useFiveInch480: true) == profile.height)
        }
        checkFraming()
        precondition(five.cardWidth == 222 && five.headerRightEdge == 772 && !five.isWide)
        precondition(compact.cardWidth == five.cardWidth && compact.headerRightEdge == five.headerRightEdge && !compact.isWide)
        let compactSize = YadeaProtocol.parseNavDisplayConfig([1, 224, 1, 16, 0, 0, 0, 10], fallback: five.fallback)
        precondition(compactSize == compact.fallback)
        precondition(compact.defaultDisplayArea.viewport(profile: compact, width: 480, height: 272) == CGRect(x: 0, y: 0, width: 480, height: 272))
        precondition(six.cardWidth == 302 && six.headerRightEdge == 828 && six.topLeftClearance == 8)
        precondition(abs(seven.logicalWidth - 877.714285714) < 0.0001)
        precondition(seven.topLeftClearance == 6 && seven.dockRightInset == 36)
        for profile in YadeaInstrumentProfile.allCases {
            precondition(YadeaInstrumentProfile(rawValue: profile.rawValue) == profile)
            precondition(YadeaInstrumentProfile.negotiated(width: profile.width, height: profile.height) == profile)
            precondition(YadeaProtocol.parseNavDisplayConfig([], fallback: profile.fallback) == profile.fallback)
        }
        for profile in [six, seven] {
            precondition(abs(profile.logicalWidth * profile.scale - CGFloat(profile.width)) < 0.0001)
            let titleWidth = profile.cardWidth - YadeaInstrumentProfile.notchWidth - 10 - 76 - 12
            precondition(titleWidth > 74)
            let rightCardX = profile.logicalWidth / 2 + 120 + 30
            precondition(abs(rightCardX + profile.cardWidth - profile.rightEdge) < 0.0001)
            precondition((profile.logicalWidth - 56) / 4 - 28 - profile.dockRightInset > 0)
        }
        let valid = YadeaProtocol.parseNavDisplayConfig([4, 0, 1, 192, 0, 0, 0, 10], fallback: six.fallback)
        precondition(valid.width == 1024 && valid.height == 448 && valid.maxFps == 10)
        let invalid = YadeaProtocol.parseNavDisplayConfig([0, 0, 0, 0, 0, 0, 0, 0], fallback: seven.fallback)
        precondition(invalid == seven.fallback)
        precondition(five.defaultDisplayArea == .init() && seven.defaultDisplayArea == .init())
        let sixDefault = six.defaultDisplayArea
        precondition(sixDefault.viewport(profile: six, width: 960, height: 384) == CGRect(x: 12, y: 8, width: 936, height: 368))
        let negotiatedArea = sixDefault.viewport(profile: six, width: 800, height: 384)
        precondition(abs(negotiatedArea.minX - 10) < 0.0001 && abs(negotiatedArea.minY - 38.6666666667) < 0.0001)
        precondition(abs(negotiatedArea.width - 780) < 0.0001 && abs(negotiatedArea.height - 306.6666666667) < 0.0001)
        let constrained = YadeaDisplayArea(left: 9_999, right: 9_999, top: -9, bottom: 9_999).bounded(for: five)
        precondition(constrained == .init(left: 736, right: 0, top: 0, bottom: 320))
        let domain = "YadeaProfileSmoke-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let custom = YadeaDisplayArea(left: 8, right: 16, top: 8, bottom: 24)
        custom.save(for: seven, defaults: defaults)
        precondition(YadeaDisplayArea.saved(for: seven, defaults: defaults) == custom)
        precondition(YadeaDisplayArea.saved(for: six, defaults: defaults) == sixDefault)
        precondition(YadeaDisplayArea.saved(for: five, defaults: defaults) == .init())
        print("Yadea 4.3/5/6/7-inch geometry and negotiated dimensions passed")
    }

    private static func checkFraming() {
        // #9: 800×384 CarPlay source, 800×480 negotiated display. Core Image uses a bottom-left origin.
        let panel = CGRect(x: 0, y: 0, width: 800, height: 480)
        let source = CGRect(x: 12, y: 30, width: 800, height: 384)
        func frame(_ zoom: Int, _ vertical: Int) -> CGRect {
            let framing = YadeaFraming(scalePercent: zoom, verticalPercent: vertical)
            return source.applying(framing.transform(source: source, viewport: panel, fitInside: false))
        }
        precondition(frame(80, 0) == CGRect(x: 0, y: 48, width: 800, height: 384))
        precondition(frame(80, -100).maxY == panel.maxY && frame(80, 100).minY == panel.minY)
        precondition(abs(frame(80, -58).minY - 75.84) < 0.001)
        precondition(frame(100, 0) == CGRect(x: -100, y: 0, width: 1000, height: 480))
        precondition(frame(110, -100).minY == 0 && frame(110, 100).minY == -48)
        let normal = YadeaFraming()
        precondition(normal.transform(source: panel, viewport: panel, fitInside: false).isIdentity)
        let inset = CGRect(x: 10, y: 20, width: 600, height: 400)
        let fitted = source.applying(normal.transform(source: source, viewport: inset, fitInside: true))
        precondition(fitted == CGRect(x: 10, y: 76, width: 600, height: 288))
    }
}
