import CoreGraphics
import SpriteKit

enum PedestrianRole: Sendable {
    case civilian
    case officer
}

enum PedestrianState: Sendable {
    case idle
    case walking
    case fleeing
    case pursuing
    case down
}

enum PickupKind: Sendable {
    case health
    case armor
    case cash
}

@MainActor
final class PlayerNode: SKNode {
    static let maxHealth: CGFloat = 100
    static let maxArmor: CGFloat = 100

    var health: CGFloat = maxHealth
    var armor: CGFloat = 35
    var velocity: CGVector = .zero {
        didSet { physicsBody?.velocity = velocity }
    }
    var facingAngle: CGFloat = 0 {
        didSet { zRotation = facingAngle }
    }
    var isInVehicle = false {
        didSet { updateVehicleState() }
    }

    var isDefeated: Bool { health <= 0 }
    var facingVector: CGVector {
        CGVector(dx: -sin(facingAngle), dy: cos(facingAngle))
    }

    private let artwork = SKNode()
    private let statusRing = SKShapeNode(circleOfRadius: 18)

    override init() {
        super.init()

        name = "player"
        zPosition = GameLayer.actors + 4
        buildArtwork()

        let body = SKPhysicsBody(circleOfRadius: 13)
        body.affectedByGravity = false
        body.allowsRotation = false
        body.linearDamping = 8
        body.friction = 0.35
        body.restitution = 0.05
        body.categoryBitMask = PhysicsCategory.player
        body.collisionBitMask = PhysicsCategory.vehicle
            | PhysicsCategory.pedestrian
            | PhysicsCategory.building
            | PhysicsCategory.worldEdge
        body.contactTestBitMask = PhysicsCategory.projectile
            | PhysicsCategory.pickup
            | PhysicsCategory.vehicle
        physicsBody = body
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setMovement(direction: CGVector, speed: CGFloat) {
        let heading = direction.normalized
        guard heading.length > 0 else {
            stopMoving()
            return
        }

        facingAngle = atan2(heading.dy, heading.dx) - .pi / 2
        velocity = heading * max(0, speed)
    }

    func stopMoving() {
        velocity = .zero
    }

    @discardableResult
    func applyDamage(_ amount: CGFloat) -> Bool {
        guard amount > 0, !isDefeated else { return isDefeated }

        let absorbed = min(armor, amount)
        armor -= absorbed
        health = max(0, health - (amount - absorbed))
        refreshStatusAppearance()
        return isDefeated
    }

    func heal(_ amount: CGFloat) {
        guard amount > 0 else { return }
        health = min(Self.maxHealth, health + amount)
        refreshStatusAppearance()
    }

    func addArmor(_ amount: CGFloat) {
        guard amount > 0 else { return }
        armor = min(Self.maxArmor, armor + amount)
        refreshStatusAppearance()
    }

    private func buildArtwork() {
        let shadow = SKShapeNode(ellipseOf: CGSize(width: 34, height: 25))
        shadow.fillColor = SKColor.black.withAlphaComponent(0.28)
        shadow.strokeColor = .clear
        shadow.position = CGPoint(x: -2, y: -2)
        shadow.zPosition = -2
        artwork.addChild(shadow)

        statusRing.fillColor = .clear
        statusRing.strokeColor = SKColor(
            calibratedRed: 0.25,
            green: 0.88,
            blue: 0.78,
            alpha: 0.65
        )
        statusRing.lineWidth = 1.5
        statusRing.glowWidth = 2
        statusRing.zPosition = -1
        artwork.addChild(statusRing)

        let coat = SKShapeNode(rectOf: CGSize(width: 24, height: 20), cornerRadius: 7)
        coat.fillColor = SKColor(
            calibratedRed: 0.18,
            green: 0.21,
            blue: 0.27,
            alpha: 1
        )
        coat.strokeColor = SKColor(
            calibratedRed: 0.52,
            green: 0.20,
            blue: 0.23,
            alpha: 1
        )
        coat.lineWidth = 2
        artwork.addChild(coat)

        let shirt = SKShapeNode(rectOf: CGSize(width: 10, height: 17), cornerRadius: 3)
        shirt.fillColor = SKColor(
            calibratedRed: 0.62,
            green: 0.13,
            blue: 0.17,
            alpha: 1
        )
        shirt.strokeColor = .clear
        shirt.position.x = 2
        coat.addChild(shirt)

        for side: CGFloat in [-1, 1] {
            let arm = SKShapeNode(rectOf: CGSize(width: 14, height: 5), cornerRadius: 2.5)
            arm.fillColor = coat.fillColor
            arm.strokeColor = .clear
            arm.position = CGPoint(x: side * 12, y: 1)
            arm.zRotation = .pi / 2 - side * 0.12
            artwork.addChild(arm)
        }

        let head = SKShapeNode(circleOfRadius: 7)
        head.fillColor = SKColor(
            calibratedRed: 0.78,
            green: 0.57,
            blue: 0.43,
            alpha: 1
        )
        head.strokeColor = SKColor.black.withAlphaComponent(0.55)
        head.lineWidth = 1.5
        head.position.y = 11
        artwork.addChild(head)

        let hair = SKShapeNode(rectOf: CGSize(width: 5, height: 10), cornerRadius: 2)
        hair.fillColor = SKColor(
            calibratedRed: 0.08,
            green: 0.07,
            blue: 0.07,
            alpha: 1
        )
        hair.strokeColor = .clear
        hair.position.y = -4.5
        head.addChild(hair)

        let weapon = SKShapeNode(rectOf: CGSize(width: 18, height: 3), cornerRadius: 1.5)
        weapon.fillColor = SKColor(
            calibratedRed: 0.16,
            green: 0.18,
            blue: 0.19,
            alpha: 1
        )
        weapon.strokeColor = SKColor.white.withAlphaComponent(0.25)
        weapon.lineWidth = 0.8
        weapon.position = CGPoint(x: -9, y: 11)
        weapon.zRotation = .pi / 2 + 0.08
        artwork.addChild(weapon)

        addChild(artwork)
    }

    private func refreshStatusAppearance() {
        if isDefeated {
            artwork.alpha = 0.35
            statusRing.strokeColor = SKColor.red.withAlphaComponent(0.65)
            stopMoving()
        } else {
            artwork.alpha = isInVehicle ? 0 : 1
            statusRing.strokeColor = armor > 0
                ? SKColor(calibratedRed: 0.25, green: 0.88, blue: 0.78, alpha: 0.65)
                : SKColor.white.withAlphaComponent(0.35)
        }
    }

    private func updateVehicleState() {
        artwork.alpha = isInVehicle ? 0 : (isDefeated ? 0.35 : 1)

        if isInVehicle {
            physicsBody?.categoryBitMask = 0
            physicsBody?.collisionBitMask = 0
            physicsBody?.contactTestBitMask = 0
            physicsBody?.velocity = .zero
        } else {
            physicsBody?.categoryBitMask = PhysicsCategory.player
            physicsBody?.collisionBitMask = PhysicsCategory.vehicle
                | PhysicsCategory.pedestrian
                | PhysicsCategory.building
                | PhysicsCategory.worldEdge
            physicsBody?.contactTestBitMask = PhysicsCategory.projectile
                | PhysicsCategory.pickup
                | PhysicsCategory.vehicle
            physicsBody?.velocity = velocity
        }
    }
}

@MainActor
final class VehicleNode: SKNode {
    let isPolice: Bool
    let maxSpeed: CGFloat
    let acceleration: CGFloat
    let turnRate: CGFloat

