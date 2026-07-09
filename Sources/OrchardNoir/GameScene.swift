import AppKit
import SpriteKit

@MainActor
final class GameScene: SKScene, @preconcurrency SKPhysicsContactDelegate {
    private enum Phase {
        case title
        case playing
        case paused
        case gameOver
    }

    private enum MissionKind: CaseIterable {
        case courier
        case boost
        case getaway

        var title: String {
            switch self {
            case .courier: "NIGHT DROP"
            case .boost: "BORROWED TIME"
            case .getaway: "CITY HEAT"
            }
        }

        var reward: Int {
            switch self {
            case .courier: 850
            case .boost: 1_250
            case .getaway: 1_600
            }
        }
    }

    private struct ActiveMission {
        var kind: MissionKind
        var stage: Int
        var target: CGPoint?
        var timer: TimeInterval
    }

    private let cameraNode = SKCameraNode()
    private let hudRoot = SKNode()
    private let overlayRoot = SKNode()
    private let missionMarker = SKNode()
    private let missionRing = SKShapeNode(circleOfRadius: 62)
    private let missionBeam = SKShapeNode(rectOf: CGSize(width: 10, height: 170), cornerRadius: 5)

    private var player = PlayerNode()
    private var activeVehicle: VehicleNode?
    private var vehicles: [VehicleNode] = []
    private var pedestrians: [PedestrianNode] = []
    private var projectiles: [ProjectileNode] = []
    private var trafficDirections: [ObjectIdentifier: CGVector] = [:]
    private var pedestrianTargets: [ObjectIdentifier: CGPoint] = [:]

    private var city: CityLayout!
    private var phase: Phase = .title
    private var pressedKeys: Set<UInt16> = []
    private var mouseViewLocation = CGPoint.zero
    private var mouseHeld = false
    private var lastUpdateTime: TimeInterval = 0
    private var elapsedTime: TimeInterval = 0
    private var lastShotTime: TimeInterval = -10
    private var lastPoliceShotTime: TimeInterval = -10
    private var lastCrimeTime: TimeInterval = -10
    private var lastPoliceSpawnTime: TimeInterval = -10
    private var lastCivilianSpawnTime: TimeInterval = 0
    private var invulnerabilityTime: TimeInterval = 0
    private var cameraShake: CGFloat = 0

    private var clipAmmo = 12
    private var reserveAmmo = 72
    private var reloadRemaining: TimeInterval = 0
    private var cash = 2_400
    private var wantedHeat: CGFloat = 0
    private var missionIndex = 0
    private var activeMission: ActiveMission?
    private var bannerRemaining: TimeInterval = 0

    private let healthFill = SKShapeNode(rectOf: CGSize(width: 194, height: 12), cornerRadius: 6)
    private let armorFill = SKShapeNode(rectOf: CGSize(width: 194, height: 7), cornerRadius: 3.5)
    private let cashLabel = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
    private let ammoLabel = SKLabelNode(fontNamed: "AvenirNextCondensed-Bold")
    private let wantedLabel = SKLabelNode(fontNamed: "AvenirNext-Bold")
    private let objectiveLabel = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
    private let promptLabel = SKLabelNode(fontNamed: "AvenirNext-Medium")
    private let districtLabel = SKLabelNode(fontNamed: "AvenirNextCondensed-MediumItalic")
    private let speedLabel = SKLabelNode(fontNamed: "AvenirNextCondensed-Bold")
    private let bannerLabel = SKLabelNode(fontNamed: "AvenirNextCondensed-Heavy")
    private let minimap = SKNode()
    private let minimapPlayer = SKShapeNode(circleOfRadius: 5)
    private let minimapTarget = SKShapeNode(circleOfRadius: 6)

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = NSColor(calibratedRed: 0.025, green: 0.03, blue: 0.045, alpha: 1)
        anchorPoint = CGPoint(x: 0.5, y: 0.5)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMove(to view: SKView) {
        super.didMove(to: view)
        guard children.isEmpty else { return }

        physicsWorld.gravity = .zero
        physicsWorld.contactDelegate = self
        view.ignoresSiblingOrder = true
        view.shouldCullNonVisibleNodes = true
        view.preferredFramesPerSecond = 60
        mouseViewLocation = CGPoint(x: view.bounds.midX, y: view.bounds.midY)

        city = CityBuilder.build(in: self)
        addWorldBoundary()
        spawnPopulation()
        configureMissionMarker()
        configureCameraAndHUD()
        showTitleScreen()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        layoutHUD()
        if phase == .title { showTitleScreen() }
    }

    private func addWorldBoundary() {
        let boundary = SKNode()
        boundary.physicsBody = SKPhysicsBody(edgeLoopFrom: CGRect(
            x: -WorldConfig.halfWidth,
            y: -WorldConfig.halfHeight,
            width: WorldConfig.size.width,
            height: WorldConfig.size.height
        ))
        boundary.physicsBody?.categoryBitMask = PhysicsCategory.worldEdge
        boundary.physicsBody?.collisionBitMask = PhysicsCategory.player | PhysicsCategory.vehicle | PhysicsCategory.pedestrian
        boundary.physicsBody?.friction = 0.4
        addChild(boundary)
    }

    private func spawnPopulation() {
        player.position = city.playerSpawn
        player.zPosition = GameLayer.actors
        addChild(player)

        let palette: [NSColor] = [
            .systemTeal, .systemOrange, .systemPink, .systemIndigo,
            NSColor(calibratedWhite: 0.82, alpha: 1),
            NSColor(calibratedRed: 0.3, green: 0.75, blue: 0.55, alpha: 1)
        ]

        for (index, spawn) in city.vehicleSpawns.enumerated() {
            let vehicle = VehicleNode(color: palette[index % palette.count], isPolice: false)
            vehicle.position = spawn.position
            vehicle.zRotation = spawn.rotation
            vehicle.zPosition = GameLayer.actors
            addChild(vehicle)
            vehicles.append(vehicle)
            trafficDirections[ObjectIdentifier(vehicle)] = CGVector(
                dx: -sin(spawn.rotation),
                dy: cos(spawn.rotation)
            ).normalized
        }

        for (index, point) in city.pedestrianSpawns.enumerated() {
            let pedestrian = PedestrianNode(role: .civilian)
            pedestrian.position = point
            pedestrian.zPosition = GameLayer.actors
            pedestrian.zRotation = CGFloat(index % 8) * .pi / 4
            addChild(pedestrian)
            pedestrians.append(pedestrian)
            pedestrianTargets[ObjectIdentifier(pedestrian)] = randomNearbyPoint(from: point, radius: 240)
        }


        for (index, point) in city.missionSpots.enumerated() where index % 3 == 1 {
            let kind: PickupKind = index % 2 == 0 ? .armor : .health
            let pickup = PickupNode(kind: kind)
            pickup.position = CGPoint(x: point.x + 95, y: point.y - 70)
            addChild(pickup)
        }
    }

