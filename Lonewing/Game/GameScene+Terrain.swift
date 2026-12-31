import SpriteKit
import UIKit

// MARK: - Terrain

/// The tunnel walls: the terrain points, their speed and their drawn look.
extension GameScene {
    /// Speed in points per second, depending only on seconds since the run started:
    /// linear 0 s → midSpeedTime (startSpeed → midSpeed), then linear → maxSpeedTime
    /// (midSpeed → maxSpeed), and maxSpeed after that.
    func speed(at runTime: CGFloat) -> CGFloat {
        CGFloat(speedProfile.speed(at: Double(runTime)))
    }

    /// The speed curve of the current mode (shared with the course maker).
    var speedProfile: SpeedProfile {
        SpeedProfile(start: Double(startSpeed), mid: Double(midSpeed), max: Double(maxSpeed))
    }

    /// How far right of the screen edge the terrain is generated. Sprint needs more: the room check
    /// for a rock also covers where a boost carries the walls relative to it.
    private var terrainReach: CGFloat {
        guard mode == .sprint else { return terrainLookahead }
        return terrainLookahead + (sprintBoostMax + sprintStreakBoost) * (size.width + rockSpawnOffset) + segmentSpacing
    }

    var progress: CGFloat {
        // Sprint: without the boost, so colors, terrain and rock sizes do not change with each boost.
        let current = mode == .sprint ? baseSpeedValue : speedValue
        return min(1, max(0, (current - startSpeed) / max(maxSpeed - startSpeed, 1)))
    }

    func resetTunnel() {
        segments.removeAll()
        // The walker starts with a calm stretch of low ground and open sky.
        let isWallTest = BackgroundStyle.hasWallTest && !isVersusRun   // same course on all phones in Versus
        terrainRandom = SplitMix64(seed: UInt64.random(in: UInt64.min...UInt64.max))
        terrainWalker = TerrainWalker(tuning: tuning, height: Double(size.height), width: Double(size.width),
                                      isWallTest: isWallTest, random: &terrainRandom)
        var x = -segmentSpacing
        var previous = Segment(x: x - segmentSpacing, floorH: size.height * 0.08, ceilH: -size.height * 0.08)
        while x < size.width + terrainReach {
            var s = nextSegment(after: previous)
            s.x = x
            segments.append(s)
            previous = s
            x += segmentSpacing
        }
        for obstacle in obstacles { obstacle.node.removeFromParent() }
        obstacles.removeAll()
        nextRockBeat = firstBeat(multipleOf: 4, atLeast: firstRockMinSeconds)
    }

    /// The next terrain point from the walker, with the rules that only the scene has: the time to the next high pass
    /// counts only while playing, and there is no high pass in BLACKOUT or SPRINT or while a missile is there.
    private func nextSegment(after last: Segment) -> Segment {
        terrainWalker.tuning = tuning   // the mode can change after resetTunnel
        let x = last.x + segmentSpacing
        let share = debrisWallShare(atX: x)   // below 1 while the walls go away for the space debris
        let monolithShare = monolithWallShare(atX: x)   // below 1 while the monolith passes: no roof, low ground
        let planetShare = planetWallShare(atX: x)   // the same for the living planet
        let hasBlackHole = (blackHoleTime ?? -1) >= 0   // the walls go away for the final scene
        let point = terrainWalker.next(progress: Double(progress), speed: Double(speed(at: runTime)),
                                       countsWait: state == .playing,
                                       allowsHighPass: state == .playing && !isBlackout && mode != .sprint && missiles.isEmpty
                                           && share >= 1 && monolithShare >= 1 && planetShare >= 1 && !hasBlackHole,
                                       random: &terrainRandom)
        var segment = Segment(x: x, floorH: CGFloat(point.floorH), ceilH: CGFloat(point.ceilH),
                              floorBase: CGFloat(point.floorBase), ceilBase: CGFloat(point.ceilBase), isPass: point.isPass)
        if share < 1 {
            // The walls get lower until they are outside the screen; `isPass` keeps the rocks and missiles away there.
            let hidden = -size.height * 0.08
            segment.floorH = hidden + (segment.floorH - hidden) * share
            segment.ceilH = hidden + (segment.ceilH - hidden) * share
            segment.isPass = true
        }
        if monolithShare < 1 {
            let heights = MonolithPassage.heights(floor: segment.floorH, ceiling: segment.ceilH, share: monolithShare,
                                                  sceneHeight: size.height)
            segment.floorH = heights.floor
            segment.ceilH = heights.ceiling
        }
        if planetShare < 1 {
            let heights = PlanetPassage.heights(floor: segment.floorH, ceiling: segment.ceilH, share: planetShare,
                                                sceneHeight: size.height)
            segment.floorH = heights.floor
            segment.ceilH = heights.ceiling
            segment.isPass = true   // no rocks and no missiles: the growths of the forest are the obstacles
        }
        openForBlackHole(&segment)
        return segment
    }