    var handling: CGFloat { turnRate }
    var currentSpeed: CGFloat { velocity.length }
    var isDestroyed: Bool { health <= 0 }

    var velocity: CGVector = .zero {
        didSet {
            let magnitude = velocity.length
            if magnitude > maxSpeed {
                velocity = velocity.normalized * maxSpeed
                return
            }
            physicsBody?.velocity = velocity
        }
    }
    var health: CGFloat
    var occupied = false {
        didSet { updateAppearance() }
    }

    private let bodyColor: SKColor
    private let chassis = SKShapeNode(rectOf: CGSize(width: 34, height: 70), cornerRadius: 10)
    private let cabin = SKShapeNode(rectOf: CGSize(width: 28, height: 31), cornerRadius: 7)
    private let occupiedMarker = SKShapeNode(circleOfRadius: 3)
    private let damageOverlay = SKShapeNode(rectOf: CGSize(width: 31, height: 67), cornerRadius: 9)

    init(color: SKColor, isPolice: Bool = false) {
        self.bodyColor = color
        self.isPolice = isPolice
        self.maxSpeed = isPolice ? 430 : 365
        self.acceleration = isPolice ? 560 : 475
        self.turnRate = isPolice ? 2.7 : 2.35
        self.health = isPolice ? 180 : 135
        super.init()

        name = isPolice ? "policeVehicle" : "vehicle"
        zPosition = GameLayer.actors + 1
        buildArtwork()

        let body = SKPhysicsBody(rectangleOf: CGSize(width: 31, height: 67))
        body.affectedByGravity = false
        body.allowsRotation = false
        body.mass = 3.4
        body.linearDamping = 1.4
        body.angularDamping = 8
        body.friction = 0.55
        body.restitution = 0.2
        body.categoryBitMask = PhysicsCategory.vehicle
            | (isPolice ? PhysicsCategory.police : 0)
        body.collisionBitMask = PhysicsCategory.player
            | PhysicsCategory.vehicle
            | PhysicsCategory.pedestrian
            | PhysicsCategory.building
            | PhysicsCategory.worldEdge
        body.contactTestBitMask = PhysicsCategory.projectile
            | PhysicsCategory.player
            | PhysicsCategory.pedestrian
        physicsBody = body
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func drive(throttle: CGFloat, steering: CGFloat, deltaTime: TimeInterval) {
        guard !isDestroyed, deltaTime > 0 else {
            brake(strength: 1, deltaTime: deltaTime)
            return
        }

        let throttleInput = CGFloat.clamped(throttle, -1, 1)
        let steeringInput = CGFloat.clamped(steering, -1, 1)
        let seconds = CGFloat(deltaTime)
        let speedRatio = min(1, max(0.18, currentSpeed / maxSpeed))

        zRotation += steeringInput * turnRate * speedRatio * seconds
        let forward = CGVector(dx: -sin(zRotation), dy: cos(zRotation))
        velocity = velocity + forward * (throttleInput * acceleration * seconds)

        if abs(throttleInput) < 0.05 {
            let coast = max(0, 1 - 1.8 * seconds)
            velocity = velocity * coast
        }
    }

    func brake(strength: CGFloat = 1, deltaTime: TimeInterval) {
        let amount = CGFloat.clamped(strength, 0, 1)
        let retention = max(0, 1 - amount * 5.5 * CGFloat(max(0, deltaTime)))
        velocity = velocity * retention
    }

    func stop() {
        velocity = .zero
    }

    @discardableResult
    func applyDamage(_ amount: CGFloat) -> Bool {
        guard amount > 0, !isDestroyed else { return isDestroyed }
        health = max(0, health - amount)
        updateAppearance()
        if isDestroyed { stop() }
        return isDestroyed
    }

    func updateAppearance() {
        chassis.fillColor = isDestroyed ? SKColor.darkGray : bodyColor
        chassis.strokeColor = occupied
            ? SKColor(calibratedRed: 0.35, green: 1, blue: 0.74, alpha: 1)
            : SKColor.black.withAlphaComponent(0.7)
        chassis.glowWidth = occupied && !isDestroyed ? 2 : 0
        cabin.fillColor = isDestroyed
            ? SKColor.black.withAlphaComponent(0.8)
            : SKColor(calibratedRed: 0.08, green: 0.14, blue: 0.18, alpha: 0.94)
        occupiedMarker.isHidden = !occupied || isDestroyed
        damageOverlay.alpha = CGFloat.clamped((90 - health) / 110, 0, 0.55)
    }

    private func buildArtwork() {
        let shadow = SKShapeNode(ellipseOf: CGSize(width: 43, height: 80))
        shadow.fillColor = SKColor.black.withAlphaComponent(0.32)
        shadow.strokeColor = .clear
        shadow.position = CGPoint(x: -3, y: -3)
        shadow.zPosition = -4
        addChild(shadow)

        for x: CGFloat in [-18, 18] {
            for y: CGFloat in [-22, 22] {
                let tire = SKShapeNode(rectOf: CGSize(width: 7, height: 17), cornerRadius: 2)
                tire.fillColor = SKColor(calibratedWhite: 0.055, alpha: 1)
                tire.strokeColor = SKColor(calibratedWhite: 0.3, alpha: 1)
                tire.lineWidth = 0.8
                tire.position = CGPoint(x: x, y: y)
                tire.zPosition = -1
                addChild(tire)
            }
        }

        chassis.fillColor = bodyColor
        chassis.strokeColor = SKColor.black.withAlphaComponent(0.7)
        chassis.lineWidth = 2.5
        addChild(chassis)

        let hoodStripe = SKShapeNode(rectOf: CGSize(width: 23, height: 17), cornerRadius: 4)
        hoodStripe.fillColor = SKColor.white.withAlphaComponent(isPolice ? 0.82 : 0.1)
        hoodStripe.strokeColor = .clear
        hoodStripe.position.y = 23
        chassis.addChild(hoodStripe)

        cabin.fillColor = SKColor(
            calibratedRed: 0.08,
            green: 0.14,
            blue: 0.18,
            alpha: 0.94
        )
        cabin.strokeColor = SKColor.white.withAlphaComponent(0.32)
        cabin.lineWidth = 1.4
        cabin.position.y = -4
        chassis.addChild(cabin)

        let roofReflection = SKShapeNode(rectOf: CGSize(width: 2, height: 21), cornerRadius: 1)
        roofReflection.fillColor = SKColor.white.withAlphaComponent(0.2)
        roofReflection.strokeColor = .clear
        roofReflection.position = CGPoint(x: -7, y: 2)
        cabin.addChild(roofReflection)

        for x: CGFloat in [-10, 10] {
            let headlight = SKShapeNode(circleOfRadius: 3)
            headlight.fillColor = SKColor(
                calibratedRed: 1,
                green: 0.88,
                blue: 0.52,
                alpha: 1
            )
            headlight.strokeColor = .clear
            headlight.glowWidth = 2
            headlight.position = CGPoint(x: x, y: 34)
            chassis.addChild(headlight)

            let tailLight = SKShapeNode(rectOf: CGSize(width: 6, height: 3), cornerRadius: 1.5)
            tailLight.fillColor = SKColor(
                calibratedRed: 0.95,
                green: 0.08,
                blue: 0.08,
                alpha: 1
            )
            tailLight.strokeColor = .clear
            tailLight.position = CGPoint(x: x, y: -34)
            chassis.addChild(tailLight)
        }

        occupiedMarker.fillColor = SKColor(
            calibratedRed: 0.35,
            green: 1,
            blue: 0.74,
            alpha: 1
        )
        occupiedMarker.strokeColor = .clear
        occupiedMarker.glowWidth = 3
        occupiedMarker.position = CGPoint(x: 0, y: -4)
        occupiedMarker.zPosition = 5
        occupiedMarker.isHidden = true
        chassis.addChild(occupiedMarker)

        damageOverlay.fillColor = SKColor.black
        damageOverlay.strokeColor = .clear
        damageOverlay.alpha = 0
        damageOverlay.zPosition = 8
        chassis.addChild(damageOverlay)

        if isPolice { buildPoliceLights() }
    }

    private func buildPoliceLights() {
        let lightBar = SKShapeNode(rectOf: CGSize(width: 25, height: 9), cornerRadius: 2)
        lightBar.fillColor = SKColor(calibratedWhite: 0.12, alpha: 1)
        lightBar.strokeColor = SKColor.white.withAlphaComponent(0.4)
        lightBar.lineWidth = 1
        lightBar.position.y = -4
        lightBar.zPosition = 10
        addChild(lightBar)

        let red = SKShapeNode(rectOf: CGSize(width: 10, height: 7), cornerRadius: 2)
        red.fillColor = SKColor(calibratedRed: 1, green: 0.08, blue: 0.12, alpha: 1)
        red.strokeColor = .clear
        red.position.x = -6
        red.glowWidth = 4
        lightBar.addChild(red)

        let blue = SKShapeNode(rectOf: CGSize(width: 10, height: 7), cornerRadius: 2)
        blue.fillColor = SKColor(calibratedRed: 0.08, green: 0.38, blue: 1, alpha: 1)
        blue.strokeColor = .clear
        blue.position.x = 6
        blue.glowWidth = 4
        blue.alpha = 0.25
        lightBar.addChild(blue)

        let redFlash = SKAction.sequence([
            .fadeAlpha(to: 0.25, duration: 0.14),
            .fadeAlpha(to: 1, duration: 0.14)
        ])
        // Keep the opposite phase explicit: repeating a reversed sequence can wedge SpriteKit.
        let blueFlash = SKAction.sequence([
            .fadeAlpha(to: 1, duration: 0.14),
            .fadeAlpha(to: 0.25, duration: 0.14)
        ])
        red.run(.repeatForever(redFlash))
        blue.run(.repeatForever(blueFlash))
    }
}

@MainActor
final class PedestrianNode: SKNode {
    typealias Role = PedestrianRole
    typealias State = PedestrianState

