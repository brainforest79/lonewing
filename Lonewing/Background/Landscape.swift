import SpriteKit
import UIKit

// The ridges, drifting squares, stars, beams and speed lines of the background. The elements (sun, moon ...) are in
// their own files (see `BackgroundItem`).
extension GameScene {

    // MARK: - Parallax landscape

    /// Builds the background: faded ridges along the top and bottom (far to near), drifting
    /// squares and soft diagonal light beams. Each ridge repeats seamlessly, so it scrolls forever.
    func buildLandscape() {
        for layer in parallaxLayers { layer.node.removeFromParent() }
        parallaxLayers.removeAll()
        for drifter in drifters { drifter.node.removeFromParent() }
        drifters.removeAll()
        for item in backgroundItems { item.remove() }
        backgroundStyle = BackgroundStyle.current
        squaresShown = BackgroundStyle.showsSquares
        sharpEdgesShown = BackgroundStyle.hasSharpEdges
        for line in speedLines { line.isHidden = backgroundStyle != .classic }

        // (speed factor, vertical factor, ridge height, brightness, wave counts)
        let specs: [(CGFloat, CGFloat, CGFloat, CGFloat, [Int])]
        var peakDistances: [CGFloat] = []   // average distance between two peaks per layer (sharp ridges); CALM has none
        switch backgroundStyle {
        case .classic:
            specs = [
                (0.10, 0.03, 0.34, 0.345, [2, 5, 11]),
                (0.22, 0.06, 0.28, 0.325, [3, 7, 17]),
                (0.38, 0.10, 0.22, 0.30, [4, 9, 23])
            ]
            peakDistances = [52, 64, 66]
        case .calm:
            // Two layers of low, smooth rolling hills.
            specs = [
                (0.08, 0.02, 0.24, 0.30, [1, 2, 3]),
                (0.16, 0.04, 0.17, 0.24, [2, 3, 5])
            ]
        case .nightSky:
            // Dark, sharp peaks that stand out against the sky like silhouettes.
            specs = [
                (0.06, 0.02, 0.36, 0.11, [2, 6, 13, 29]),
                (0.14, 0.04, 0.26, 0.07, [3, 8, 19, 37])
            ]
            peakDistances = [50, 66]
        }
        for isTop in [true, false] {
            for (index, spec) in specs.enumerated() {
                let node = SKShapeNode()
                node.lineWidth = 0
                node.strokeColor = .clear
                // Both looks of the ridge come from the same phases.
                let phases = spec.4.map { _ in CGFloat.random(in: 0..<(2 * .pi)) }
                let oldPath = ridgePath(isTop: isTop, height: size.height * spec.2, waves: spec.4, phases: phases,
                                        jagged: backgroundStyle != .calm)
                let sharpPath = peakDistances.isEmpty ? oldPath
                    : ridgePath(isTop: isTop, height: size.height * spec.2, waves: spec.4, phases: phases,
                                jagged: true, peakDistance: peakDistances[index])
                node.path = sharpEdgesShown ? sharpPath : oldPath
                // Behind the terrain (z 1); nearer layers are drawn later.
                node.zPosition = -0.5 + CGFloat(index) * 0.1
                addChild(node)
                parallaxLayers.append(ParallaxLayer(node: node, speedFactor: spec.0,
                                                    verticalFactor: spec.1, brightness: spec.3,
                                                    sharpPath: sharpPath, oldPath: oldPath,
                                                    away: (isTop ? 1 : -1) * (size.height * spec.2 + 40)))
            }
        }

        // The background elements (no random numbers in them, so the course and the drifters stay the same).
        let layers = BackgroundLayers(scene: self, camera: cam, glowTexture: glowTexture)
        let world = makeBackgroundWorld()
        for item in backgroundItems { item.build(world, in: layers) }
        shipCover = -1   // the edge colors are set again in the next updateShipEdge()

        if backgroundStyle == .calm { return }

        if backgroundStyle == .nightSky {
            // A big, soft moon glow low in the sky; it barely moves.
            let moon = SKSpriteNode(texture: glowTexture, size: CGSize(width: size.height * 1.1, height: size.height * 1.1))
            moon.color = UIColor(hue: 0.62, saturation: 0.25, brightness: 1, alpha: 1)
            moon.colorBlendFactor = 1
            moon.alpha = 0.22
            moon.blendMode = .add
            moon.zPosition = -0.95
            moon.position = CGPoint(x: size.width * 0.7, y: size.height * 0.62)
            addChild(moon)
            drifters.append(Drifter(node: moon, speedFactor: 0.01, baseY: moon.position.y, verticalFactor: 0))

            // Tiny stars, very slow, each twinkling on its own rhythm.
            for _ in 0..<45 {
                let side = CGFloat.random(in: 1.5...3.5)
                let star = SKSpriteNode(color: .white, size: CGSize(width: side, height: side))
                star.alpha = CGFloat.random(in: 0.3...0.8)
                star.zPosition = -0.8
                let y = CGFloat.random(in: 0...size.height)
                star.position = CGPoint(x: CGFloat.random(in: 0...size.width), y: y)
                star.run(.repeatForever(.sequence([
                    .fadeAlpha(to: 0.15, duration: Double.random(in: 1.2...3)),
                    .fadeAlpha(to: 0.8, duration: Double.random(in: 1.2...3))
                ])))
                addChild(star)
                let factor = 0.02 + 0.08 * side / 3.5
                drifters.append(Drifter(node: star, speedFactor: factor, baseY: y, verticalFactor: factor * 0.3))
            }
            return
        }

        // A big pale crescent, very slow, like a huge planet ring far behind everything.
        let crescent = SKSpriteNode(texture: GameScene.makeCrescentTexture(), size: CGSize(width: size.height * 2.4, height: size.height * 2.4))
        crescent.alpha = 0.11
        crescent.zPosition = -0.95
        crescent.position = CGPoint(x: size.width * CGFloat.random(in: 0.2...0.6), y: size.height * 0.75)
        addChild(crescent)
        drifters.append(Drifter(node: crescent, speedFactor: 0.03, baseY: crescent.position.y, verticalFactor: 0.01))

        // Tilted pale slabs: wide, faint and very slow.
        for _ in 0..<2 {
            let beam = SKSpriteNode(color: .white, size: CGSize(width: size.width * CGFloat.random(in: 0.12...0.2),
                                                                  height: size.height * 2.5))
            beam.zRotation = 0.55
            beam.alpha = CGFloat.random(in: 0.05...0.09)
            beam.zPosition = -0.9
            beam.position = CGPoint(x: CGFloat.random(in: 0...size.width), y: size.height / 2)
            addChild(beam)
            drifters.append(Drifter(node: beam, speedFactor: 0.04, baseY: size.height / 2, verticalFactor: 0))
        }

        // Drifting squares and diamonds: bigger ones are "closer", so they move faster.
        for _ in 0..<26 {
            let side = CGFloat.random(in: 6...30)
            let square = SKSpriteNode(color: .white, size: CGSize(width: side, height: side))
            square.zRotation = Bool.random() ? 0 : .pi / 4
            square.alpha = 0.08 + 0.22 * side / 30
            square.zPosition = -0.8
            let y = CGFloat.random(in: 0...size.height)
            square.position = CGPoint(x: CGFloat.random(in: 0...size.width), y: y)
            square.isHidden = !squaresShown
            addChild(square)
            let factor = 0.12 + 0.5 * side / 30
            drifters.append(Drifter(node: square, speedFactor: factor, baseY: y, verticalFactor: factor * 0.3, isSquare: true))
        }
    }