    private func configureMissionMarker() {
        missionMarker.zPosition = GameLayer.effects
        missionRing.strokeColor = .systemYellow
        missionRing.lineWidth = 7
        missionRing.fillColor = NSColor.systemYellow.withAlphaComponent(0.08)
        missionBeam.strokeColor = .clear
        missionBeam.fillColor = NSColor.systemYellow.withAlphaComponent(0.22)
        missionBeam.position.y = 116
        missionMarker.addChild(missionBeam)
        missionMarker.addChild(missionRing)
        addChild(missionMarker)

        missionRing.run(.repeatForever(.sequence([
            .group([.scale(to: 1.14, duration: 0.75), .fadeAlpha(to: 0.45, duration: 0.75)]),
            .group([.scale(to: 0.92, duration: 0.75), .fadeAlpha(to: 1, duration: 0.75)])
        ])))
    }

    private func configureCameraAndHUD() {
        camera = cameraNode
        cameraNode.position = player.position
        cameraNode.setScale(0.92)
        cameraNode.zPosition = GameLayer.hud
        addChild(cameraNode)
        cameraNode.addChild(hudRoot)
        cameraNode.addChild(overlayRoot)

        buildStatusPanel()
        buildObjectivePanel()
        buildMinimap()
        layoutHUD()
    }

    private func panel(size: CGSize, radius: CGFloat = 12) -> SKShapeNode {
        let node = SKShapeNode(rectOf: size, cornerRadius: radius)
        node.fillColor = NSColor(calibratedWhite: 0.025, alpha: 0.82)
        node.strokeColor = NSColor(calibratedWhite: 1, alpha: 0.16)
        node.lineWidth = 1
        return node
    }

    private func buildStatusPanel() {
        let status = panel(size: CGSize(width: 248, height: 94))
        status.name = "statusPanel"
        status.zPosition = 0
        hudRoot.addChild(status)

        let healthBack = SKShapeNode(rectOf: CGSize(width: 200, height: 18), cornerRadius: 9)
        healthBack.fillColor = NSColor.black.withAlphaComponent(0.55)
        healthBack.strokeColor = NSColor.white.withAlphaComponent(0.12)
        healthBack.position = CGPoint(x: 0, y: 22)
        status.addChild(healthBack)

        healthFill.fillColor = NSColor(calibratedRed: 0.94, green: 0.24, blue: 0.31, alpha: 1)
        healthFill.strokeColor = .clear
        healthFill.position = healthBack.position
        status.addChild(healthFill)

        let armorBack = SKShapeNode(rectOf: CGSize(width: 200, height: 11), cornerRadius: 5.5)
        armorBack.fillColor = NSColor.black.withAlphaComponent(0.55)
        armorBack.strokeColor = NSColor.white.withAlphaComponent(0.1)
        armorBack.position = CGPoint(x: 0, y: 2)
        status.addChild(armorBack)

        armorFill.fillColor = NSColor(calibratedRed: 0.25, green: 0.66, blue: 1, alpha: 1)
        armorFill.strokeColor = .clear
        armorFill.position = armorBack.position
        status.addChild(armorFill)

        cashLabel.fontSize = 18
        cashLabel.fontColor = NSColor(calibratedRed: 0.48, green: 1, blue: 0.62, alpha: 1)
        cashLabel.horizontalAlignmentMode = .left
        cashLabel.verticalAlignmentMode = .center
        cashLabel.position = CGPoint(x: -100, y: -25)
        status.addChild(cashLabel)

        ammoLabel.fontSize = 18
        ammoLabel.fontColor = .white
        ammoLabel.horizontalAlignmentMode = .right
        ammoLabel.verticalAlignmentMode = .center
        ammoLabel.position = CGPoint(x: 100, y: -25)
        status.addChild(ammoLabel)
    }

    private func buildObjectivePanel() {
        let objective = panel(size: CGSize(width: 470, height: 66), radius: 14)
        objective.name = "objectivePanel"
        hudRoot.addChild(objective)

        objectiveLabel.fontSize = 17
        objectiveLabel.fontColor = .white
        objectiveLabel.horizontalAlignmentMode = .center
        objectiveLabel.verticalAlignmentMode = .center
        objectiveLabel.position.y = 8
        objective.addChild(objectiveLabel)

        promptLabel.fontSize = 13
        promptLabel.fontColor = NSColor(calibratedWhite: 0.76, alpha: 1)
        promptLabel.horizontalAlignmentMode = .center
        promptLabel.verticalAlignmentMode = .center
        promptLabel.position.y = -15
        objective.addChild(promptLabel)

        wantedLabel.fontSize = 25
        wantedLabel.fontColor = .systemYellow
        wantedLabel.horizontalAlignmentMode = .right
        wantedLabel.verticalAlignmentMode = .center
        hudRoot.addChild(wantedLabel)

        districtLabel.fontSize = 16
        districtLabel.fontColor = NSColor.white.withAlphaComponent(0.58)
        districtLabel.horizontalAlignmentMode = .left
        districtLabel.verticalAlignmentMode = .center
        hudRoot.addChild(districtLabel)

        speedLabel.fontSize = 19
        speedLabel.fontColor = NSColor(calibratedRed: 0.42, green: 0.88, blue: 1, alpha: 1)
        speedLabel.horizontalAlignmentMode = .right
        speedLabel.verticalAlignmentMode = .center
        hudRoot.addChild(speedLabel)

        bannerLabel.fontSize = 31
        bannerLabel.fontColor = .systemYellow
        bannerLabel.horizontalAlignmentMode = .center
        bannerLabel.verticalAlignmentMode = .center
        bannerLabel.alpha = 0
        hudRoot.addChild(bannerLabel)
    }

    private func buildMinimap() {
        minimap.name = "minimap"
        let background = SKShapeNode(rectOf: CGSize(width: 192, height: 192), cornerRadius: 18)
        background.fillColor = NSColor(calibratedRed: 0.02, green: 0.035, blue: 0.05, alpha: 0.88)
        background.strokeColor = NSColor(calibratedRed: 0.42, green: 0.88, blue: 1, alpha: 0.45)
        background.lineWidth = 2
        minimap.addChild(background)

        let mapScale: CGFloat = 172 / WorldConfig.size.width
        for road in city.roadRects {
            let strip = SKShapeNode(rectOf: CGSize(width: road.width * mapScale, height: road.height * mapScale))
            strip.fillColor = NSColor(calibratedWhite: 0.28, alpha: 0.68)
            strip.strokeColor = .clear
            strip.position = CGPoint(x: road.midX * mapScale, y: road.midY * mapScale)
            minimap.addChild(strip)
        }

        minimapTarget.fillColor = .systemYellow
        minimapTarget.strokeColor = .white
        minimapTarget.lineWidth = 1.5
        minimapTarget.run(.repeatForever(.sequence([.scale(to: 1.35, duration: 0.5), .scale(to: 0.85, duration: 0.5)])))
        minimap.addChild(minimapTarget)

        minimapPlayer.fillColor = NSColor(calibratedRed: 0.25, green: 0.9, blue: 1, alpha: 1)
        minimapPlayer.strokeColor = .white
        minimapPlayer.lineWidth = 2
        minimapPlayer.zPosition = 20
        minimap.addChild(minimapPlayer)
        hudRoot.addChild(minimap)
    }