    let role: Role
    var state: State = .idle {
        didSet { updateStateAppearance() }
    }
    var velocity: CGVector = .zero {
        didSet {
            physicsBody?.velocity = velocity
            if velocity.length > 0.5, state != .down {
                zRotation = atan2(velocity.dy, velocity.dx) - .pi / 2
            }
        }
    }
    var health: CGFloat

    var isDefeated: Bool { health <= 0 || state == .down }
    var preferredSpeed: CGFloat {
        switch state {
        case .idle, .down: 0
        case .walking: role == .officer ? 105 : 82
        case .fleeing: role == .officer ? 155 : 175
        case .pursuing: role == .officer ? 190 : 145
        }
    }

    private let artwork = SKNode()
    private let torso: SKShapeNode
    private let alertRing = SKShapeNode(circleOfRadius: 16)

    init(role: Role) {
        self.role = role
        self.health = role == .officer ? 125 : 75
        self.torso = SKShapeNode(rectOf: CGSize(width: 20, height: 17), cornerRadius: 6)
        super.init()

        name = role == .officer ? "officer" : "civilian"
        zPosition = GameLayer.actors
        buildArtwork()

        let body = SKPhysicsBody(circleOfRadius: 11)
        body.affectedByGravity = false
        body.allowsRotation = false
        body.linearDamping = 7
        body.friction = 0.35
        body.restitution = 0.05
        body.categoryBitMask = PhysicsCategory.pedestrian
            | (role == .officer ? PhysicsCategory.police : 0)
        body.collisionBitMask = PhysicsCategory.player
            | PhysicsCategory.vehicle
            | PhysicsCategory.pedestrian
            | PhysicsCategory.building
            | PhysicsCategory.worldEdge
        body.contactTestBitMask = PhysicsCategory.projectile | PhysicsCategory.vehicle
        physicsBody = body
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func move(in direction: CGVector, speed: CGFloat? = nil) {
        guard state != .down else { return }
        let heading = direction.normalized
        guard heading.length > 0 else {
            stop()
            return
        }
        velocity = heading * max(0, speed ?? preferredSpeed)
    }

    func stop() {
        velocity = .zero
    }

    @discardableResult
    func applyDamage(_ amount: CGFloat) -> Bool {
        guard amount > 0, !isDefeated else { return isDefeated }
        health = max(0, health - amount)

        if health <= 0 {
            state = .down
        } else if role == .officer {
            state = .pursuing
        } else {
            state = .fleeing
        }
        return isDefeated
    }

    func revive(health newHealth: CGFloat? = nil) {
        health = min(role == .officer ? 125 : 75, max(1, newHealth ?? 35))
        state = .idle
    }

    private func buildArtwork() {
        let shadow = SKShapeNode(ellipseOf: CGSize(width: 29, height: 21))
        shadow.fillColor = SKColor.black.withAlphaComponent(0.25)
        shadow.strokeColor = .clear
        shadow.position = CGPoint(x: -2, y: -2)
        shadow.zPosition = -3
        artwork.addChild(shadow)

        alertRing.fillColor = .clear
        alertRing.strokeColor = .clear
        alertRing.lineWidth = 1.5
        alertRing.glowWidth = 2
        alertRing.zPosition = -1
        artwork.addChild(alertRing)

        let uniformColor: SKColor = role == .officer
            ? SKColor(calibratedRed: 0.08, green: 0.19, blue: 0.36, alpha: 1)
            : SKColor(calibratedRed: 0.20, green: 0.43, blue: 0.39, alpha: 1)
        torso.fillColor = uniformColor
        torso.strokeColor = SKColor.black.withAlphaComponent(0.65)
        torso.lineWidth = 1.5
        artwork.addChild(torso)

        for side: CGFloat in [-1, 1] {
            let arm = SKShapeNode(circleOfRadius: 4.2)
            arm.fillColor = uniformColor
            arm.strokeColor = .clear
            arm.position = CGPoint(x: side * 10, y: 1)
            artwork.addChild(arm)
        }

        let head = SKShapeNode(circleOfRadius: 6.2)
        head.fillColor = SKColor(
            calibratedRed: 0.74,
            green: 0.52,
            blue: 0.38,
            alpha: 1
        )
        head.strokeColor = SKColor.black.withAlphaComponent(0.55)
        head.lineWidth = 1.2
        head.position.y = 9
        artwork.addChild(head)

        let facingMark = SKShapeNode(circleOfRadius: 1.4)
        facingMark.fillColor = SKColor(calibratedWhite: 0.1, alpha: 1)
        facingMark.strokeColor = .clear
        facingMark.position.y = 5.2
        head.addChild(facingMark)

        if role == .officer {
            let badge = SKShapeNode(circleOfRadius: 2.2)
            badge.fillColor = SKColor(
                calibratedRed: 1,
                green: 0.78,
                blue: 0.22,
                alpha: 1
            )
            badge.strokeColor = .clear
            badge.position = CGPoint(x: 3, y: 4)
            badge.glowWidth = 1
            torso.addChild(badge)

            let cap = SKShapeNode(rectOf: CGSize(width: 6, height: 11), cornerRadius: 2)
            cap.fillColor = SKColor(calibratedRed: 0.04, green: 0.1, blue: 0.2, alpha: 1)
            cap.strokeColor = .clear
            cap.position.y = -3
            head.addChild(cap)
        } else {
            let accent = SKShapeNode(rectOf: CGSize(width: 5, height: 13), cornerRadius: 2)
            accent.fillColor = SKColor(
                calibratedRed: 0.93,
                green: 0.55,
                blue: 0.25,
                alpha: 1
            )
            accent.strokeColor = .clear
            torso.addChild(accent)
        }

        addChild(artwork)
    }

    private func updateStateAppearance() {
        switch state {
        case .idle, .walking:
            artwork.alpha = 1
            artwork.zRotation = 0
            alertRing.strokeColor = .clear
        case .fleeing:
            artwork.alpha = 1
            artwork.zRotation = 0
            alertRing.strokeColor = SKColor(
                calibratedRed: 1,
                green: 0.63,
                blue: 0.18,
                alpha: 0.8
            )
        case .pursuing:
            artwork.alpha = 1
            artwork.zRotation = 0
            alertRing.strokeColor = SKColor(
                calibratedRed: 0.95,
                green: 0.14,
                blue: 0.16,
                alpha: 0.85
            )
        case .down:
            stop()
            artwork.alpha = 0.48
            artwork.zRotation = .pi / 2
            alertRing.strokeColor = .clear
        }

        if state == .down {
            physicsBody?.collisionBitMask = 0
        } else {
            physicsBody?.collisionBitMask = PhysicsCategory.player
                | PhysicsCategory.vehicle
                | PhysicsCategory.pedestrian
                | PhysicsCategory.building
                | PhysicsCategory.worldEdge
        }
    }
}

@MainActor
final class ProjectileNode: SKNode {
    let friendly: Bool
    var velocity: CGVector {
        didSet {
            physicsBody?.velocity = velocity
            if velocity.length > 0 {
                zRotation = atan2(velocity.dy, velocity.dx)
            }
        }
    }
    var damage: CGFloat
    var lifetime: TimeInterval