    func scrollTunnel(by amount: CGFloat) {
        for i in segments.indices { segments[i].x -= amount }
        while segments.count > 2 && segments[1].x < 0 { segments.removeFirst() }
        while let last = segments.last, last.x < size.width + terrainReach {
            // A ghost race takes its points from the recorded course first; then the generator continues.
            if let race = activeRace, terrainReplayIndex < race.floorH.count {
                var next = Segment(x: last.x + segmentSpacing, floorH: race.floorH[terrainReplayIndex],
                                   ceilH: race.ceilH[terrainReplayIndex])
                openForBlackHole(&next)   // the final scene is the same in each run
                segments.append(next)
                terrainReplayIndex += 1
                if terrainReplayIndex >= race.floorH.count { restartTerrainSection() }
            } else if isVersusRun {
                // The course has ended (this only shows after the finish): the walls go on flat.
                segments.append(Segment(x: last.x + segmentSpacing, floorH: last.floorH, ceilH: last.ceilH))
            } else {
                let next = nextSegment(after: last)
                segments.append(next)
                if state == .playing {
                    recording?.floorH.append(next.floorH)
                    recording?.ceilH.append(next.ceilH)
                }
            }
        }
    }

    /// The y of the ground surface and of the ceiling surface at a given x.
    func terrain(at x: CGFloat) -> (floorY: CGFloat, ceilY: CGFloat) {
        guard let first = segments.first, let last = segments.last, segments.count > 1 else {
            return (size.height * 0.1, size.height)
        }
        let x = min(max(x, first.x), last.x)
        for i in 0..<(segments.count - 1) {
            let a = segments[i], b = segments[i + 1]
            if x >= a.x && x <= b.x {
                let t = (x - a.x) / (b.x - a.x)
                let floorH = a.floorH + (b.floorH - a.floorH) * t
                let ceilH = a.ceilH + (b.ceilH - a.ceilH) * t
                return (floorH, size.height - ceilH)
            }
        }
        return (size.height * 0.1, size.height)
    }

    /// The drawn look of one edge point (h = floorH or ceilH), worked out from its two neighbors.
    private func edgeLook(h: CGFloat, prev: CGFloat, next: CGFloat, cut: CGFloat, shift: CGFloat) -> EdgeLook {
        if h <= 1 { return EdgeLook(height: h, dx: 0, isTip: false) }                    // off the screen: unchanged
        if h >= (prev + next) / 2 { return EdgeLook(height: h - WallLook.tipLower, dx: 0, isTip: true) }
        let want = size.height * (WallLook.valleyBase + WallLook.valleySpread * cut)
        let depth = min(want, WallLook.valleyMaxFraction * h)
        return EdgeLook(height: h - depth, dx: WallLook.valleyShift * shift * depth / want, isTip: false)
    }

    /// The extra notch between a tip and the next tip: (x offset from the first point, height).
    private func notchPoint(h1: CGFloat, h2: CGFloat, cut: CGFloat, shift: CGFloat) -> CGPoint {
        let low = min(h1, h2)
        let depth = min(size.height * (WallLook.notchBase + WallLook.notchSpread * cut), WallLook.valleyMaxFraction * low)
        return CGPoint(x: segmentSpacing / 2 + WallLook.notchShift * shift, y: low - depth)
    }

