import SpriteKit
import UIKit

/// The band of CHEVRON: one shape node per panel (and per rear part), made once. Only the paths change.
final class ShipBand: SKNode {
    private struct Piece {
        let node: SKShapeNode
        let from: CGFloat, to: CGFloat, start: CGFloat
    }
    private var pieces: [Piece] = []
    private let scaleFactor: CGFloat
    private var lastPhase: CGFloat?

    init(scale: CGFloat) {
        scaleFactor = scale
        super.init()
        func color(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        func makeNode(_ hex: UInt32) -> SKShapeNode {
            let node = SKShapeNode()
            node.fillColor = color(hex)
            node.strokeColor = .clear
            node.lineWidth = 0
            node.zPosition = CGFloat(children.count + 1) * 0.01
            addChild(node)
            return node
        }
        for panel in Ship.bandPanels {
            pieces.append(Piece(node: makeNode(panel.color), from: panel.from, to: panel.to, start: 0))
            if let rear = panel.rearColor {
                pieces.append(Piece(node: makeNode(rear), from: panel.from, to: panel.to, start: panel.rearStart))
            }
        }
        let edge = makeNode(Ship.bandEdge.color)
        let path = CGMutablePath()
        path.addLines(between: Ship.bandEdge.points.map { CGPoint(x: $0.x * scale, y: $0.y * scale) })
        path.closeSubpath()
        edge.path = path
        update(phase: 0)
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Rolls the band to `phase` (radians). Does nothing if the phase barely changed.
    func update(phase: CGFloat) {
        if let last = lastPhase, abs(phase - last) < 0.002 { return }
        lastPhase = phase
        for piece in pieces {
            let path = Ship.bandPath(from: piece.from, to: piece.to, start: piece.start, end: 1,
                                     phase: phase, scale: scaleFactor)
            piece.node.path = path
            piece.node.isHidden = path == nil
        }
    }
}

/// The paint of a ship with rolling red parts (see ShipPaint.swift). It keeps its nodes and only changes their
/// paths and colors when the ship rolls.
final class ShipPaintNode: SKNode {
    private let paint: ShipPaint
    private let scaleFactor: CGFloat
    private var nodes: [SKShapeNode] = []
    private var lastPhase: CGFloat?

    init(paint: ShipPaint, scale: CGFloat) {
        self.paint = paint
        scaleFactor = scale
        super.init()
        update(phase: 0)
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Rolls the paint to `phase` (radians). Does nothing if the phase barely changed.
    func update(phase: CGFloat) {
        if let last = lastPhase, abs(phase - last) < 0.002 { return }
        lastPhase = phase
        let shapes = paint.shapes(phase: phase, scale: scaleFactor)
        while nodes.count < shapes.count {
            let node = SKShapeNode()
            node.strokeColor = .clear
            node.lineWidth = 0
            node.zPosition = CGFloat(nodes.count + 1) * 0.005   // the later layer is on top
            addChild(node)
            nodes.append(node)
        }
        for (i, node) in nodes.enumerated() {
            guard i < shapes.count else { node.isHidden = true; continue }
            let hex = shapes[i].color
            node.isHidden = false
            node.path = shapes[i].path
            node.fillColor = UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                                     blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }
}
