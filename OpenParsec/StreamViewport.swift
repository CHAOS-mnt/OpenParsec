import Foundation
import CoreGraphics

// Fold frames are in the containing view's coordinate space, just like reservedRegions.
enum StreamViewport {
    static func frame(in bounds: CGRect, folds: [CGRect]) -> CGRect {
        guard bounds.width > 0, bounds.height > 0 else { return bounds }
        let cuts = folds.filter { fold in
            !fold.isNull && !fold.isInfinite && fold.width > fold.height && fold.height > 0 &&
            fold.minX < bounds.midX && fold.maxX > bounds.midX &&
            fold.minY > bounds.minY && fold.maxY < bounds.maxY
        }
        guard let fold = cuts.min(by: { $0.minY < $1.minY }) else { return bounds }
        return CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: fold.minY - bounds.minY)
    }
}