    private func layoutHUD() {
        guard cameraNode.parent != nil else { return }
        let halfW = size.width / 2
        let halfH = size.height / 2
        hudRoot.childNode(withName: "statusPanel")?.position = CGPoint(x: -halfW + 145, y: -halfH + 70)
        hudRoot.childNode(withName: "objectivePanel")?.position = CGPoint(x: 0, y: halfH - 52)
        minimap.position = CGPoint(x: halfW - 112, y: -halfH + 112)
        wantedLabel.position = CGPoint(x: halfW - 20, y: halfH - 32)
        districtLabel.position = CGPoint(x: -halfW + 22, y: halfH - 31)
        speedLabel.position = CGPoint(x: halfW - 220, y: -halfH + 22)
        bannerLabel.position = CGPoint(x: 0, y: halfH * 0.56)
    }

    // MARK: - Input and game state

    override func keyDown(with event: NSEvent) {
        pressedKeys.insert(event.keyCode)

        switch event.keyCode {
        case 36, 49: // Return / Space
            if phase == .title {
                beginGame()
            } else if phase == .gameOver {
                restartGame()
            }
        case 53: // Escape
            if phase == .playing {
                setPaused(true)
            } else if phase == .paused {
                setPaused(false)
            }
        case 14: // E
            if phase == .playing && !event.isARepeat { toggleVehicle() }
        case 3: // F
            if phase == .playing && !event.isARepeat { interactWithMission() }
        case 15: // R
            if phase == .playing && !event.isARepeat { beginReload() }
        default:
            break
        }
    }

    override func keyUp(with event: NSEvent) {
        pressedKeys.remove(event.keyCode)
    }

    override func mouseMoved(with event: NSEvent) {
        updateMouseLocation(event)
    }

    override func mouseDragged(with event: NSEvent) {
        updateMouseLocation(event)
        mouseHeld = true
    }

    override func mouseDown(with event: NSEvent) {
        updateMouseLocation(event)
        if phase == .title {
            beginGame()
            return
        }
        mouseHeld = true
        if phase == .playing { fireWeapon() }
    }

    override func mouseUp(with event: NSEvent) {
        mouseHeld = false
    }

    private func updateMouseLocation(_ event: NSEvent) {
        guard let view else { return }
        mouseViewLocation = view.convert(event.locationInWindow, from: nil)
    }

    private var mouseWorldLocation: CGPoint {
        guard view != nil else { return controlledPosition }
        return convertPoint(fromView: mouseViewLocation)
    }

    private func showTitleScreen() {
        overlayRoot.removeAllChildren()
        guard phase == .title else { return }

        let shade = SKShapeNode(rectOf: CGSize(width: max(size.width, 1_600), height: max(size.height, 1_000)))
        shade.fillColor = NSColor(calibratedRed: 0.01, green: 0.012, blue: 0.022, alpha: 0.72)
        shade.strokeColor = .clear
        shade.zPosition = 0
        overlayRoot.addChild(shade)

        let accent = SKShapeNode(rectOf: CGSize(width: 520, height: 5), cornerRadius: 2.5)
        accent.fillColor = NSColor(calibratedRed: 0.96, green: 0.23, blue: 0.55, alpha: 1)
        accent.strokeColor = .clear
        accent.position.y = 77
        overlayRoot.addChild(accent)

        let title = SKLabelNode(fontNamed: "AvenirNextCondensed-Heavy")
        title.text = "ORCHARD NOIR"
        title.fontSize = min(88, size.width * 0.082)
        title.fontColor = .white
        title.horizontalAlignmentMode = .center
        title.verticalAlignmentMode = .center
        title.position.y = 132
        overlayRoot.addChild(title)

        let subtitle = SKLabelNode(fontNamed: "AvenirNext-Medium")
        subtitle.text = "OWN THE NIGHT.  OUTRUN THE CITY."
        subtitle.fontSize = 17
        subtitle.fontColor = NSColor(calibratedRed: 0.44, green: 0.9, blue: 1, alpha: 1)
        subtitle.position.y = 48
        overlayRoot.addChild(subtitle)

        let controls = SKLabelNode(fontNamed: "AvenirNext-Regular")
        controls.text = "WASD MOVE / DRIVE    •    MOUSE AIM + FIRE    •    E ENTER CAR    •    F START JOB"
        controls.fontSize = 14
        controls.fontColor = NSColor.white.withAlphaComponent(0.66)
        controls.position.y = -20
        overlayRoot.addChild(controls)

        let start = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
        start.text = "CLICK OR PRESS RETURN TO RIDE"
        start.fontSize = 17
        start.fontColor = .systemYellow
        start.position.y = -78
        start.run(.repeatForever(.sequence([.fadeAlpha(to: 0.35, duration: 0.7), .fadeAlpha(to: 1, duration: 0.7)])))
        overlayRoot.addChild(start)

        let note = SKLabelNode(fontNamed: "AvenirNext-Regular")
        note.text = "AN ORIGINAL NATIVE macOS ACTION SANDBOX"
        note.fontSize = 11
        note.fontColor = NSColor.white.withAlphaComponent(0.38)
        note.position.y = -145
        overlayRoot.addChild(note)

        hudRoot.alpha = 0
    }

    private func beginGame() {
        phase = .playing
        overlayRoot.removeAllChildren()
        hudRoot.run(.fadeIn(withDuration: 0.3))
        showBanner("WELCOME TO BLACKBERRY CITY", color: .systemYellow)
        lastUpdateTime = 0
    }

    private func setPaused(_ paused: Bool) {
        phase = paused ? .paused : .playing
        isPaused = paused
        overlayRoot.removeAllChildren()

        guard paused else {
            lastUpdateTime = 0
            return
        }

        let shade = SKShapeNode(rectOf: CGSize(width: max(size.width, 1_600), height: max(size.height, 1_000)))
        shade.fillColor = NSColor.black.withAlphaComponent(0.68)
        shade.strokeColor = .clear
        overlayRoot.addChild(shade)

        let label = SKLabelNode(fontNamed: "AvenirNextCondensed-Heavy")
        label.text = "PAUSED"
        label.fontSize = 54
        label.fontColor = .white
        label.position.y = 28
        overlayRoot.addChild(label)

        let hint = SKLabelNode(fontNamed: "AvenirNext-Regular")
        hint.text = "ESC TO RETURN TO BLACKBERRY CITY"
        hint.fontSize = 14
        hint.fontColor = NSColor.white.withAlphaComponent(0.65)
        hint.position.y = -34
        overlayRoot.addChild(hint)
    }

    private func restartGame() {
        guard let view else { return }
        let scene = GameScene(size: size)
        scene.scaleMode = scaleMode
        view.presentScene(scene, transition: .crossFade(withDuration: 0.55))
    }

    // MARK: - Update loop

    override func update(_ currentTime: TimeInterval) {
        guard phase == .playing else { return }
        if lastUpdateTime == 0 {
            lastUpdateTime = currentTime
            return
        }

        let dt = min(currentTime - lastUpdateTime, 1.0 / 20.0)
        lastUpdateTime = currentTime
        elapsedTime += dt
        if invulnerabilityTime > 0 { invulnerabilityTime -= dt }

        updateReload(dt)
        updatePlayer(dt)
        updateTraffic(dt)
        updatePedestrians(dt)
        updatePolice(dt)
        updateProjectiles(dt)
        updateWantedLevel(dt)
        updateMission(dt)
        updateCamera(dt)
        updateHUD(dt)

        if mouseHeld { fireWeapon() }
        if player.health <= 0 { showGameOver() }
    }

