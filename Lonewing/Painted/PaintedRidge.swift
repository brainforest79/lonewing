import Foundation
import UIKit

/// The painted ridges behind the tunnel: three at the bottom and three at the top, far to near.
enum PaintedRidge {
    struct Spec {
        let speedFactor: CGFloat      // fraction of the scroll speed
        let verticalFactor: CGFloat   // how much the ridge follows the ship's height
        let height: CGFloat           // part of the screen height
        let peakDistance: CGFloat     // average distance between two peaks
    }
    /// The same speeds as the ridges of the BUSY background.
    static let specs = [Spec(speedFactor: 0.10, verticalFactor: 0.03, height: 0.36, peakDistance: 60),
                        Spec(speedFactor: 0.22, verticalFactor: 0.06, height: 0.29, peakDistance: 72),
                        Spec(speedFactor: 0.38, verticalFactor: 0.10, height: 0.22, peakDistance: 84)]
    /// The picture goes this far past the screen edge, because the ridge moves up and down with the ship.
    static let margin: CGFloat = 40

    static func pictureHeight(_ spec: Spec, top: Bool, size: CGSize) -> CGFloat {
        margin + size.height * spec.height * (top ? 0.75 : 1) + 4
    }

    /// Draws one ridge, one screen wide. The left and right side fit together, so it can scroll forever.
    static func draw(_ c: CGContext, spec: Spec, index: Int, top: Bool, size: CGSize) {
        let count = max(3, Int((size.width / spec.peakDistance).rounded())) * 2
        let spacing = size.width / CGFloat(count)
        let points = PaintedArt.ridgePoints(count: count, height: size.height * spec.height * (top ? 0.75 : 1),
                                            base: margin, spacing: spacing, seed: UInt64(index * 2 + (top ? 1 : 0) + 11))
        // Three more points on each side come from the other end.
        let row = (-3...(count + 3)).map { points[(($0 % count) + count) % count] }
        let cells = max(1, Int((size.width / 70).rounded()))
        PaintedArt.drawWall(c, points: row, firstIndex: -3, spacing: spacing,
                            rect: CGRect(x: 0, y: 0, width: size.width, height: pictureHeight(spec, top: top, size: size)),
                            ceiling: top, scale: 0.8, noiseCell: size.width / CGFloat(cells), noisePeriod: cells)
    }
}
