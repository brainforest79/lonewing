import SpriteKit
import UIKit

// MARK: - Music clock

/// The music clock: the position in the song, the beats and the rocks on the beat.
extension GameScene {
    /// Keeps `musicTime` (position in the current loop of the song) in step with the game track.
    /// Runs in every state, so the time is already right when a run starts.
    func updateMusicClock(dt: CGFloat) {
        let duration = MusicPlayer.shared.gameTrackDuration
        func wrapped(_ time: TimeInterval) -> TimeInterval {
            let t = time.truncatingRemainder(dividingBy: duration)
            return t < 0 ? t + duration : t
        }
        musicTime = wrapped(musicTime + TimeInterval(dt))
        // Music off: the clock simply runs on dt.
        guard let track = MusicPlayer.shared.gameTrackTime else { return }
        // Shortest difference, also across the loop point.
        var difference = track - musicTime
        if difference > duration / 2 { difference -= duration }
        if difference < -duration / 2 { difference += duration }
        if abs(difference) > musicSnapThreshold {
            musicTime = wrapped(track)
        } else {
            musicTime = wrapped(musicTime + difference * musicCorrection)
        }
    }

    /// Seconds from now until the given beat, also across the loop point (0 up to the song length).
    /// A result of more than half the song length means the beat has just passed.
    func timeUntilBeat(_ beat: Int) -> TimeInterval {
        let time = Double(beat) * beatInterval - musicTime
        return time < 0 ? time + MusicPlayer.shared.gameTrackDuration : time
    }

    func hasBeatPassed(_ timeUntil: TimeInterval) -> Bool {
        timeUntil > MusicPlayer.shared.gameTrackDuration / 2
    }

    /// The first beat that is a multiple of `step` and at least `seconds` away.
    func firstBeat(multipleOf step: Int, atLeast seconds: TimeInterval) -> Int {
        var best = 0
        var bestTime = TimeInterval.greatestFiniteMagnitude
        for beat in stride(from: 0, to: beatsPerLoop, by: step) {
            let time = timeUntilBeat(beat)
            if time >= seconds, !hasBeatPassed(time), time < bestTime {
                best = beat
                bestTime = time
            }
        }
        return best
    }

    /// Distance in points that the tunnel scrolls from the start of the run until `time` seconds in
    /// (the area under `speed(at:)`, using the same breakpoints).
    func distanceScrolled(upTo time: CGFloat) -> CGFloat {
        CGFloat(speedProfile.distance(upTo: Double(time)))
    }

    /// Distance the tunnel scrolls during the next `seconds` of the run.
    func distanceScrolled(over seconds: TimeInterval) -> CGFloat {
        distanceScrolled(upTo: runTime + CGFloat(seconds)) - distanceScrolled(upTo: runTime)
    }

    /// Moves `nextRockBeat` to the next even beat that is still ahead and far enough away
    /// to appear off screen. Always gives an even beat: from an odd beat it starts at the even beat before it.
    func skipToReachableBeat(spawnDistance: CGFloat) {
        var beat = nextRockBeat - nextRockBeat % 2
        for _ in 0..<(beatsPerLoop / 2) {
            beat = (beat + 2) % beatsPerLoop
            let time = timeUntilBeat(beat)
            let scrolled = distanceScrolled(over: time)
            if !hasBeatPassed(time), scrolled > spawnDistance {
                // After a ghost race's recorded rocks: stay clear of the last one.
                if let minimum = minNewRockCourseX, courseOffset + scrolled < minimum { continue }
                nextRockBeat = beat
                return
            }
        }
        nextRockBeat = firstBeat(multipleOf: 2, atLeast: firstRockMinSeconds)
    }

    /// Spawns the next rock once its beat is close enough that it starts just off screen,
    /// placed so that it reaches the ship exactly on the beat.
    func spawnRockOnBeat() {
        let spawnDistance = size.width + rockSpawnOffset - ship.position.x
        let time = timeUntilBeat(nextRockBeat)
        if hasBeatPassed(time) {
            pendingDrift = nil
            skipToReachableBeat(spawnDistance: spawnDistance)
            return
        }
        let rockDistance = distanceScrolled(over: time)
        // A drifting rock is faster, so it starts further away to still reach the ship on its beat.
        // Not in Sprint, where rocks already move on their own.
        let drifting = pendingDrift ?? (mode != .sprint
            && CGFloat.random(in: 0..<1) < rockDriftChance * (1 + progress))
        pendingDrift = drifting
        let x = ship.position.x + rockDistance * (drifting ? rockDriftSpeed : 1)
        guard x - ship.position.x <= spawnDistance else { return }
        pendingDrift = nil
        // A rock on an odd beat is the second rock of a pair: always small.
        let placedBeat = nextRockBeat
        switch planObstacle(atX: x, forceSmall: placedBeat % 2 != 0, drifting: drifting) {
        case .rock(let rock):
            if recording != nil {
                if recording?.firstRockTime == nil, recording?.rocks.isEmpty == true {
                    recording?.firstRockTime = Double(runTime) + time
                }
                recording?.rocks.append(rock)
            }
            makeObstacle(rock, atX: x, targetBeat: mode == .sprint ? nextRockBeat : nil)
            minNewRockCourseX = nil
            let gap = RockBeats.gap(placedBeat: placedBeat, runTime: Double(runTime), progress: Double(progress), tuning: tuning,
                                    random: { Double.random(in: 0..<1) })
            nextRockBeat = (placedBeat + gap) % beatsPerLoop
        case .noRoom:
            // No room on an odd beat: the next beat (even), not two beats on.
            nextRockBeat = (placedBeat + (placedBeat % 2 != 0 ? 1 : 2)) % beatsPerLoop
        case .onScreen: skipToReachableBeat(spawnDistance: spawnDistance)
        }
    }
}