    private var controlledPosition: CGPoint {
        activeVehicle?.position ?? player.position
    }

    private func updatePlayer(_ dt: TimeInterval) {
        if let vehicle = activeVehicle {
            updatePlayerVehicle(vehicle, dt: dt)
            return
        }

        var direction = CGVector.zero
        if pressedKeys.contains(13) { direction.dy += 1 } // W
        if pressedKeys.contains(1) { direction.dy -= 1 }  // S
        if pressedKeys.contains(0) { direction.dx -= 1 }  // A
        if pressedKeys.contains(2) { direction.dx += 1 }  // D

        let sprinting = pressedKeys.contains(56) || pressedKeys.contains(60)
        let speed: CGFloat = sprinting ? 430 : 305
        let desired = direction.normalized * speed
        if let body = player.physicsBody {
            let blend = min(CGFloat(dt) * 14, 1)
            body.velocity = CGVector(
                dx: body.velocity.dx + (desired.dx - body.velocity.dx) * blend,
                dy: body.velocity.dy + (desired.dy - body.velocity.dy) * blend
            )
        } else {
            player.position = player.position + desired * CGFloat(dt)
        }

        let aim = mouseWorldLocation - player.position
        if aim.length > 5 {
            player.facingAngle = atan2(aim.dy, aim.dx) - .pi / 2
            player.zRotation = player.facingAngle
        }
    }

    private func updatePlayerVehicle(_ vehicle: VehicleNode, dt: TimeInterval) {
        var throttle: CGFloat = 0
        if pressedKeys.contains(13) { throttle += 1 }
        if pressedKeys.contains(1) { throttle -= 0.72 }

        let handbrake = pressedKeys.contains(56) || pressedKeys.contains(60)
        let forward = CGVector(dx: -sin(vehicle.zRotation), dy: cos(vehicle.zRotation))
        let currentForwardSpeed = vehicle.velocity.dx * forward.dx + vehicle.velocity.dy * forward.dy
        let acceleration = throttle >= 0 ? vehicle.acceleration : vehicle.acceleration * 0.72
        var speed = currentForwardSpeed + throttle * acceleration * CGFloat(dt)
        let drag: CGFloat = handbrake ? 0.90 : (abs(throttle) < 0.01 ? 0.975 : 0.994)
        speed *= pow(drag, CGFloat(dt) * 60)
        speed = .clamped(speed, -vehicle.maxSpeed * 0.46, vehicle.maxSpeed)

        var steering: CGFloat = 0
        if pressedKeys.contains(0) { steering += 1 }
        if pressedKeys.contains(2) { steering -= 1 }
        if abs(speed) > 8 {
            let steeringGrip = min(abs(speed) / 150, 1)
            let reverse: CGFloat = speed < 0 ? -1 : 1
            vehicle.zRotation += steering * vehicle.turnRate * steeringGrip * reverse * CGFloat(dt)
        }

        let newForward = CGVector(dx: -sin(vehicle.zRotation), dy: cos(vehicle.zRotation))
        vehicle.velocity = newForward * speed
        vehicle.physicsBody?.velocity = vehicle.velocity
        vehicle.physicsBody?.angularVelocity = 0
        player.position = vehicle.position
        player.zRotation = vehicle.zRotation
    }

    private func updateTraffic(_ dt: TimeInterval) {
        for (index, vehicle) in vehicles.enumerated() where vehicle.parent != nil {
            guard vehicle !== activeVehicle, !vehicle.isPolice, !vehicle.occupied else { continue }
            let identifier = ObjectIdentifier(vehicle)
            var direction = trafficDirections[identifier] ?? CGVector(dx: 0, dy: 1)

            if abs(vehicle.position.x) > WorldConfig.halfWidth - 140 {
                direction.dx *= -1
                vehicle.position.x = .clamped(vehicle.position.x, -WorldConfig.halfWidth + 145, WorldConfig.halfWidth - 145)
            }
            if abs(vehicle.position.y) > WorldConfig.halfHeight - 140 {
                direction.dy *= -1
                vehicle.position.y = .clamped(vehicle.position.y, -WorldConfig.halfHeight + 145, WorldConfig.halfHeight - 145)
            }

            let cruise = CGFloat(92 + (index % 5) * 8)
            vehicle.velocity = direction.normalized * cruise
            vehicle.physicsBody?.velocity = vehicle.velocity
            vehicle.physicsBody?.angularVelocity = 0
            vehicle.zRotation = atan2(-direction.dx, direction.dy)
            trafficDirections[identifier] = direction
        }
    }

    private func updatePedestrians(_ dt: TimeInterval) {
        for pedestrian in pedestrians where pedestrian.parent != nil {
            guard pedestrian.role == .civilian, pedestrian.state != .down else { continue }
            let identifier = ObjectIdentifier(pedestrian)
            let distance = pedestrian.position.distance(to: controlledPosition)
            var desired = CGVector.zero

            if elapsedTime - lastCrimeTime < 4.5 && distance < 620 {
                pedestrian.state = .fleeing
                desired = (pedestrian.position - controlledPosition).normalized * 220
            } else {
                pedestrian.state = .walking
                let target = pedestrianTargets[identifier] ?? pedestrian.position
                if pedestrian.position.distance(to: target) < 32 {
                    pedestrianTargets[identifier] = randomNearbyPoint(from: pedestrian.position, radius: 300)
                }
                desired = ((pedestrianTargets[identifier] ?? target) - pedestrian.position).normalized * 58
            }

            pedestrian.velocity = desired
            pedestrian.physicsBody?.velocity = desired
            if desired.length > 1 {
                pedestrian.zRotation = atan2(desired.dy, desired.dx) - .pi / 2
            }
        }

        pedestrians.removeAll { $0.parent == nil }
        if pedestrians.filter({ $0.role == .civilian }).count < 22,
           elapsedTime - lastCivilianSpawnTime > 2.5,
           let spawn = city.pedestrianSpawns.randomElement(),
           spawn.distance(to: controlledPosition) > 650 {
            lastCivilianSpawnTime = elapsedTime
            let pedestrian = PedestrianNode(role: .civilian)
            pedestrian.position = spawn
            pedestrian.zPosition = GameLayer.actors
            addChild(pedestrian)
            pedestrians.append(pedestrian)
            pedestrianTargets[ObjectIdentifier(pedestrian)] = randomNearbyPoint(from: spawn, radius: 250)
        }
    }

    private func randomNearbyPoint(from origin: CGPoint, radius: CGFloat) -> CGPoint {
        let angle = CGFloat.random(in: 0 ... .pi * 2)
        let distance = CGFloat.random(in: radius * 0.35 ... radius)
        return CGPoint(
            x: .clamped(origin.x + cos(angle) * distance, -WorldConfig.halfWidth + 100, WorldConfig.halfWidth - 100),
            y: .clamped(origin.y + sin(angle) * distance, -WorldConfig.halfHeight + 100, WorldConfig.halfHeight - 100)
        )
    }

    private var wantedLevel: Int {
        wantedHeat <= 0.01 ? 0 : min(5, max(1, Int(ceil(wantedHeat))))
    }