    /// A small white square, used for flat particles (tinted by the emitter's color).
    /// A thick pale arc (the lower part of a ring), cut off at both ends.
    private static func makeCrescentTexture(size: CGFloat = 512) -> SKTexture {
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { context in
            UIColor.white.setStroke()
            let path = UIBezierPath(arcCenter: CGPoint(x: size / 2, y: size / 2), radius: size * 0.38,
                                    startAngle: 0.05 * .pi, endAngle: 0.95 * .pi, clockwise: true)
            path.lineWidth = size * 0.1
            path.lineCapStyle = .butt
            path.stroke()
        }
        return SKTexture(image: image)
    }

    /// A ridge line two screen-widths long whose second half repeats the first.
    /// With `peakDistance` (the average distance between two peaks) and `jagged`, the ridge is made of straight lines
    /// between a few corner points; otherwise it is the old wave.
    private func ridgePath(isTop: Bool, height: CGFloat, waves: [Int], phases: [CGFloat], jagged: Bool = false,
                           peakDistance: CGFloat? = nil) -> CGPath {
        let width = size.width
        if jagged, let peakDistance, waves.count >= 2, phases.count >= 2 {
            return sharpRidgePath(isTop: isTop, height: height, waves: waves, phases: phases, peakDistance: peakDistance)
        }
        let overscan: CGFloat = 400   // extra fill so vertical parallax never shows a gap
        let edge = isTop ? size.height : 0
        let sign: CGFloat = isTop ? -1 : 1

        func ridgeY(_ x: CGFloat) -> CGFloat {
            var sum: CGFloat = 0
            for (i, k) in waves.enumerated() {
                let amplitude = 1 / CGFloat(i + 1)
                sum += amplitude * sin(2 * .pi * CGFloat(k) * x / width + phases[i])
            }
            // Jagged ridges get a small zigzag on top; the period divides the width, so the ridge repeats.
            if jagged {
                let period = width / (width / 44).rounded()
                let phase = x.truncatingRemainder(dividingBy: period) / period
                sum += 0.5 * (abs(phase - 0.5) * 4 - 1)
            }
            // Map roughly -1.8...1.8 to 0...height.
            let normalized = min(max((sum + 1.8) / 3.6, 0), 1)
            return edge + sign * height * normalized
        }

        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: edge - sign * overscan))
        var x: CGFloat = 0
        while x <= width * 2 {
            path.addLine(to: CGPoint(x: x, y: ridgeY(x)))
            x += 6
        }
        path.addLine(to: CGPoint(x: width * 2, y: edge - sign * overscan))
        path.closeSubpath()
        return path
    }

    /// The sharp ridge: peaks, valleys and some broken shoulders, joined by straight lines. The points for one width are
    /// used again + width, plus one peak before and one after, so the path covers 0 to 2 widths and repeats without a jump.
    private func sharpRidgePath(isTop: Bool, height: CGFloat, waves: [Int], phases: [CGFloat],
                                peakDistance: CGFloat) -> CGPath {
        let width = size.width
        let overscan: CGFloat = 400   // extra fill so vertical parallax never shows a gap
        let edge = isTop ? size.height : 0
        let sign: CGFloat = isTop ? -1 : 1
        let n = max(1, Int((width / peakDistance).rounded()))
        let step = width / CGFloat(n)

        func env(_ x: CGFloat) -> CGFloat {
            let a = sin(2 * .pi * CGFloat(waves[0]) * x / width + phases[0])
            let b = sin(2 * .pi * CGFloat(waves[1]) * x / width + phases[1])
            return min(max((a + 0.5 * b + 1.5) / 3, 0), 1)
        }

        var base: [(CGFloat, CGFloat)] = []   // for i in 0..<n
        var before: [(CGFloat, CGFloat)] = [] // the last peak of the width, one width to the left
        var after: [(CGFloat, CGFloat)] = []  // the first peak of the width, two widths to the right
        for i in 0..<n {
            let px = (CGFloat(i) + 0.3 + .random(in: -0.15...0.15)) * step
            let p = min(max(0.30 + 0.62 * env(px) + .random(in: -0.2...0.2), 0.18), 1)
            let vx = (CGFloat(i) + 0.85 + .random(in: -0.08...0.08)) * step
            let v = p * .random(in: 0.12...0.42)
            var pts: [(CGFloat, CGFloat)] = [(px, p)]
            if Double.random(in: 0..<1) < 0.6 {
                let t = CGFloat.random(in: 0.35...0.60)
                let sx = px + (vx - px) * t
                let b = p + (v - p) * t
                pts.append((sx - 0.05 * step, b - 0.10 * p))
                pts.append((sx + 0.06 * step, b + 0.02 * p))
            }
            pts.append((vx, v))
            if i == n - 1 { before = pts.map { ($0.0 - width, $0.1) } }
            if i == 0 { after = pts.map { ($0.0 + 2 * width, $0.1) } }
            base.append(contentsOf: pts)
        }
        let one = base
        let all = before + one + one.map { ($0.0 + width, $0.1) } + after

        let path = CGMutablePath()
        path.move(to: CGPoint(x: all[0].0, y: edge - sign * overscan))
        for pt in all {
            path.addLine(to: CGPoint(x: pt.0, y: edge + sign * height * pt.1))
        }
        path.addLine(to: CGPoint(x: all[all.count - 1].0, y: edge - sign * overscan))
        path.closeSubpath()
        return path
    }

    func updateParallax(scrolled: CGFloat) {
        let width = size.width
        guard width > 1 else { return }
        // Looking up or down shifts far layers a little and near layers more.
        let shipOffset = ship.position.y - size.height / 2
        // The painted look has its own sky and ridges. BLACKOUT and ECLIPSE keep their own look.
        painted.setActive(paintedShown && mode != .blackout && mode != .eclipse, in: self)
        // The ridges leave the screen while the space debris passes.
        let away = debrisPassage?.ridgesAway(at: runTime) ?? 0
        painted.updateBackground(scrolled: scrolled, shipY: ship.position.y, away: away)
        for layer in parallaxLayers { layer.node.isHidden = painted.isActive }
        for drifter in drifters { drifter.node.isHidden = painted.isActive || (drifter.isSquare && !squaresShown) }
        for i in parallaxLayers.indices {
            parallaxLayers[i].offset = (parallaxLayers[i].offset + scrolled * parallaxLayers[i].speedFactor)
                .truncatingRemainder(dividingBy: width)
            parallaxLayers[i].node.position = CGPoint(x: -parallaxLayers[i].offset,
                                                      y: -shipOffset * parallaxLayers[i].verticalFactor + away * parallaxLayers[i].away)
        }
        for drifter in drifters {
            let node = drifter.node
            node.position.x -= scrolled * drifter.speedFactor
            node.position.y = drifter.baseY - shipOffset * drifter.verticalFactor
            // Wrap around once fully off the left edge.
            let margin = max(node.size.width, node.size.height) + 40
            if node.position.x < -margin { node.position.x = size.width + margin }
        }
    }

    // MARK: - Effects

    func updateSpeedLines(speed: CGFloat, dt: CGFloat) {
        let alpha = 0.12 + 0.5 * progress
        for line in speedLines {
            let factor = line.userData?["factor"] as? CGFloat ?? 1.5
            line.position.x -= speed * factor * dt
            line.alpha = alpha
            // Blackout: above the dark layer (3.5) so the darkness does not dim them, still under the ship.
            line.zPosition = isBlackout ? 3.6 : -1
            line.size.width = (30 + 90 * progress) * (1 + boost)   // boost: up to 2 times longer
            if line.position.x < -line.size.width {
                line.position = CGPoint(x: size.width + CGFloat.random(in: 0...200),
                                        y: CGFloat.random(in: 0...size.height))
            }
        }
    }
}
