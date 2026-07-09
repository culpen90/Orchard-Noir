import CoreGraphics
import SpriteKit

enum PhysicsCategory {
    static let player: UInt32 = 1 << 0
    static let vehicle: UInt32 = 1 << 1
    static let pedestrian: UInt32 = 1 << 2
    static let projectile: UInt32 = 1 << 3
    static let building: UInt32 = 1 << 4
    static let police: UInt32 = 1 << 5
    static let pickup: UInt32 = 1 << 6
    static let worldEdge: UInt32 = 1 << 7
}

enum GameLayer {
    static let ground: CGFloat = 0
    static let roads: CGFloat = 5
    static let props: CGFloat = 20
    static let actors: CGFloat = 50
    static let effects: CGFloat = 80
    static let hud: CGFloat = 1_000
}

struct WorldConfig {
    static let size = CGSize(width: 4_800, height: 4_800)
    static let halfWidth = size.width / 2
    static let halfHeight = size.height / 2
    static let roadWidth: CGFloat = 190
    static let blockSize: CGFloat = 610
}

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

extension CGFloat {
    static func clamped(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, lower), upper)
    }
}

extension CGVector {
    var length: CGFloat { sqrt(dx * dx + dy * dy) }

    var normalized: CGVector {
        let magnitude = length
        guard magnitude > 0.0001 else { return .zero }
        return CGVector(dx: dx / magnitude, dy: dy / magnitude)
    }

    static func +(lhs: CGVector, rhs: CGVector) -> CGVector {
        CGVector(dx: lhs.dx + rhs.dx, dy: lhs.dy + rhs.dy)
    }

    static func *(lhs: CGVector, rhs: CGFloat) -> CGVector {
        CGVector(dx: lhs.dx * rhs, dy: lhs.dy * rhs)
    }
}

extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        hypot(other.x - x, other.y - y)
    }

    static func +(lhs: CGPoint, rhs: CGVector) -> CGPoint {
        CGPoint(x: lhs.x + rhs.dx, y: lhs.y + rhs.dy)
    }

    static func -(lhs: CGPoint, rhs: CGPoint) -> CGVector {
        CGVector(dx: lhs.x - rhs.x, dy: lhs.y - rhs.y)
    }
}