    private func updatePolice(_ dt: TimeInterval) {
        ensurePolicePresence()
        let target = controlledPosition

        for officer in pedestrians where officer.parent != nil && officer.role == .officer && officer.state != .down {
            let toTarget = target - officer.position
            let distance = toTarget.length

            if wantedLevel == 0 {
                officer.state = .walking
                officer.physicsBody?.velocity = toTarget.normalized * -95
                if distance > 950 {
                    officer.removeFromParent()
                }
                continue
            }

            officer.state = .pursuing
            let desiredSpeed: CGFloat = distance > 210 ? 185 : 35
            officer.velocity = toTarget.normalized * desiredSpeed
            officer.physicsBody?.velocity = officer.velocity
            officer.zRotation = atan2(toTarget.dy, toTarget.dx) - .pi / 2

            if distance < 690,
               distance > 105,
               elapsedTime - lastPoliceShotTime > max(0.34, 0.95 - Double(wantedLevel) * 0.1) {
                lastPoliceShotTime = elapsedTime
                firePoliceProjectile(from: officer.position, toward: target)
            }
        }

        for vehicle in vehicles where vehicle.parent != nil && vehicle.isPolice && vehicle !== activeVehicle {
            if wantedLevel == 0 {
                vehicle.physicsBody?.velocity = vehicle.velocity * 0.96
                continue
            }
            let toTarget = target - vehicle.position
            let distance = toTarget.length
            let desiredAngle = atan2(-toTarget.dx, toTarget.dy)
            var delta = desiredAngle - vehicle.zRotation
            while delta > .pi { delta -= .pi * 2 }
            while delta < -.pi { delta += .pi * 2 }
            vehicle.zRotation += .clamped(delta, -1.8 * CGFloat(dt), 1.8 * CGFloat(dt))
            let forward = CGVector(dx: -sin(vehicle.zRotation), dy: cos(vehicle.zRotation))
            let pursuitSpeed = min(vehicle.maxSpeed * 0.78, max(145, distance * 0.55))
            vehicle.velocity = forward * pursuitSpeed
            vehicle.physicsBody?.velocity = vehicle.velocity
            vehicle.physicsBody?.angularVelocity = 0
        }
    }

    private func ensurePolicePresence() {
        guard wantedLevel > 0, elapsedTime - lastPoliceSpawnTime > 1.8 else { return }
        let officers = pedestrians.filter { $0.parent != nil && $0.role == .officer && $0.state != .down }
        let policeCars = vehicles.filter { $0.parent != nil && $0.isPolice }
        let desiredOfficers = min(8, wantedLevel + 1)
        let desiredCars = max(0, wantedLevel - 1)

        if officers.count < desiredOfficers, let spawn = bestPoliceSpawn() {
            lastPoliceSpawnTime = elapsedTime
            let officer = PedestrianNode(role: .officer)
            officer.position = spawn
            officer.zPosition = GameLayer.actors
            addChild(officer)
            pedestrians.append(officer)
            showSpawnPulse(at: spawn, color: .systemBlue)
        } else if policeCars.count < desiredCars, let spawn = bestPoliceSpawn() {
            lastPoliceSpawnTime = elapsedTime
            let cruiser = VehicleNode(color: .white, isPolice: true)
            cruiser.position = spawn
            cruiser.zRotation = atan2(-(controlledPosition.x - spawn.x), controlledPosition.y - spawn.y)
            cruiser.zPosition = GameLayer.actors
            addChild(cruiser)
            vehicles.append(cruiser)
            showSpawnPulse(at: spawn, color: .systemRed)
        }
    }

    private func bestPoliceSpawn() -> CGPoint? {
        let valid = city.policeSpawns.filter {
            let distance = $0.distance(to: controlledPosition)
            return distance > 620 && distance < 1_750
        }
        return valid.randomElement() ?? city.policeSpawns.max(by: {
            $0.distance(to: controlledPosition) < $1.distance(to: controlledPosition)
        })
    }

    private func updateProjectiles(_ dt: TimeInterval) {
        for projectile in projectiles where projectile.parent != nil {
            projectile.lifetime -= dt
            if projectile.lifetime <= 0 ||
                abs(projectile.position.x) > WorldConfig.halfWidth ||
                abs(projectile.position.y) > WorldConfig.halfHeight {
                projectile.removeFromParent()
            }
        }
        projectiles.removeAll { $0.parent == nil }
    }

    private func fireWeapon() {
        guard phase == .playing,
              reloadRemaining <= 0,
              clipAmmo > 0,
              elapsedTime - lastShotTime >= 0.145 else {
            if clipAmmo == 0 && reserveAmmo > 0 { beginReload() }
            return
        }

        let origin = controlledPosition
        let direction = (mouseWorldLocation - origin).normalized
        guard direction.length > 0.5 else { return }

        lastShotTime = elapsedTime
        lastCrimeTime = elapsedTime
        clipAmmo -= 1
        let muzzle = origin + direction * (activeVehicle == nil ? 27 : 45)
        let projectile = ProjectileNode(origin: muzzle, direction: direction, friendly: true)
        projectile.zPosition = GameLayer.effects
        addChild(projectile)
        projectile.physicsBody?.velocity = projectile.velocity
        projectiles.append(projectile)
        showMuzzleFlash(at: muzzle, color: .systemYellow)
        cameraShake = max(cameraShake, 4)

        for pedestrian in pedestrians where pedestrian.role == .civilian && pedestrian.position.distance(to: origin) < 560 {
            pedestrian.state = .fleeing
        }
    }

    private func firePoliceProjectile(from origin: CGPoint, toward target: CGPoint) {
        let direction = (target - origin).normalized
        let projectile = ProjectileNode(origin: origin + direction * 24, direction: direction, friendly: false)
        projectile.zPosition = GameLayer.effects
        addChild(projectile)
        projectile.physicsBody?.velocity = projectile.velocity
        projectiles.append(projectile)
        showMuzzleFlash(at: projectile.position, color: .systemBlue)
    }

    private func beginReload() {
        guard reloadRemaining <= 0, clipAmmo < 12, reserveAmmo > 0 else { return }
        reloadRemaining = 1.15
    }

    private func updateReload(_ dt: TimeInterval) {
        guard reloadRemaining > 0 else { return }
        reloadRemaining -= dt
        if reloadRemaining <= 0 {
            let needed = 12 - clipAmmo
            let loaded = min(needed, reserveAmmo)
            clipAmmo += loaded
            reserveAmmo -= loaded
            showBanner("RELOADED", color: .white)
        }
    }

    private func addWantedHeat(_ amount: CGFloat) {
        let oldLevel = wantedLevel
        wantedHeat = .clamped(wantedHeat + amount, 0, 5)
        lastCrimeTime = elapsedTime
        if wantedLevel > oldLevel {
            showBanner(wantedLevel == 1 ? "WITNESS REPORTED" : "HEAT LEVEL \(wantedLevel)", color: .systemRed)
        }
    }

    private func updateWantedLevel(_ dt: TimeInterval) {
        guard wantedHeat > 0 else { return }
        let nearbyPolice = pedestrians.contains {
            $0.role == .officer && $0.parent != nil && $0.position.distance(to: controlledPosition) < 720
        } || vehicles.contains {
            $0.isPolice && $0.parent != nil && $0.position.distance(to: controlledPosition) < 900
        }

        if elapsedTime - lastCrimeTime > 8 && !nearbyPolice {
            wantedHeat = max(0, wantedHeat - CGFloat(dt) * 0.24)
            if wantedHeat == 0 { showBanner("LOST THE HEAT", color: .systemTeal) }
        }
    }

