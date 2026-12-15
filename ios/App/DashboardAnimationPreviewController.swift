import UIKit

/// Renders an explicit, offline replay into the caller's existing home image view.
/// The caller owns the static thumbnail and restores it on completion or cancellation.
@MainActor
final class DashboardInlineBootPlayer {
    private var current: Playback?
    private var task: Task<Void, Never>?
    var isPlaying: Bool { current != nil }

    /// No automatic replay. Unsupported styles return false without emitting frames.
    @discardableResult
    func play(style: DashboardStyle, profile: YadeaInstrumentProfile, isLight: Bool,
              onFrame: @escaping (UIImage) -> Void, completion: @escaping () -> Void) -> Bool {
        stop()
        guard let playback = Playback(style: style, profile: profile, isLight: isLight,
                                      onFrame: onFrame, completion: completion) else { return false }
        current = playback
        task = Task { @MainActor [weak self, weak playback] in
            while !Task.isCancelled {
                guard let delay = self?.advance(playback) else { return }
                do { try await Task.sleep(nanoseconds: delay) } catch { return }
            }
        }
        return true
    }

    /// Cancellation is synchronous, idempotent and silent, even from an onFrame callback.
    func stop() {
        task?.cancel()
        task = nil
        current?.stopRendering()
        current = nil
    }

    private func advance(_ candidate: Playback?) -> UInt64? {
        guard let run = candidate, current === run else { return nil }
        let elapsed = max(0, ProcessInfo.processInfo.systemUptime - run.started)
        if elapsed >= run.duration {
            stop()
            run.completion()
            return nil
        }
        run.emitFrame()
        guard current === run else { return nil } // Callback may have stopped or started a new replay.
        // Match the native 10 Hz clock. Do not queue stale images when drawing takes a long time.
        let next = min(run.duration, (floor(elapsed * 10) + 1) / 10)
        let delay = run.started + next - ProcessInfo.processInfo.systemUptime
        return UInt64(max(0.001, delay) * 1_000_000_000)
    }

    @MainActor
    private final class Playback {
        let started: TimeInterval
        let duration: TimeInterval
        let completion: () -> Void
        let stopRendering: () -> Void
        private let onFrame: (UIImage) -> Void
        private let imageRenderer: UIGraphicsImageRenderer
        private let draw: (CGContext) -> Void
        private let offset: CGFloat

        init?(style: DashboardStyle, profile: YadeaInstrumentProfile, isLight: Bool,
              onFrame: @escaping (UIImage) -> Void, completion: @escaping () -> Void) {
            guard style == .track || style == .navFirst else { return nil }
            self.onFrame = onFrame
            self.completion = completion
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            format.preferredRange = .standard
            let size = CGSize(width: profile.width, height: profile.height)
            imageRenderer = UIGraphicsImageRenderer(size: size, format: format)
            // Both native renderers use a 480 px source for the 5" screen; show its 384 px viewport.
            offset = profile == .fiveInch ? -48 : 0
            let trackConfig = TrackV4Config.saved
            switch style {
            case .track:
                let track = TrackDashboardRenderer()
                let idle = TrackAccelSnapshot(state: .cruise, frameIndex: 0, accelKmhPerSec: 0,
                    launchPhase: 0, launchProgress: 0, finishFrame: 0, finishSeconds: nil, finishIsNewBest: false)
                let frame = TrackDashboardRenderer.Frame(
                    profile: profile, config: trackConfig, anim: idle, speed: nil, displayedSpeed: "--",
                    scale: max(60, trackConfig.overspeedThreshold), distance: 0, elapsed: 0, average: 0, maximum: 0,
                    sprint050: nil, sprint030: nil, liveG: 0, peakG: 0, whPerKm: nil, battery: nil,
                    altitudeText: nil, headingText: nil, clockText: "--:--", phoneBattery: -1, range: nil,
                    powerKW: nil, currentA: nil, weakGPS: false, guidance: nil, route: nil, media: nil,
                    mediaLyric: nil, stopped: false, sparklineSamples: [])
                // Same manual-boot semantics as the instrument: .off previews lights without saving.
                duration = trackConfig.bootMode == .direct ? 3.5 : 5.5
                draw = { g in track.draw(in: g, frame: frame, isLight: isLight) }
                stopRendering = { track.stopBootAnimation() }
                track.triggerBootAnimation(mode: trackConfig.bootMode, currentSpeedKmh: 0, forceFull: true)
            case .navFirst:
                let nav = AeroNavDashboardRenderer()
                var config = NavFirstConfig.saved
                config.mapBgMode = .pureVector // In-memory only, no map requests or coordinates.
                duration = 3
                draw = { g in
                    let frame = AeroNavDashboardRenderer.Frame(
                        profile: profile, config: config, light: isLight, time: ProcessInfo.processInfo.systemUptime,
                        speed: nil, needle: nil, actual: nil, limit: trackConfig.overspeedThreshold, parked: false,
                        fix: nil, cue: .idle, route: nil, clock: "--:--", heading: nil, distance: 0, elapsed: 0,
                        maximum: 0, sprint: nil, forwardG: 0, bms: nil, whPerKm: nil, media: nil)
                    nav.draw(in: g, frame: frame)
                }
                stopRendering = { nav.stop() }
                nav.startBoot()
            case .minimal, .mPower:
                return nil
            }
            started = ProcessInfo.processInfo.systemUptime
        }

        func emitFrame() {
            let image = imageRenderer.image { context in
                let g = context.cgContext
                g.translateBy(x: 0, y: offset)
                draw(g)
            }
            onFrame(image)
        }
    }
}
