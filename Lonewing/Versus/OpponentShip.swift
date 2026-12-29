import SpriteKit
import UIKit

/// One opponent: its node and the last positions that were received (the last second).
final class OpponentShip {
    let slot: Int
    let color: UIColor
    let container = SKNode()
    let shape: SKShapeNode
    var times: [Double] = []
    var ys: [CGFloat] = []
    var lastY: CGFloat?

    init(_ opponent: VersusOpponent) {
        slot = opponent.slot
        color = opponent.color
        shape = SKShapeNode(path: opponent.ship.path(scale: 1))
        shape.strokeColor = opponent.color
        shape.fillColor = opponent.color.withAlphaComponent(0.12)
        shape.lineWidth = 1.5
        shape.glowWidth = 0
        shape.alpha = 0.55
        container.addChild(shape)
        let label = SKLabelNode(fontNamed: "Menlo")
        label.text = opponent.name
        label.fontSize = 9
        label.fontColor = opponent.color
        label.alpha = 0.6
        label.verticalAlignmentMode = .bottom
        label.horizontalAlignmentMode = .center
        label.position = CGPoint(x: 0, y: 16)
        container.addChild(label)
        container.zPosition = 4.5   // below the ship of the player
        container.isHidden = true   // until the first position arrives
    }

    /// The height at a time: interpolated between the two samples around it, the last one if there is no newer one.
    func y(at time: Double) -> CGFloat? {
        guard let lastTime = times.last, let lastY = ys.last else { return nil }
        if time >= lastTime { return lastY }
        guard let firstTime = times.first, time > firstTime else { return ys.first }
        var i = times.count - 1
        while i > 0, times[i - 1] > time { i -= 1 }   // times[i-1] <= time < times[i]
        let a = times[i - 1], b = times[i]
        let f = b > a ? CGFloat((time - a) / (b - a)) : 1
        return ys[i - 1] + (ys[i] - ys[i - 1]) * f
    }
}