    // MARK: - Vehicles and missions

    private func toggleVehicle() {
        if let vehicle = activeVehicle {
            exitVehicle(vehicle)
            return
        }

        guard let nearest = vehicles
            .filter({ $0.parent != nil && !$0.isDestroyed && !$0.occupied })
            .min(by: { $0.position.distance(to: player.position) < $1.position.distance(to: player.position) }),
              nearest.position.distance(to: player.position) < 92 else {
            showBanner("NO RIDE NEARBY", color: .white)
            return
        }

        enterVehicle(nearest)
    }

    private func enterVehicle(_ vehicle: VehicleNode) {
        activeVehicle = vehicle
        vehicle.occupied = true
        player.isInVehicle = true
        player.position = vehicle.position
        player.velocity = .zero
        trafficDirections.removeValue(forKey: ObjectIdentifier(vehicle))
        cameraShake = max(cameraShake, 2)

        if vehicle.isPolice {
            addWantedHeat(1.5)
            showBanner("POLICE CRUISER ACQUIRED", color: .systemBlue)
        } else {
            addWantedHeat(0.28)
            showBanner("RIDE ACQUIRED", color: .systemTeal)
        }
    }

    private func exitVehicle(_ vehicle: VehicleNode) {
        activeVehicle = nil
        vehicle.occupied = false
        let side = CGVector(dx: cos(vehicle.zRotation), dy: sin(vehicle.zRotation))
        player.position = vehicle.position + side * 62
        player.zRotation = vehicle.zRotation
        player.isInVehicle = false
        player.velocity = .zero
        player.physicsBody?.velocity = .zero
        if !vehicle.isPolice {
            trafficDirections[ObjectIdentifier(vehicle)] = CGVector(
                dx: -sin(vehicle.zRotation),
                dy: cos(vehicle.zRotation)
            )
        }
        showBanner("ON FOOT", color: .white)
    }

    private func interactWithMission() {
        guard activeMission == nil else { return }
        let start = missionStartPoint
        guard controlledPosition.distance(to: start) < 120 else {
            showBanner("FIND THE YELLOW JOB MARKER", color: .systemYellow)
            return
        }
        startNextMission()
    }

    private var missionStartPoint: CGPoint {
        guard !city.missionSpots.isEmpty else { return .zero }
        return city.missionSpots[missionIndex % city.missionSpots.count]
    }

    private func startNextMission() {
        let kinds = MissionKind.allCases
        let kind = kinds[missionIndex % kinds.count]
        switch kind {
        case .courier:
            let pickup = missionPoint(offset: 2)
            activeMission = ActiveMission(kind: kind, stage: 0, target: pickup, timer: 0)
            showBanner("NIGHT DROP STARTED", color: .systemYellow)
        case .boost:
            activeMission = ActiveMission(kind: kind, stage: 0, target: nil, timer: 0)
            showBanner("FIND A CAR", color: .systemYellow)
        case .getaway:
            activeMission = ActiveMission(kind: kind, stage: 0, target: nil, timer: 32)
            wantedHeat = max(wantedHeat, 3.15)
            lastCrimeTime = elapsedTime
            showBanner("SURVIVE THE CITY HEAT", color: .systemRed)
        }
    }

    private func missionPoint(offset: Int) -> CGPoint {
        guard !city.missionSpots.isEmpty else { return .zero }
        return city.missionSpots[(missionIndex + offset) % city.missionSpots.count]
    }

    private func updateMission(_ dt: TimeInterval) {
        guard var mission = activeMission else {
            missionMarker.isHidden = false
            missionMarker.position = missionStartPoint
            return
        }

        switch mission.kind {
        case .courier:
            if let target = mission.target, controlledPosition.distance(to: target) < 95 {
                if mission.stage == 0 {
                    mission.stage = 1
                    mission.target = missionPoint(offset: 5)
                    activeMission = mission
                    showBanner("PACKAGE SECURED", color: .systemTeal)
                } else {
                    completeMission(mission)
                    return
                }
            }
        case .boost:
            if mission.stage == 0, activeVehicle != nil {
                mission.stage = 1
                mission.target = missionPoint(offset: 4)
                activeMission = mission
                addWantedHeat(1.7)
                showBanner("DELIVER THE CAR", color: .systemYellow)
            } else if mission.stage == 1,
                      activeVehicle != nil,
                      let target = mission.target,
                      controlledPosition.distance(to: target) < 105 {
                completeMission(mission)
                return
            }
        case .getaway:
            mission.timer = max(0, mission.timer - dt)
            activeMission = mission
            if mission.timer <= 0 {
                wantedHeat = min(wantedHeat, 0.7)
                lastCrimeTime = elapsedTime - 12
                completeMission(mission)
                return
            }
        }

        updateMissionMarker(for: mission)
    }

    private func updateMissionMarker(for mission: ActiveMission) {
        if let target = mission.target {
            missionMarker.isHidden = false
            missionMarker.position = target
            missionRing.strokeColor = mission.kind == .boost ? .systemPink : .systemYellow
            missionBeam.fillColor = missionRing.strokeColor.withAlphaComponent(0.18)
        } else {
            missionMarker.isHidden = true
        }
    }

    private func completeMission(_ mission: ActiveMission) {
        cash += mission.kind.reward
        reserveAmmo = min(120, reserveAmmo + 18)
        player.addArmor(15)
        showBanner("JOB COMPLETE  +$\(mission.kind.reward)", color: .systemGreen)
        activeMission = nil
        missionIndex += 1
        missionMarker.isHidden = false
        missionMarker.position = missionStartPoint
    }

    // MARK: - Camera and HUD

    private func updateCamera(_ dt: TimeInterval) {
        let focus = controlledPosition
        var lookAhead = (mouseWorldLocation - focus) * 0.075
        if lookAhead.length > 155 { lookAhead = lookAhead.normalized * 155 }
        var target = focus + lookAhead

        if cameraShake > 0.2 {
            target.x += CGFloat.random(in: -cameraShake ... cameraShake)
            target.y += CGFloat.random(in: -cameraShake ... cameraShake)
            cameraShake *= 0.84
        } else {
            cameraShake = 0
        }

        let blend = min(CGFloat(dt) * 7.5, 1)
        cameraNode.position.x += (target.x - cameraNode.position.x) * blend
        cameraNode.position.y += (target.y - cameraNode.position.y) * blend

        let vehicleSpeed = activeVehicle?.currentSpeed ?? 0
        let targetScale: CGFloat = activeVehicle == nil ? 0.90 : 0.94 + min(vehicleSpeed / 1_300, 0.23)
        let scale = cameraNode.xScale + (targetScale - cameraNode.xScale) * min(CGFloat(dt) * 2.8, 1)
        cameraNode.setScale(scale)
    }

