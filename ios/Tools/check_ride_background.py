"""Offline checks for the ride lifecycle. No location source, network or signing inputs."""
from pathlib import Path
import plistlib
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / 'App'
def file(name):
    return (APP / (name + '.swift')).read_text(encoding='utf-8')

def between(src, start, end):
    return src.split(start, 1)[1].split(end, 1)[0]

def in_order(src, *parts):
    for part in parts:
        assert part in src, part
        src = src.split(part, 1)[1]

d, r, n, y = map(file, ['Dashboard', 'ReceiverViewController', 'NativeReceiver', 'YadeaOutput'])
info = plistlib.loads((APP / 'Info.plist').read_bytes())
assert 'location' in info['UIBackgroundModes']
assert 'NSLocationWhenInUseUsageDescription' in info and 'requestAlwaysAuthorization' not in d
in_order(d, 'func startUpdates()', 'applicationState == .active', 'RunLoop.main.add(timer', 'updateLocationAuthorization()')
in_order(d, 'func updateLocationAuthorization()', 'applicationState == .active', 'allowsBackgroundLocationUpdates = true', 'showsBackgroundLocationIndicator = true', 'startUpdatingLocation()')
in_order(d, 'func appDidBecomeActive(', 'guard frameTimer != nil', 'updateLocationAuthorization()', 'lastRenderKey = nil', 'renderFrame()')
in_order(d, 'didUpdateLocations locations:', 'recordLocations(locations, receivedAt: receivedAt)', 'func recordLocations(', '!isStopped', 'isLocating, hasRideAuthorization', 'CLLocationCoordinate2DIsValid', 'RideFramePolicy.accepts', '$0.timestamp < location.timestamp', 'location.horizontalAccuracy <= 40', 'navigation.update(location)', 'previous != fix.timestamp', 'renderFrame()', 'applicationState != .active', 'renderFrame()')
in_order(d, 'func usableFix(', 'hasRideAuthorization, locationIssue == nil', 'RideFramePolicy.accepts', 'func renderFrame()', 'let lastFix = usableFix(at: now)', 'let navigationFix = lastFix.flatMap', 'AmapRideCue.locating', 'navigation.mapSnapshot', 'onFrame(frame, style == .navFirst, RideFramePolicy.deadline')
in_order(d, 'func endUpdates()', 'frameTimer?.invalidate()', 'stopUpdatingLocation()', 'allowsBackgroundLocationUpdates = false', 'func endProjectionSession()', 'isStopped = true', 'navigation.stop()', 'endUpdates()')
assert r.count('onFrame: { [weak self] image, nativeLayout, deadline in') == 2
assert r.count('displayYadeaDashboard(image, nativeLayout: nativeLayout, validUntil: deadline)') == 2
in_order(r, 'func autoConnectIfNeeded()', '!standaloneDashboardRunning', 'startAutomatically()')
in_order(r, 'receiver.onYadeaConnectionLost =', 'if self.standaloneDashboardRunning', 'self.closeRideDashboard()', 'self.stop()', 'guard retry else', 'self.pendingYadeaAutoStart = true')
in_order(r, 'func closeRideDashboard(', 'rideDashboard.endProjectionSession()', 'receiver.displayYadeaDashboard(nil)', 'rideDashboard.dismiss(')
in_order(n, 'func displayYadeaDashboard(', 'yadea.displayDashboardFrame(image, nativeLayout: nativeLayout, validUntil: validUntil)')
in_order(y, 'func displayDashboardFrame(', 'session.setDashboardFrame', 'validUntil: validUntil', 'dashboardDeadline = image == nil ? nil : validUntil')
in_order(y, 'func runFrameAndHeartbeat(', 'cmdHeartbeat', 'RideFramePolicy.maySend', 'guard let jpeg', 'RideFramePolicy.maySend', 'try udp.send(')
in_order(y, 'func fail(', 'close()', 'guard let self, self.active', 'self.onConnectionLost()')
assert y.count('self.onConnectionLost()') == 1
print('PASS: source wiring, both entry points, background update/return, timeouts and shutdown.')
if not shutil.which('swift'):
    print('SKIP: Swift compiler not available. This is not a device test.')
else:
    # Run the actual production policy using only synthetic timestamps.
    policy = 'enum RideFramePolicy {' + between(d, 'enum RideFramePolicy {', 'final class DashboardViewController')
    exercise = '''
let now = Date(timeIntervalSinceReferenceDate: 100)
for age in [-2.01, -2, -1, 0, 3, 4.95, 5, 5.01, 8] {
    let timestamp = now.addingTimeInterval(-age)
    precondition(RideFramePolicy.accepts(timestamp, now: now) == (age >= -2 && age <= 5))
    let until = RideFramePolicy.deadline(for: timestamp, now: now)
    precondition(until <= now.addingTimeInterval(5))
    precondition(RideFramePolicy.maySend(until: until, now: now) == (age < 5))
    precondition(!RideFramePolicy.maySend(until: until, now: now.addingTimeInterval(5)))
}
precondition(!RideFramePolicy.maySend(until: nil, now: now))
precondition(!RideFramePolicy.maySend(until: now.addingTimeInterval(6), now: now))
precondition(RideFramePolicy.deadline(for: nil, now: now) == now.addingTimeInterval(5))
print("PASS: Swift production frame freshness and resend expiry.")
'''
    subprocess.run(['swift', '-'], input='import Foundation\n' + policy + exercise, text=True, check=True)
