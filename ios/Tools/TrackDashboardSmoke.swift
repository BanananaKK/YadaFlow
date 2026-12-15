import Foundation

// Run alongside TrackParkingState and TrackDaylight from Dashboard.swift.
var parking = TrackParkingState()
func sample(_ t: Double, _ speed: Double?, _ gps: Double?, _ moved: Double) -> Bool {
    _ = parking.update(now: t, speedKmh: speed, gpsKmh: gps, movementMeters: moved)
    return parking.isParked
}

// Steady low-speed riding must never falsely enter parked state.
for kmh in [5.0, 6.5, 8.0] {
    var steady = TrackParkingState()
    for tick in 0...60 {
        let now = 100 + Double(tick) * 0.2
        _ = steady.update(now: now, speedKmh: kmh, gpsKmh: kmh, movementMeters: 0)
        precondition(!steady.isParked, "A steady ride at \(kmh) km/h was treated as parked")
    }
}

precondition(!sample(0, nil, nil, 0))
precondition(!sample(10, 0, nil, 0) && !sample(14.99, 0, nil, 0))
precondition(!sample(15, 0, 2, 0))  // GPS veto resets the five-second timer.
precondition(!sample(16, 0, 0, 0) && !sample(21, 0, 0, 5))
precondition(!sample(22, 0, nil, 0) && sample(27, 0, nil, 0))
precondition(sample(27.1, 1.5, 2.5, 7))
precondition(!sample(27.2, 0, 3.1, 0))
precondition(!sample(28, 0, 0, 0) && sample(33, 0, 0, 0) && !sample(33.1, 0, 0, 10.1))
precondition(!sample(34, 0, 0, 0) && sample(39, 0, 0, 0) && !sample(39.1, 3.1, 0, 0))

let formatter = ISO8601DateFormatter()
let midday = formatter.date(from: "2026-12-06T04:00:00Z")!
let midnight = formatter.date(from: "2026-12-06T16:00:00Z")!
precondition(TrackDaylight.isDaylight(at: midday, latitude: 31.23, longitude: 121.47))
precondition(!TrackDaylight.isDaylight(at: midnight, latitude: 31.23, longitude: 121.47))
precondition(!TrackDaylight.isDaylight(at: midday, latitude: 80, longitude: 0))
precondition(TrackDaylight.isDaylight(at: midnight, latitude: -80, longitude: 0))
print("Track v4 checks passed: slow riding, parking hysteresis, daylight and polar seasons.")

// Production TrackRiseGate comes from the same Dashboard.swift slice as TrackParkingState.
private func checkTrackRiseGate() {
    var gate = TrackRiseGate()
    func fix(_ time: Double, _ kmh: Double, accuracy: Double = 0.08, error: Double = 6, age: Double = 0) {
        gate.push(time: time, kmh: kmh, accuracy: accuracy, positionError: error, now: time + age)
    }
    func rising() {
        gate.reset()
        fix(10, 18)
        fix(10.1, 18.6)
        fix(10.1, 19.2) // A duplicate fix or a repaint must not count as a second rise.
        precondition(gate.level(at: 10.15) == 0)
        fix(10.2, 19.2)
        precondition(gate.level(at: 10.2) > 0)
    }

    for tick in 0...20 {
        let time = Double(tick) / 10
        fix(time, 48)
        precondition(gate.level(at: time) == 0, "A steady speed must not trigger streaks")
    }
    rising()
    fix(10.3, 19.2)
    precondition(gate.level(at: 10.31) > 0)
    precondition(gate.level(at: 10.46) == 0, "Cruise must fade out")
    fix(10.6, 19.2)
    fix(10.7, 19.8)
    fix(10.8, 20.4)
    precondition(gate.level(at: 10.8) > 0, "A second rise must re-arm")
    fix(10.9, 20.0)
    precondition(gate.level(at: 10.9) == 0, "Deceleration must close immediately")

    rising(); fix(10.3, 0); precondition(gate.level(at: 10.3) == 0)
    rising(); fix(10.3, 20, accuracy: 1.1); precondition(gate.level(at: 10.3) == 0)
    rising(); fix(10.3, 20, error: 31); precondition(gate.level(at: 10.3) == 0)
    rising(); fix(10.3, 20, age: 0.50); precondition(gate.level(at: 10.8) == 0)
    rising(); fix(10.3, 70); precondition(gate.level(at: 10.3) == 0)
    rising(); fix(10.1, 20); precondition(gate.level(at: 10.3) == 0)
    rising(); precondition(gate.level(at: 10.7) == 0)
    rising(); gate.reset(); precondition(gate.level(at: 10.3) == 0)

    fix(20, 18, accuracy: 0.25)
    fix(21, 22, accuracy: 0.25)
    precondition(gate.level(at: 21.9) == 0)
    fix(22, 26, accuracy: 0.25)
    precondition(gate.level(at: 22.1) > 0, "A real 1 Hz rise must still count")
    precondition(gate.level(at: 23.3) == 0, "A dropped 1 Hz fix must not leave streaks")
}

checkTrackRiseGate()
print("F1 acceleration gate passed: cruise, repeat rise, braking, weak/stale GPS, reset and 1 Hz.")