    private func updateHUD(_ dt: TimeInterval) {
        healthFill.xScale = max(0.001, player.health / PlayerNode.maxHealth)
        armorFill.xScale = max(0.001, player.armor / PlayerNode.maxArmor)
        cashLabel.text = "$\(cash.formatted(.number.grouping(.automatic)))"
        ammoLabel.text = reloadRemaining > 0 ? "RELOADING" : "\(clipAmmo)  /  \(reserveAmmo)"
        wantedLabel.text = wantedLevel == 0
            ? "☆☆☆☆☆"
            : String(repeating: "★", count: wantedLevel) + String(repeating: "☆", count: 5 - wantedLevel)
        wantedLabel.fontColor = wantedLevel >= 3 ? .systemRed : .systemYellow

        let position = controlledPosition
        if abs(position.x) < 600 && abs(position.y) < 600 {
            districtLabel.text = "MIDNIGHT MARKET"
        } else if position.y > 1_250 {
            districtLabel.text = "NORTH ORCHARD"
        } else if position.x < -1_250 {
            districtLabel.text = "GLASSHOUSE DOCKS"
        } else if position.x > 1_250 {
            districtLabel.text = "VIOLET HEIGHTS"
        } else if position.y < -1_250 {
            districtLabel.text = "SOUTHLINE INDUSTRIAL"
        } else {
            districtLabel.text = "BLACKBERRY CITY"
        }

        if let vehicle = activeVehicle {
            speedLabel.text = "\(Int(vehicle.currentSpeed * 0.19)) MPH"
        } else {
            speedLabel.text = ""
        }

        updateObjectiveText()
        updateInteractionPrompt()
        updateMinimap()

        if bannerRemaining > 0 {
            bannerRemaining -= dt
            if bannerRemaining <= 0 {
                bannerLabel.run(.fadeOut(withDuration: 0.25))
            }
        }
    }

    private func updateObjectiveText() {
        guard let mission = activeMission else {
            objectiveLabel.text = "FREE ROAM"
            return
        }
        switch mission.kind {
        case .courier:
            objectiveLabel.text = mission.stage == 0 ? "NIGHT DROP  •  COLLECT THE PACKAGE" : "NIGHT DROP  •  DELIVER THE PACKAGE"
        case .boost:
            objectiveLabel.text = mission.stage == 0 ? "BORROWED TIME  •  TAKE A VEHICLE" : "BORROWED TIME  •  REACH THE CHOP SHOP"
        case .getaway:
            objectiveLabel.text = "CITY HEAT  •  HOLD OUT \(Int(ceil(mission.timer)))s"
        }
    }

    private func updateInteractionPrompt() {
        if activeMission == nil && controlledPosition.distance(to: missionStartPoint) < 135 {
            promptLabel.text = "F  START \(MissionKind.allCases[missionIndex % MissionKind.allCases.count].title)"
            return
        }
        if activeVehicle != nil {
            promptLabel.text = "E  EXIT VEHICLE    •    SHIFT  HANDBRAKE"
            return
        }
        if let nearest = vehicles.filter({ !$0.occupied && !$0.isDestroyed && $0.parent != nil }).min(by: {
            $0.position.distance(to: player.position) < $1.position.distance(to: player.position)
        }), nearest.position.distance(to: player.position) < 105 {
            promptLabel.text = "E  ENTER \(nearest.isPolice ? "CRUISER" : "VEHICLE")"
        } else {
            promptLabel.text = "WASD MOVE    •    MOUSE FIRE    •    R RELOAD"
        }
    }

    private func updateMinimap() {
        let mapScale: CGFloat = 172 / WorldConfig.size.width
        minimapPlayer.position = CGPoint(x: controlledPosition.x * mapScale, y: controlledPosition.y * mapScale)
        minimapPlayer.zRotation = activeVehicle?.zRotation ?? player.zRotation

        let target: CGPoint
        if let mission = activeMission, let missionTarget = mission.target {
            target = missionTarget
            minimapTarget.isHidden = false
        } else if activeMission == nil {
            target = missionStartPoint
            minimapTarget.isHidden = false
        } else {
            target = .zero
            minimapTarget.isHidden = true
        }
        minimapTarget.position = CGPoint(x: target.x * mapScale, y: target.y * mapScale)
    }

    private func showBanner(_ text: String, color: NSColor) {
        bannerLabel.removeAllActions()
        bannerLabel.text = text
        bannerLabel.fontColor = color
        bannerLabel.alpha = 0
        bannerLabel.setScale(1.15)
        bannerLabel.run(.group([.fadeIn(withDuration: 0.16), .scale(to: 1, duration: 0.22)]))
        bannerRemaining = 2.15
    }

    // MARK: - Contacts, damage, and effects

    func didBegin(_ contact: SKPhysicsContact) {
        let first = contact.bodyA.node
        let second = contact.bodyB.node

        if let projectile = ancestor(of: ProjectileNode.self, from: first) ?? ancestor(of: ProjectileNode.self, from: second) {
            let other = ancestor(of: ProjectileNode.self, from: first) === projectile ? second : first
            handleProjectile(projectile, hit: other)
            return
        }

        if let pickup = ancestor(of: PickupNode.self, from: first) ?? ancestor(of: PickupNode.self, from: second),
           ancestor(of: PlayerNode.self, from: first) != nil || ancestor(of: PlayerNode.self, from: second) != nil {
            collect(pickup)
            return
        }

        let vehicle = ancestor(of: VehicleNode.self, from: first) ?? ancestor(of: VehicleNode.self, from: second)
        let pedestrian = ancestor(of: PedestrianNode.self, from: first) ?? ancestor(of: PedestrianNode.self, from: second)
        if let vehicle, let pedestrian, vehicle.currentSpeed > 72, pedestrian.state != .down {
            let defeated = pedestrian.applyDamage(min(150, vehicle.currentSpeed * 0.52))
            showImpact(at: pedestrian.position, color: .systemRed)
            if vehicle === activeVehicle {
                addWantedHeat(pedestrian.role == .officer ? 1.25 : 0.7)
            }
            if defeated { downPedestrian(pedestrian) }
            vehicle.velocity = vehicle.velocity * 0.78
            cameraShake = max(cameraShake, 9)
        }

        if let vehicle,
           (ancestor(of: PlayerNode.self, from: first) != nil || ancestor(of: PlayerNode.self, from: second) != nil),
           activeVehicle == nil,
           vehicle.currentSpeed > 145 {
            damagePlayer(vehicle.currentSpeed * 0.055)
        }
    }

    private func handleProjectile(_ projectile: ProjectileNode, hit node: SKNode?) {
        guard projectile.parent != nil else { return }

        if let pedestrian = ancestor(of: PedestrianNode.self, from: node) {
            guard pedestrian.state != .down else {
                projectile.removeFromParent()
                return
            }
            if projectile.friendly {
                let defeated = pedestrian.applyDamage(projectile.damage)
                showImpact(at: projectile.position, color: pedestrian.role == .officer ? .systemBlue : .systemRed)
                addWantedHeat(pedestrian.role == .officer ? 0.75 : 0.46)
                if defeated { downPedestrian(pedestrian) }
            }
            projectile.removeFromParent()
            return
        }

        if let vehicle = ancestor(of: VehicleNode.self, from: node) {
            if projectile.friendly {
                let destroyed = vehicle.applyDamage(projectile.damage * 0.72)
                showImpact(at: projectile.position, color: vehicle.isPolice ? .systemBlue : .systemOrange)
                if vehicle.isPolice { addWantedHeat(0.36) }
                if destroyed { destroyVehicle(vehicle) }
            } else if vehicle === activeVehicle {
                let destroyed = vehicle.applyDamage(projectile.damage * 0.65)
                if destroyed { destroyVehicle(vehicle) }
            }
            projectile.removeFromParent()
            return
        }

        if ancestor(of: PlayerNode.self, from: node) != nil {
            if !projectile.friendly { damagePlayer(projectile.damage) }
            projectile.removeFromParent()
            return
        }

        showImpact(at: projectile.position, color: projectile.friendly ? .systemYellow : .systemRed)
        projectile.removeFromParent()
    }