    var isExpired: Bool { lifetime <= 0 }

    init(origin: CGPoint, direction: CGVector, friendly: Bool) {
        let heading = direction.normalized.length > 0
            ? direction.normalized
            : CGVector(dx: 1, dy: 0)
        self.friendly = friendly
        self.velocity = heading * (friendly ? 920 : 720)
        self.damage = friendly ? 32 : 18
        self.lifetime = friendly ? 1.55 : 1.9
        super.init()

        name = friendly ? "friendlyProjectile" : "hostileProjectile"
        position = origin
        zRotation = atan2(heading.dy, heading.dx)
        zPosition = GameLayer.effects
        buildArtwork()

        let body = SKPhysicsBody(circleOfRadius: friendly ? 3.2 : 3.8)
        body.affectedByGravity = false
        body.linearDamping = 0
        body.categoryBitMask = PhysicsCategory.projectile
        body.collisionBitMask = 0
        body.contactTestBitMask = PhysicsCategory.building
            | PhysicsCategory.vehicle
            | PhysicsCategory.pedestrian
            | PhysicsCategory.player
        body.usesPreciseCollisionDetection = true
        body.velocity = velocity
        physicsBody = body
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @discardableResult
    func age(by deltaTime: TimeInterval) -> Bool {
        lifetime -= max(0, deltaTime)
        return isExpired
    }

    private func buildArtwork() {
        let color = friendly
            ? SKColor(calibratedRed: 1, green: 0.78, blue: 0.26, alpha: 1)
            : SKColor(calibratedRed: 1, green: 0.18, blue: 0.14, alpha: 1)

        let trailPath = CGMutablePath()
        trailPath.move(to: CGPoint(x: -13, y: 0))
        trailPath.addLine(to: CGPoint(x: -2, y: 0))
        let trail = SKShapeNode(path: trailPath)
        trail.strokeColor = color.withAlphaComponent(0.45)
        trail.lineWidth = 2.2
        trail.lineCap = .round
        trail.glowWidth = 3
        addChild(trail)

        let core = SKShapeNode(circleOfRadius: friendly ? 2.8 : 3.4)
        core.fillColor = color
        core.strokeColor = SKColor.white.withAlphaComponent(0.8)
        core.lineWidth = 1
        core.glowWidth = 5
        addChild(core)
    }
}

@MainActor
final class PickupNode: SKNode {
    let kind: PickupKind
    let value: Int