    /// Fills in the sharp look of every point that has both neighbors and has no result yet. Done once per point,
    /// so a wall does not change its shape when the first segment is removed.
    private func updateWallLooks() {
        guard segments.count >= 3 else { return }
        for i in 1..<(segments.count - 1) {
            let a = segments[i - 1], b = segments[i], c = segments[i + 1]
            if b.floorLook == nil {
                segments[i].floorLook = edgeLook(h: b.floorH, prev: a.floorH, next: c.floorH, cut: b.floorCut, shift: b.floorShift)
            }
            if b.ceilLook == nil {
                segments[i].ceilLook = edgeLook(h: b.ceilH, prev: a.ceilH, next: c.ceilH, cut: b.ceilCut, shift: b.ceilShift)
            }
        }
        for i in 1..<(segments.count - 2) {
            let b = segments[i], c = segments[i + 1]
            if var look = b.floorLook, !look.notchDone, let next = c.floorLook {
                if look.isTip && next.isTip {
                    look.notch = notchPoint(h1: b.floorH, h2: c.floorH, cut: b.floorCut, shift: b.floorShift)
                }
                look.notchDone = true
                segments[i].floorLook = look
            }
            if var look = b.ceilLook, !look.notchDone, let next = c.ceilLook {
                if look.isTip && next.isTip {
                    look.notch = notchPoint(h1: b.ceilH, h2: c.ceilH, cut: b.ceilCut, shift: b.ceilShift)
                }
                look.notchDone = true
                segments[i].ceilLook = look
            }
        }
    }

    func rebuildWalls() {
        guard let first = segments.first, let last = segments.last else { return }
        let top = CGMutablePath()
        let bottom = CGMutablePath()

        if sharpEdgesShown {
            updateWallLooks()
            // Start left of the first point, at the height of its drawn point: a valley can move to the right.
            let startX = first.x - WallLook.leftExtension
            let firstTop = size.height - (first.ceilLook?.height ?? first.ceilH)
            let firstBottom = first.floorLook?.height ?? first.floorH
            top.move(to: CGPoint(x: startX, y: size.height + 60))
            top.addLine(to: CGPoint(x: startX, y: firstTop))
            bottom.move(to: CGPoint(x: startX, y: -60))
            bottom.addLine(to: CGPoint(x: startX, y: firstBottom))
            for s in segments {
                // A point without a result yet is drawn at its normal position.
                let c = s.ceilLook, f = s.floorLook
                top.addLine(to: CGPoint(x: s.x + (c?.dx ?? 0), y: size.height - (c?.height ?? s.ceilH)))
                if let n = c?.notch { top.addLine(to: CGPoint(x: s.x + n.x, y: size.height - n.y)) }
                bottom.addLine(to: CGPoint(x: s.x + (f?.dx ?? 0), y: f?.height ?? s.floorH))
                if let n = f?.notch { bottom.addLine(to: CGPoint(x: s.x + n.x, y: n.y)) }
            }
        } else {
            top.move(to: CGPoint(x: first.x, y: size.height + 60))
            bottom.move(to: CGPoint(x: first.x, y: -60))
            for s in segments {
                let t = CGPoint(x: s.x, y: size.height - s.ceilH)
                let b = CGPoint(x: s.x, y: s.floorH)
                top.addLine(to: t)
                bottom.addLine(to: b)
            }
        }
        top.addLine(to: CGPoint(x: last.x, y: size.height + 60))
        bottom.addLine(to: CGPoint(x: last.x, y: -60))
        top.closeSubpath()
        bottom.closeSubpath()

        topWall.path = top
        bottomWall.path = bottom
        // The plain walls show only where a painted piece is not ready yet.
        let isCovered = painted.updateWalls(segments, sharp: sharpEdgesShown, spacing: segmentSpacing)
        topWall.isHidden = isCovered
        bottomWall.isHidden = isCovered
    }
}