    private func collect(_ pickup: PickupNode) {
        guard pickup.parent != nil else { return }
        if pickup.kind == .cash {
            cash += pickup.value
        } else if !pickup.collect(by: player) {
            return
        }
        let color: NSColor = pickup.kind == .health ? .systemGreen : (pickup.kind == .armor ? .systemBlue : .systemYellow)
        showSpawnPulse(at: pickup.position, color: color)
        showBanner("\(pickup.kind == .health ? "HEALTH" : pickup.kind == .armor ? "ARMOR" : "CASH") +\(pickup.value)", color: color)
        pickup.removeFromParent()
    }

    private func damagePlayer(_ amount: CGFloat) {
        guard invulnerabilityTime <= 0, phase == .playing else { return }
        invulnerabilityTime = 0.19
        _ = player.applyDamage(amount)
        cameraShake = max(cameraShake, 11)

        let flash = SKShapeNode(rectOf: CGSize(width: max(size.width, 1_600), height: max(size.height, 1_000)))
        flash.fillColor = NSColor.systemRed.withAlphaComponent(0.17)
        flash.strokeColor = .clear
        flash.zPosition = -2
        hudRoot.addChild(flash)
        flash.run(.sequence([.fadeOut(withDuration: 0.22), .removeFromParent()]))
    }

    private func downPedestrian(_ pedestrian: PedestrianNode) {
        pedestrian.state = .down
        pedestrian.physicsBody?.velocity = .zero
        let position = pedestrian.position
        if Int.random(in: 0..<4) == 0 {
            let pickup = PickupNode(kind: .cash, value: Int.random(in: 45...130))
            pickup.position = position
            addChild(pickup)
        }
        pedestrian.run(.sequence([.wait(forDuration: 4.5), .fadeOut(withDuration: 0.8), .removeFromParent()]))
    }

    private func destroyVehicle(_ vehicle: VehicleNode) {
        guard vehicle.parent != nil else { return }
        let position = vehicle.position
        if vehicle === activeVehicle {
            activeVehicle = nil
            player.position = position + CGVector(dx: 70, dy: 0)
            player.isInVehicle = false
            damagePlayer(38)
        }
        showExplosion(at: position)
        cameraShake = max(cameraShake, 22)
        for pedestrian in pedestrians where pedestrian.parent != nil && pedestrian.position.distance(to: position) < 135 {
            if pedestrian.applyDamage(90) { downPedestrian(pedestrian) }
        }
        vehicle.removeFromParent()
    }

    private func ancestor<T: SKNode>(of type: T.Type, from node: SKNode?) -> T? {
        var current = node
        while let candidate = current {
            if let match = candidate as? T { return match }
            current = candidate.parent
        }
        return nil
    }

    private func showMuzzleFlash(at position: CGPoint, color: NSColor) {
        let flash = SKShapeNode(circleOfRadius: 8)
        flash.position = position
        flash.zPosition = GameLayer.effects + 3
        flash.fillColor = color
        flash.strokeColor = .white
        flash.glowWidth = 7
        addChild(flash)
        flash.run(.sequence([.group([.scale(to: 2.3, duration: 0.08), .fadeOut(withDuration: 0.1)]), .removeFromParent()]))
    }

    private func showImpact(at position: CGPoint, color: NSColor) {
        let spark = SKShapeNode(circleOfRadius: 5)
        spark.position = position
        spark.zPosition = GameLayer.effects + 4
        spark.fillColor = color
        spark.strokeColor = .white
        spark.glowWidth = 5
        addChild(spark)
        spark.run(.sequence([.group([.scale(to: 2.8, duration: 0.15), .fadeOut(withDuration: 0.18)]), .removeFromParent()]))
    }

    private func showSpawnPulse(at position: CGPoint, color: NSColor) {
        let ring = SKShapeNode(circleOfRadius: 20)
        ring.position = position
        ring.zPosition = GameLayer.effects
        ring.fillColor = .clear
        ring.strokeColor = color
        ring.lineWidth = 4
        ring.glowWidth = 5
        addChild(ring)
        ring.run(.sequence([.group([.scale(to: 4.2, duration: 0.5), .fadeOut(withDuration: 0.5)]), .removeFromParent()]))
    }

    private func showExplosion(at position: CGPoint) {
        let core = SKShapeNode(circleOfRadius: 22)
        core.position = position
        core.zPosition = GameLayer.effects + 8
        core.fillColor = .systemOrange
        core.strokeColor = .systemYellow
        core.lineWidth = 7
        core.glowWidth = 18
        addChild(core)
        core.run(.sequence([.group([.scale(to: 4.8, duration: 0.32), .fadeOut(withDuration: 0.4)]), .removeFromParent()]))

        for index in 0..<16 {
            let fragment = SKShapeNode(rectOf: CGSize(width: 5, height: 3), cornerRadius: 1)
            fragment.position = position
            fragment.zPosition = GameLayer.effects + 7
            fragment.fillColor = index.isMultiple(of: 2) ? .systemOrange : .systemYellow
            fragment.strokeColor = .clear
            addChild(fragment)
            let angle = CGFloat(index) / 16 * .pi * 2 + CGFloat.random(in: -0.16...0.16)
            let distance = CGFloat.random(in: 90...180)
            fragment.run(.sequence([
                .group([
                    .moveBy(x: cos(angle) * distance, y: sin(angle) * distance, duration: 0.48),
                    .rotate(byAngle: CGFloat.random(in: -4...4), duration: 0.48),
                    .fadeOut(withDuration: 0.48)
                ]),
                .removeFromParent()
            ]))
        }
    }

    private func showGameOver() {
        guard phase != .gameOver else { return }
        phase = .gameOver
        mouseHeld = false
        player.physicsBody?.velocity = .zero
        activeVehicle?.physicsBody?.velocity = .zero
        overlayRoot.removeAllChildren()

        let shade = SKShapeNode(rectOf: CGSize(width: max(size.width, 1_600), height: max(size.height, 1_000)))
        shade.fillColor = NSColor(calibratedRed: 0.08, green: 0.01, blue: 0.015, alpha: 0.82)
        shade.strokeColor = .clear
        overlayRoot.addChild(shade)

        let title = SKLabelNode(fontNamed: "AvenirNextCondensed-Heavy")
        title.text = "THE NIGHT WON"
        title.fontSize = 62
        title.fontColor = .white
        title.position.y = 45
        overlayRoot.addChild(title)

        let restart = SKLabelNode(fontNamed: "AvenirNext-Medium")
        restart.text = "PRESS RETURN TO START A NEW RUN"
        restart.fontSize = 16
        restart.fontColor = .systemYellow
        restart.position.y = -30
        overlayRoot.addChild(restart)
    }
}