    init(kind: PickupKind, value: Int? = nil) {
        self.kind = kind
        switch kind {
        case .health: self.value = value ?? 30
        case .armor: self.value = value ?? 25
        case .cash: self.value = value ?? 100
        }
        super.init()

        name = "pickup"
        zPosition = GameLayer.actors - 1
        buildArtwork()

        let body = SKPhysicsBody(circleOfRadius: 14)
        body.affectedByGravity = false
        body.isDynamic = false
        body.categoryBitMask = PhysicsCategory.pickup
        body.collisionBitMask = 0
        body.contactTestBitMask = PhysicsCategory.player
        physicsBody = body
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @discardableResult
    func collect(by player: PlayerNode) -> Bool {
        guard !player.isDefeated else { return false }

        switch kind {
        case .health:
            guard player.health < PlayerNode.maxHealth else { return false }
            player.heal(CGFloat(value))
        case .armor:
            guard player.armor < PlayerNode.maxArmor else { return false }
            player.addArmor(CGFloat(value))
        case .cash:
            break
        }
        return true
    }

    private func buildArtwork() {
        let color: SKColor
        let glyph: String
        switch kind {
        case .health:
            color = SKColor(calibratedRed: 0.25, green: 0.93, blue: 0.58, alpha: 1)
            glyph = "+"
        case .armor:
            color = SKColor(calibratedRed: 0.25, green: 0.66, blue: 1, alpha: 1)
            glyph = "◆"
        case .cash:
            color = SKColor(calibratedRed: 1, green: 0.78, blue: 0.23, alpha: 1)
            glyph = "$"
        }

        let shadow = SKShapeNode(ellipseOf: CGSize(width: 31, height: 17))
        shadow.fillColor = SKColor.black.withAlphaComponent(0.3)
        shadow.strokeColor = .clear
        shadow.position.y = -5
        shadow.zPosition = -2
        addChild(shadow)

        let ring = SKShapeNode(circleOfRadius: 13)
        ring.fillColor = SKColor.black.withAlphaComponent(0.78)
        ring.strokeColor = color
        ring.lineWidth = 2
        ring.glowWidth = 4
        addChild(ring)

        let label = SKLabelNode(fontNamed: "AvenirNext-Bold")
        label.text = glyph
        label.fontColor = color
        label.fontSize = kind == .armor ? 15 : 20
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position.y = -1
        ring.addChild(label)

        let pulse = SKAction.sequence([
            .scale(to: 1.08, duration: 0.65),
            .scale(to: 0.94, duration: 0.65)
        ])
        ring.run(.repeatForever(pulse))
        run(.repeatForever(.rotate(byAngle: .pi * 2, duration: 7)))
    }
}
