import CoreGraphics
import SpriteKit

struct CityLayout {
    struct Spawn {
        let position: CGPoint
        let rotation: CGFloat
    }

    let playerSpawn: CGPoint
    let roadRects: [CGRect]
    let buildingRects: [CGRect]
    let pedestrianSpawns: [CGPoint]
    let vehicleSpawns: [Spawn]
    let policeSpawns: [CGPoint]
    let missionSpots: [CGPoint]
}

@MainActor
enum CityBuilder {
    private enum District {
        case downtown
        case neighborhood
        case industrial
    }

    private static let mapName = "city.map"
    private static let cadence = WorldConfig.blockSize + WorldConfig.roadWidth
    private static let blockCenters: [CGFloat] = [-2_000, -1_200, -400, 400, 1_200, 2_000]
    private static let roadCenters: [CGFloat] = [-2_400, -1_600, -800, 0, 800, 1_600, 2_400]

    static func build(in world: SKNode) -> CityLayout {
        world.childNode(withName: mapName)?.removeFromParent()

        let map = SKNode()
        map.name = mapName
        world.addChild(map)

        var generator = SeededGenerator(seed: 0x4F52_4348_4152_442D)
        addGround(to: map, using: &generator)

        let roads = roadRectangles()
        addRoadGrid(to: map)

        var buildings: [CGRect] = []
        var pedestrians: [CGPoint] = []
        var buildingIndex = 0

        for row in blockCenters.indices {
            for column in blockCenters.indices {
                let center = CGPoint(x: blockCenters[column], y: blockCenters[row])
                addSidewalkBlock(at: center, to: map)

                switch (column, row) {
                case (2, 3):
                    addPark(at: center, to: map, using: &generator)
                    pedestrians.append(contentsOf: parkPedestrianSpawns(around: center))

                case (5, _):
                    addWaterfrontBlock(
                        at: center,
                        row: row,
                        to: map,
                        buildings: &buildings,
                        buildingIndex: &buildingIndex,
                        using: &generator
                    )
                    pedestrians.append(contentsOf: waterfrontPedestrianSpawns(around: center))

                case (0 ... 1, 0 ... 1):
                    addIndustrialBlock(
                        at: center,
                        to: map,
                        buildings: &buildings,
                        buildingIndex: &buildingIndex,
                        using: &generator
                    )
                    pedestrians.append(contentsOf: sidewalkPedestrianSpawns(around: center, using: &generator))

                default:
                    let district: District = (1 ... 4).contains(column) && (1 ... 4).contains(row)
                        ? .downtown
                        : .neighborhood
                    addBuildingBlock(
                        at: center,
                        district: district,
                        to: map,
                        buildings: &buildings,
                        buildingIndex: &buildingIndex,
                        using: &generator
                    )
                    pedestrians.append(contentsOf: sidewalkPedestrianSpawns(around: center, using: &generator))
                }

                addStreetFurniture(
                    at: center,
                    column: column,
                    row: row,
                    waterfront: column == 5,
                    to: map,
                    using: &generator
                )
            }
        }

        addDistrictLettering(to: map)

        let playerSpawn = CGPoint(x: -92, y: -58)
        let vehicleSpawns = makeVehicleSpawns(using: &generator)
        let policeSpawns = [
            CGPoint(x: -1_646, y: 1_200),
            CGPoint(x: 846, y: -1_200),
            CGPoint(x: 1_600, y: 446),
            CGPoint(x: -800, y: -1_954),
            CGPoint(x: 46, y: 2_000),
            CGPoint(x: 1_246, y: 0)
        ]
        let missionSpots = [
            CGPoint(x: 250, y: -122),
            CGPoint(x: -400, y: 400),
            CGPoint(x: -1_870, y: -1_455),
            CGPoint(x: 1_780, y: 1_200),
            CGPoint(x: 1_200, y: 1_722),
            CGPoint(x: -1_200, y: 122)
        ]

        return CityLayout(
            playerSpawn: playerSpawn,
            roadRects: roads,
            buildingRects: buildings,
            pedestrianSpawns: pedestrians,
            vehicleSpawns: vehicleSpawns,
            policeSpawns: policeSpawns,
            missionSpots: missionSpots
        )
    }

    private static func addGround(to map: SKNode, using generator: inout SeededGenerator) {
        let ground = SKShapeNode(rectOf: WorldConfig.size)
        ground.name = "city.ground"
        ground.fillColor = color(22, 27, 31)
        ground.strokeColor = color(8, 11, 14)
        ground.lineWidth = 10
        ground.zPosition = GameLayer.ground
        map.addChild(ground)

        let aggregate = CGMutablePath()
        for _ in 0 ..< 340 {
            let x = random(in: -WorldConfig.halfWidth ... WorldConfig.halfWidth, using: &generator)
            let y = random(in: -WorldConfig.halfHeight ... WorldConfig.halfHeight, using: &generator)
            let length = random(in: 2 ... 11, using: &generator)
            aggregate.move(to: CGPoint(x: x, y: y))
            aggregate.addLine(to: CGPoint(x: x + length, y: y + random(in: -1 ... 1, using: &generator)))
        }

        let grit = SKShapeNode(path: aggregate)
        grit.strokeColor = color(65, 72, 76, alpha: 0.24)
        grit.lineWidth = 1
        grit.zPosition = GameLayer.ground + 0.2
        map.addChild(grit)
    }

    private static func roadRectangles() -> [CGRect] {
        var rectangles: [CGRect] = []
        rectangles.reserveCapacity(roadCenters.count * 2)

        for center in roadCenters {
            rectangles.append(
                CGRect(
                    x: center - WorldConfig.roadWidth / 2,
                    y: -WorldConfig.halfHeight,
                    width: WorldConfig.roadWidth,
                    height: WorldConfig.size.height
                )
            )
            rectangles.append(
                CGRect(
                    x: -WorldConfig.halfWidth,
                    y: center - WorldConfig.roadWidth / 2,
                    width: WorldConfig.size.width,
                    height: WorldConfig.roadWidth
                )
            )
        }

        return rectangles
    }

    private static func addRoadGrid(to map: SKNode) {
        for center in roadCenters {
            let vertical = SKShapeNode(
                rectOf: CGSize(width: WorldConfig.roadWidth, height: WorldConfig.size.height)
            )
            vertical.position.x = center
            styleRoad(vertical)
            map.addChild(vertical)

            let horizontal = SKShapeNode(
                rectOf: CGSize(width: WorldConfig.size.width, height: WorldConfig.roadWidth)
            )
            horizontal.position.y = center
            styleRoad(horizontal)
            map.addChild(horizontal)
        }

        let curbPath = CGMutablePath()
        let halfRoad = WorldConfig.roadWidth / 2
        for center in roadCenters {
            curbPath.move(to: CGPoint(x: center - halfRoad, y: -WorldConfig.halfHeight))
            curbPath.addLine(to: CGPoint(x: center - halfRoad, y: WorldConfig.halfHeight))
            curbPath.move(to: CGPoint(x: center + halfRoad, y: -WorldConfig.halfHeight))
            curbPath.addLine(to: CGPoint(x: center + halfRoad, y: WorldConfig.halfHeight))
            curbPath.move(to: CGPoint(x: -WorldConfig.halfWidth, y: center - halfRoad))
            curbPath.addLine(to: CGPoint(x: WorldConfig.halfWidth, y: center - halfRoad))
            curbPath.move(to: CGPoint(x: -WorldConfig.halfWidth, y: center + halfRoad))
            curbPath.addLine(to: CGPoint(x: WorldConfig.halfWidth, y: center + halfRoad))
        }

        let curbs = SKShapeNode(path: curbPath)
        curbs.strokeColor = color(110, 118, 121, alpha: 0.6)
        curbs.lineWidth = 3
        curbs.zPosition = GameLayer.roads + 0.8
        map.addChild(curbs)

        addDashedLaneMarkings(to: map)
        addCrosswalks(to: map)
    }

    private static func styleRoad(_ road: SKShapeNode) {
        road.fillColor = color(34, 38, 43)
        road.strokeColor = color(16, 19, 23)
        road.lineWidth = 4
        road.zPosition = GameLayer.roads
    }

    private static func addDashedLaneMarkings(to map: SKNode) {
        let centerDashes = CGMutablePath()
        let laneDashes = CGMutablePath()
        let dashLength: CGFloat = 46
        let spacing: CGFloat = 104

        for roadCenter in roadCenters {
            var position = -WorldConfig.halfHeight + 28
            while position < WorldConfig.halfHeight {
                if !isInsideIntersection(position) {
                    centerDashes.move(to: CGPoint(x: roadCenter, y: position))
                    centerDashes.addLine(to: CGPoint(x: roadCenter, y: min(position + dashLength, WorldConfig.halfHeight)))

                    for offset: CGFloat in [-48, 48] {
                        laneDashes.move(to: CGPoint(x: roadCenter + offset, y: position))
                        laneDashes.addLine(
                            to: CGPoint(x: roadCenter + offset, y: min(position + dashLength, WorldConfig.halfHeight))
                        )
                    }
                }
                position += spacing
            }

            position = -WorldConfig.halfWidth + 28
            while position < WorldConfig.halfWidth {
                if !isInsideIntersection(position) {
                    centerDashes.move(to: CGPoint(x: position, y: roadCenter))
                    centerDashes.addLine(to: CGPoint(x: min(position + dashLength, WorldConfig.halfWidth), y: roadCenter))

                    for offset: CGFloat in [-48, 48] {
                        laneDashes.move(to: CGPoint(x: position, y: roadCenter + offset))
                        laneDashes.addLine(
                            to: CGPoint(x: min(position + dashLength, WorldConfig.halfWidth), y: roadCenter + offset)
                        )
                    }
                }
                position += spacing
            }
        }

        let yellowLines = SKShapeNode(path: centerDashes)
        yellowLines.strokeColor = color(238, 186, 63, alpha: 0.86)
        yellowLines.lineWidth = 5
        yellowLines.zPosition = GameLayer.roads + 1.2
        map.addChild(yellowLines)

        let whiteLines = SKShapeNode(path: laneDashes)
        whiteLines.strokeColor = color(206, 216, 218, alpha: 0.48)
        whiteLines.lineWidth = 2
        whiteLines.zPosition = GameLayer.roads + 1.1
        map.addChild(whiteLines)
    }

    private static func isInsideIntersection(_ coordinate: CGFloat) -> Bool {
        roadCenters.contains { abs(coordinate - $0) < WorldConfig.roadWidth * 0.68 }
    }

    private static func addCrosswalks(to map: SKNode) {
        let path = CGMutablePath()

        for x in roadCenters.dropFirst().dropLast() {
            for y in roadCenters.dropFirst().dropLast() where (Int((x + y) / cadence) & 1) == 0 {
                for stripe in -3 ... 3 {
                    let offset = CGFloat(stripe) * 18

                    path.move(to: CGPoint(x: x + offset, y: y + 69))
                    path.addLine(to: CGPoint(x: x + offset, y: y + 88))

                    path.move(to: CGPoint(x: x + 69, y: y + offset))
                    path.addLine(to: CGPoint(x: x + 88, y: y + offset))
                }
            }
        }

        let crosswalks = SKShapeNode(path: path)
        crosswalks.strokeColor = color(225, 231, 228, alpha: 0.42)
        crosswalks.lineWidth = 9
        crosswalks.zPosition = GameLayer.roads + 1.4
        map.addChild(crosswalks)
    }

    private static func addSidewalkBlock(at center: CGPoint, to map: SKNode) {
        let sidewalk = SKShapeNode(
            rectOf: CGSize(width: WorldConfig.blockSize, height: WorldConfig.blockSize),
            cornerRadius: 5
        )
        sidewalk.position = center
        sidewalk.fillColor = color(80, 87, 88)
        sidewalk.strokeColor = color(132, 139, 136)
        sidewalk.lineWidth = 4
        sidewalk.zPosition = GameLayer.roads + 2
        map.addChild(sidewalk)

        let seams = CGMutablePath()
        let inset = WorldConfig.blockSize / 2 - 28
        for offset in stride(from: -240 as CGFloat, through: 240, by: 80) {
            seams.move(to: CGPoint(x: center.x + offset, y: center.y - inset))
            seams.addLine(to: CGPoint(x: center.x + offset, y: center.y - WorldConfig.blockSize / 2))
            seams.move(to: CGPoint(x: center.x + offset, y: center.y + inset))
            seams.addLine(to: CGPoint(x: center.x + offset, y: center.y + WorldConfig.blockSize / 2))
            seams.move(to: CGPoint(x: center.x - inset, y: center.y + offset))
            seams.addLine(to: CGPoint(x: center.x - WorldConfig.blockSize / 2, y: center.y + offset))
            seams.move(to: CGPoint(x: center.x + inset, y: center.y + offset))
            seams.addLine(to: CGPoint(x: center.x + WorldConfig.blockSize / 2, y: center.y + offset))
        }

        let seamNode = SKShapeNode(path: seams)
        seamNode.strokeColor = color(48, 53, 55, alpha: 0.48)
        seamNode.lineWidth = 1
        seamNode.zPosition = GameLayer.roads + 2.1
        map.addChild(seamNode)
    }

    private static func addBuildingBlock(
        at center: CGPoint,
        district: District,
        to map: SKNode,
        buildings: inout [CGRect],
        buildingIndex: inout Int,
        using generator: inout SeededGenerator
    ) {
        let lot = SKShapeNode(rectOf: CGSize(width: 532, height: 532), cornerRadius: 7)
        lot.position = center
        lot.fillColor = district == .downtown ? color(47, 51, 55) : color(54, 58, 55)
        lot.strokeColor = color(26, 30, 32)
        lot.lineWidth = 3
        lot.zPosition = GameLayer.roads + 2.3
        map.addChild(lot)

        let pattern = Int(generator.next() % 6)
        let footprints = buildingFootprints(for: pattern, around: center)
        for rect in footprints {
            addBuilding(
                in: rect,
                district: district,
                index: buildingIndex,
                to: map,
                using: &generator
            )
            buildings.append(rect)
            buildingIndex += 1
        }

        if pattern == 2 || pattern == 5 {
            addPlazaDetails(at: CGPoint(x: center.x + 170, y: center.y + 170), to: map, using: &generator)
        }
    }

    private static func buildingFootprints(for pattern: Int, around center: CGPoint) -> [CGRect] {
        switch pattern {
        case 0:
            return [
                rect(center: CGPoint(x: center.x - 132, y: center.y), size: CGSize(width: 230, height: 470)),
                rect(center: CGPoint(x: center.x + 132, y: center.y), size: CGSize(width: 230, height: 470))
            ]

        case 1:
            return [
                rect(center: CGPoint(x: center.x - 125, y: center.y - 123), size: CGSize(width: 220, height: 214)),
                rect(center: CGPoint(x: center.x + 125, y: center.y - 123), size: CGSize(width: 220, height: 214)),
                rect(center: CGPoint(x: center.x - 125, y: center.y + 123), size: CGSize(width: 220, height: 214)),
                rect(center: CGPoint(x: center.x + 125, y: center.y + 123), size: CGSize(width: 220, height: 214))
            ]

        case 2:
            return [
                rect(center: CGPoint(x: center.x - 76, y: center.y + 42), size: CGSize(width: 336, height: 348)),
                rect(center: CGPoint(x: center.x + 190, y: center.y - 120), size: CGSize(width: 150, height: 204))
            ]

        case 3:
            return [
                rect(center: CGPoint(x: center.x, y: center.y - 174), size: CGSize(width: 468, height: 140)),
                rect(center: CGPoint(x: center.x, y: center.y), size: CGSize(width: 468, height: 166)),
                rect(center: CGPoint(x: center.x, y: center.y + 178), size: CGSize(width: 468, height: 132))
            ]

        case 4:
            return [
                rect(center: CGPoint(x: center.x - 177, y: center.y), size: CGSize(width: 148, height: 456)),
                rect(center: CGPoint(x: center.x + 177, y: center.y), size: CGSize(width: 148, height: 456)),
                rect(center: CGPoint(x: center.x, y: center.y + 171), size: CGSize(width: 184, height: 114))
            ]

        default:
            return [rect(center: center, size: CGSize(width: 386, height: 386))]
        }
    }

    private static func addBuilding(
        in rect: CGRect,
        district: District,
        index: Int,
        to map: SKNode,
        using generator: inout SeededGenerator
    ) {
        let building = SKShapeNode(rectOf: rect.size, cornerRadius: district == .industrial ? 3 : 9)
        building.name = "building.\(index)"
        building.position = CGPoint(x: rect.midX, y: rect.midY)

        let facadePalette: [SKColor]
        switch district {
        case .downtown:
            facadePalette = [color(39, 50, 61), color(55, 48, 62), color(46, 57, 60), color(65, 52, 54)]
        case .neighborhood:
            facadePalette = [color(69, 61, 55), color(56, 64, 68), color(73, 55, 58), color(57, 69, 58)]
        case .industrial:
            facadePalette = [color(66, 70, 70), color(73, 62, 52), color(54, 64, 68)]
        }

        let facade = choose(facadePalette, using: &generator)
        building.fillColor = facade
        building.strokeColor = color(16, 21, 25)
        building.lineWidth = 5
        building.zPosition = GameLayer.props + 1

        let shadow = SKShapeNode(rectOf: rect.size, cornerRadius: 9)
        shadow.position = CGPoint(x: 12, y: -13)
        shadow.fillColor = color(0, 0, 0, alpha: 0.38)
        shadow.strokeColor = .clear
        shadow.zPosition = -1
        building.addChild(shadow)

        let roofInset: CGFloat = district == .industrial ? 12 : 17
        let roofSize = CGSize(
            width: max(30, rect.width - roofInset * 2),
            height: max(30, rect.height - roofInset * 2)
        )
        let roof = SKShapeNode(rectOf: roofSize, cornerRadius: district == .industrial ? 2 : 6)
        roof.fillColor = shifted(facade, brightness: district == .downtown ? 0.11 : 0.07)
        roof.strokeColor = color(123, 135, 137, alpha: 0.25)
        roof.lineWidth = 2
        roof.zPosition = 1
        building.addChild(roof)

        addRoofDetails(to: building, size: roofSize, district: district, using: &generator)
        addWindows(to: building, size: rect.size, district: district, using: &generator)

        if district != .industrial && generator.next() % 4 == 0 && rect.width > 175 {
            addNeonSign(to: building, size: rect.size, using: &generator)
        }

        let physicsBody = SKPhysicsBody(rectangleOf: rect.size)
        physicsBody.isDynamic = false
        physicsBody.categoryBitMask = PhysicsCategory.building
        physicsBody.collisionBitMask = PhysicsCategory.player
            | PhysicsCategory.vehicle
            | PhysicsCategory.pedestrian
            | PhysicsCategory.police
        physicsBody.contactTestBitMask = PhysicsCategory.projectile
        physicsBody.friction = 0.8
        physicsBody.restitution = 0.08
        building.physicsBody = physicsBody

        map.addChild(building)
    }

    private static func addRoofDetails(
        to building: SKShapeNode,
        size: CGSize,
        district: District,
        using generator: inout SeededGenerator
    ) {
        let detailCount = district == .industrial ? 3 : 1 + Int(generator.next() % 3)
        for _ in 0 ..< detailCount {
            let maximumWidth = max(8, min(58, size.width * 0.23))
            let maximumHeight = max(8, min(42, size.height * 0.2))
            let width = random(in: min(18, maximumWidth) ... maximumWidth, using: &generator)
            let height = random(in: min(14, maximumHeight) ... maximumHeight, using: &generator)
            let unit = SKShapeNode(rectOf: CGSize(width: width, height: height), cornerRadius: 2)
            unit.position = CGPoint(
                x: random(in: (-size.width / 2 + width) ... (size.width / 2 - width), using: &generator),
                y: random(in: (-size.height / 2 + height) ... (size.height / 2 - height), using: &generator)
            )
            unit.fillColor = color(31, 38, 41)
            unit.strokeColor = color(139, 151, 151, alpha: 0.55)
            unit.lineWidth = 2
            unit.zPosition = 2
            building.addChild(unit)

            if district != .industrial {
                let fan = SKShapeNode(circleOfRadius: min(width, height) * 0.22)
                fan.fillColor = color(83, 95, 98)
                fan.strokeColor = color(19, 25, 28)
                fan.lineWidth = 1
                fan.zPosition = 0.2
                unit.addChild(fan)
            }
        }

        if district == .downtown && size.width > 330 && size.height > 330 && generator.next() % 3 == 0 {
            let helipad = SKShapeNode(circleOfRadius: 41)
            helipad.fillColor = color(31, 38, 43, alpha: 0.76)
            helipad.strokeColor = color(231, 211, 111, alpha: 0.72)
            helipad.lineWidth = 3
            helipad.zPosition = 2.5
            building.addChild(helipad)

            let label = SKLabelNode(fontNamed: "AvenirNextCondensed-Bold")
            label.text = "H"
            label.fontSize = 33
            label.fontColor = color(231, 211, 111, alpha: 0.82)
            label.verticalAlignmentMode = .center
            label.horizontalAlignmentMode = .center
            label.zPosition = 0.2
            helipad.addChild(label)
        }
    }

    private static func addWindows(
        to building: SKShapeNode,
        size: CGSize,
        district: District,
        using generator: inout SeededGenerator
    ) {
        guard district != .industrial else {
            let skylightCount = max(2, min(6, Int(size.width / 70)))
            for index in 0 ..< skylightCount {
                let x = (CGFloat(index) - CGFloat(skylightCount - 1) / 2) * min(64, size.width / CGFloat(skylightCount))
                let skylight = SKShapeNode(rectOf: CGSize(width: 32, height: max(18, size.height - 48)))
                skylight.position = CGPoint(x: x, y: 0)
                skylight.fillColor = color(91, 126, 132, alpha: 0.42)
                skylight.strokeColor = color(170, 185, 181, alpha: 0.2)
                skylight.lineWidth = 1
                skylight.zPosition = 1.5
                building.addChild(skylight)
            }
            return
        }

        let litPalette = [
            color(255, 207, 107),
            color(147, 222, 225),
            color(239, 126, 193),
            color(187, 218, 255)
        ]
        let horizontalCount = max(2, min(7, Int(size.width / 46)))
        let verticalCount = max(2, min(7, Int(size.height / 46)))

        for index in 0 ..< horizontalCount {
            let x = evenlySpaced(index: index, count: horizontalCount, extent: size.width - 42)
            for y in [-size.height / 2 + 9, size.height / 2 - 9] {
                let window = SKShapeNode(rectOf: CGSize(width: 17, height: 6), cornerRadius: 1)
                window.position = CGPoint(x: x, y: y)
                window.fillColor = generator.next() % 5 == 0
                    ? color(15, 21, 25)
                    : choose(litPalette, using: &generator)
                window.strokeColor = .clear
                window.zPosition = 2.1
                building.addChild(window)
            }
        }

        for index in 0 ..< verticalCount {
            let y = evenlySpaced(index: index, count: verticalCount, extent: size.height - 42)
            for x in [-size.width / 2 + 9, size.width / 2 - 9] {
                let window = SKShapeNode(rectOf: CGSize(width: 6, height: 17), cornerRadius: 1)
                window.position = CGPoint(x: x, y: y)
                window.fillColor = generator.next() % 5 == 0
                    ? color(15, 21, 25)
                    : choose(litPalette, using: &generator)
                window.strokeColor = .clear
                window.zPosition = 2.1
                building.addChild(window)
            }
        }
    }

    private static func addNeonSign(
        to building: SKShapeNode,
        size: CGSize,
        using generator: inout SeededGenerator
    ) {
        let words = ["NOIR", "NOVA", "ORCHARD", "24H", "ARCADE", "HOTEL"]
        let colors = [color(255, 58, 169), color(52, 232, 244), color(255, 117, 58), color(167, 94, 255)]
        let neonColor = choose(colors, using: &generator)

        let glow = SKShapeNode(rectOf: CGSize(width: min(size.width - 34, 122), height: 24), cornerRadius: 5)
        glow.position = CGPoint(x: 0, y: -size.height / 2 + 21)
        glow.fillColor = neonColor.withAlphaComponent(0.16)
        glow.strokeColor = neonColor.withAlphaComponent(0.48)
        glow.lineWidth = 3
        glow.zPosition = 3
        building.addChild(glow)

        let sign = SKLabelNode(fontNamed: "AvenirNextCondensed-Heavy")
        sign.text = choose(words, using: &generator)
        sign.fontSize = sign.text == "ORCHARD" ? 12 : 15
        sign.fontColor = neonColor
        sign.verticalAlignmentMode = .center
        sign.horizontalAlignmentMode = .center
        sign.zPosition = 0.5
        glow.addChild(sign)
    }

    private static func addPlazaDetails(
        at center: CGPoint,
        to map: SKNode,
        using generator: inout SeededGenerator
    ) {
        let plaza = SKShapeNode(rectOf: CGSize(width: 96, height: 96), cornerRadius: 8)
        plaza.position = center
        plaza.fillColor = color(101, 96, 91)
        plaza.strokeColor = color(155, 146, 130, alpha: 0.6)
        plaza.lineWidth = 2
        plaza.zPosition = GameLayer.props - 0.5
        map.addChild(plaza)

        let fountain = SKShapeNode(circleOfRadius: 26)
        fountain.position = center
        fountain.fillColor = color(39, 111, 134)
        fountain.strokeColor = color(152, 185, 188)
        fountain.lineWidth = 5
        fountain.zPosition = GameLayer.props
        map.addChild(fountain)

        for angle in stride(from: 0 as CGFloat, to: .pi * 2, by: .pi / 4) {
            let sparkle = SKShapeNode(circleOfRadius: random(in: 1.5 ... 3, using: &generator))
            sparkle.position = CGPoint(x: cos(angle) * 15, y: sin(angle) * 15)
            sparkle.fillColor = color(180, 235, 243, alpha: 0.8)
            sparkle.strokeColor = .clear
            sparkle.zPosition = 0.5
            fountain.addChild(sparkle)
        }
    }

    private static func addPark(
        at center: CGPoint,
        to map: SKNode,
        using generator: inout SeededGenerator
    ) {
        let lawn = SKShapeNode(rectOf: CGSize(width: 536, height: 536), cornerRadius: 22)
        lawn.position = center
        lawn.fillColor = color(43, 92, 58)
        lawn.strokeColor = color(68, 122, 76)
        lawn.lineWidth = 7
        lawn.zPosition = GameLayer.roads + 2.4
        map.addChild(lawn)

        let paths = CGMutablePath()
        paths.move(to: CGPoint(x: center.x - 264, y: center.y))
        paths.addCurve(
            to: CGPoint(x: center.x + 264, y: center.y + 16),
            control1: CGPoint(x: center.x - 100, y: center.y + 52),
            control2: CGPoint(x: center.x + 96, y: center.y - 52)
        )
        paths.move(to: CGPoint(x: center.x + 12, y: center.y - 264))
        paths.addCurve(
            to: CGPoint(x: center.x - 12, y: center.y + 264),
            control1: CGPoint(x: center.x - 50, y: center.y - 100),
            control2: CGPoint(x: center.x + 52, y: center.y + 110)
        )

        let walkingPaths = SKShapeNode(path: paths)
        walkingPaths.strokeColor = color(190, 170, 126)
        walkingPaths.lineWidth = 28
        walkingPaths.zPosition = GameLayer.roads + 2.6
        map.addChild(walkingPaths)

        let pathTrim = SKShapeNode(path: paths)
        pathTrim.strokeColor = color(225, 205, 157, alpha: 0.52)
        pathTrim.lineWidth = 2
        pathTrim.zPosition = GameLayer.roads + 2.7
        map.addChild(pathTrim)

        let pond = SKShapeNode(ellipseOf: CGSize(width: 142, height: 92))
        pond.position = CGPoint(x: center.x + 125, y: center.y + 118)
        pond.fillColor = color(35, 105, 119)
        pond.strokeColor = color(89, 151, 146)
        pond.lineWidth = 7
        pond.zPosition = GameLayer.props - 1
        map.addChild(pond)

        let treeOffsets: [CGPoint] = [
            CGPoint(x: -205, y: -190), CGPoint(x: -128, y: -145), CGPoint(x: 180, y: -185),
            CGPoint(x: 218, y: -72), CGPoint(x: -210, y: 98), CGPoint(x: -145, y: 195),
            CGPoint(x: 65, y: 205), CGPoint(x: 208, y: 205), CGPoint(x: 55, y: -116),
            CGPoint(x: -78, y: 86), CGPoint(x: -218, y: 215), CGPoint(x: 224, y: 72)
        ]
        for offset in treeOffsets {
            addTree(
                at: CGPoint(
                    x: center.x + offset.x + random(in: -9 ... 9, using: &generator),
                    y: center.y + offset.y + random(in: -9 ... 9, using: &generator)
                ),
                to: map,
                using: &generator
            )
        }

        for offset: CGFloat in [-96, 86] {
            addBench(at: CGPoint(x: center.x + offset, y: center.y - 28), rotation: 0.12, to: map)
        }
    }

    private static func addIndustrialBlock(
        at center: CGPoint,
        to map: SKNode,
        buildings: inout [CGRect],
        buildingIndex: inout Int,
        using generator: inout SeededGenerator
    ) {
        let yard = SKShapeNode(rectOf: CGSize(width: 536, height: 536), cornerRadius: 4)
        yard.position = center
        yard.fillColor = color(65, 67, 64)
        yard.strokeColor = color(105, 102, 91)
        yard.lineWidth = 4
        yard.zPosition = GameLayer.roads + 2.4
        map.addChild(yard)

        let warehouseRect = rect(
            center: CGPoint(x: center.x - 66, y: center.y + 72),
            size: CGSize(width: 362, height: 276)
        )
        addBuilding(
            in: warehouseRect,
            district: .industrial,
            index: buildingIndex,
            to: map,
            using: &generator
        )
        buildings.append(warehouseRect)
        buildingIndex += 1

        let containerColors = [color(129, 56, 44), color(38, 95, 110), color(139, 103, 42), color(56, 89, 66)]
        for row in 0 ..< 3 {
            for column in 0 ..< 2 {
                let size = CGSize(width: 86, height: 34)
                let position = CGPoint(
                    x: center.x + 155 + CGFloat(column) * 8,
                    y: center.y - 178 + CGFloat(row) * 48
                )
                let containerRect = rect(center: position, size: size)
                let container = SKShapeNode(rectOf: size, cornerRadius: 2)
                container.name = "building.\(buildingIndex)"
                container.position = position
                container.fillColor = choose(containerColors, using: &generator)
                container.strokeColor = color(26, 30, 31)
                container.lineWidth = 3
                container.zPosition = GameLayer.props + CGFloat(column) * 0.2

                let ribs = CGMutablePath()
                for x in stride(from: -32 as CGFloat, through: 32, by: 16) {
                    ribs.move(to: CGPoint(x: x, y: -13))
                    ribs.addLine(to: CGPoint(x: x, y: 13))
                }
                let ribNode = SKShapeNode(path: ribs)
                ribNode.strokeColor = color(230, 228, 210, alpha: 0.18)
                ribNode.lineWidth = 2
                ribNode.zPosition = 1
                container.addChild(ribNode)

                let body = SKPhysicsBody(rectangleOf: size)
                body.isDynamic = false
                body.categoryBitMask = PhysicsCategory.building
                body.collisionBitMask = PhysicsCategory.player | PhysicsCategory.vehicle | PhysicsCategory.pedestrian
                body.contactTestBitMask = PhysicsCategory.projectile
                container.physicsBody = body
                map.addChild(container)
                buildings.append(containerRect)
                buildingIndex += 1
            }
        }

        for offset: CGFloat in [-1, 1] {
            let tank = SKShapeNode(circleOfRadius: 37)
            tank.position = CGPoint(x: center.x - 176 + offset * 48, y: center.y - 184)
            tank.fillColor = color(116, 119, 112)
            tank.strokeColor = color(42, 46, 45)
            tank.lineWidth = 5
            tank.zPosition = GameLayer.props
            map.addChild(tank)

            let cap = SKShapeNode(circleOfRadius: 20)
            cap.fillColor = color(72, 77, 75)
            cap.strokeColor = color(154, 158, 149, alpha: 0.6)
            cap.lineWidth = 2
            cap.zPosition = 0.4
            tank.addChild(cap)
        }
    }

    private static func addWaterfrontBlock(
        at center: CGPoint,
        row: Int,
        to map: SKNode,
        buildings: inout [CGRect],
        buildingIndex: inout Int,
        using generator: inout SeededGenerator
    ) {
        let water = SKShapeNode(rectOf: CGSize(width: 390, height: 536), cornerRadius: 5)
        water.position = CGPoint(x: center.x + 73, y: center.y)
        water.fillColor = color(19, 72, 94)
        water.strokeColor = color(58, 119, 130)
        water.lineWidth = 5
        water.zPosition = GameLayer.roads + 2.4
        map.addChild(water)

        let wavePath = CGMutablePath()
        for y in stride(from: -225 as CGFloat, through: 225, by: 45) {
            for x in stride(from: -155 as CGFloat, through: 155, by: 62) {
                wavePath.move(to: CGPoint(x: center.x + 73 + x, y: center.y + y))
                wavePath.addCurve(
                    to: CGPoint(x: center.x + 103 + x, y: center.y + y),
                    control1: CGPoint(x: center.x + 83 + x, y: center.y + y + 7),
                    control2: CGPoint(x: center.x + 93 + x, y: center.y + y - 7)
                )
            }
        }
        let waves = SKShapeNode(path: wavePath)
        waves.strokeColor = color(97, 180, 190, alpha: 0.42)
        waves.lineWidth = 2
        waves.zPosition = GameLayer.roads + 2.6
        map.addChild(waves)

        let boardwalk = SKShapeNode(rectOf: CGSize(width: 136, height: 536), cornerRadius: 3)
        boardwalk.position = CGPoint(x: center.x - 193, y: center.y)
        boardwalk.fillColor = color(120, 91, 61)
        boardwalk.strokeColor = color(181, 145, 93)
        boardwalk.lineWidth = 4
        boardwalk.zPosition = GameLayer.props - 1
        map.addChild(boardwalk)

        let planks = CGMutablePath()
        for y in stride(from: -248 as CGFloat, through: 248, by: 22) {
            planks.move(to: CGPoint(x: center.x - 255, y: center.y + y))
            planks.addLine(to: CGPoint(x: center.x - 130, y: center.y + y))
        }
        let plankNode = SKShapeNode(path: planks)
        plankNode.strokeColor = color(59, 44, 33, alpha: 0.48)
        plankNode.lineWidth = 1
        plankNode.zPosition = GameLayer.props - 0.8
        map.addChild(plankNode)

        for yOffset: CGFloat in [-160, 70, 196] {
            let pier = SKShapeNode(rectOf: CGSize(width: 215, height: 28), cornerRadius: 2)
            pier.position = CGPoint(x: center.x - 39, y: center.y + yOffset)
            pier.fillColor = color(132, 96, 61)
            pier.strokeColor = color(51, 39, 31)
            pier.lineWidth = 3
            pier.zPosition = GameLayer.props - 0.6
            map.addChild(pier)

            for xOffset: CGFloat in [-86, 86] {
                let post = SKShapeNode(circleOfRadius: 5)
                post.position.x = xOffset
                post.fillColor = color(49, 37, 29)
                post.strokeColor = .clear
                post.zPosition = 0.2
                pier.addChild(post)
            }
        }

        if row == 1 || row == 4 {
            let kioskRect = rect(
                center: CGPoint(x: center.x - 195, y: center.y + (row == 1 ? 104 : -104)),
                size: CGSize(width: 92, height: 126)
            )
            addBuilding(
                in: kioskRect,
                district: .neighborhood,
                index: buildingIndex,
                to: map,
                using: &generator
            )
            buildings.append(kioskRect)
            buildingIndex += 1
        }

        if row % 2 == 0 {
            let boat = SKShapeNode(
                rectOf: CGSize(width: 30, height: 82),
                cornerRadius: 12
            )
            boat.position = CGPoint(x: center.x + 100, y: center.y + 46)
            boat.zRotation = row % 4 == 0 ? 0.12 : -0.08
            boat.fillColor = color(223, 218, 199)
            boat.strokeColor = color(24, 40, 48)
            boat.lineWidth = 3
            boat.zPosition = GameLayer.props - 0.2
            map.addChild(boat)

            let cabin = SKShapeNode(rectOf: CGSize(width: 20, height: 25), cornerRadius: 5)
            cabin.position.y = 8
            cabin.fillColor = color(60, 136, 154)
            cabin.strokeColor = .clear
            cabin.zPosition = 1
            boat.addChild(cabin)
        }
    }

    private static func addStreetFurniture(
        at center: CGPoint,
        column: Int,
        row: Int,
        waterfront: Bool,
        to map: SKNode,
        using generator: inout SeededGenerator
    ) {
        let lampOffsets: [CGPoint] = waterfront
            ? [CGPoint(x: -270, y: -260), CGPoint(x: -270, y: 260)]
            : [CGPoint(x: -270, y: -270), CGPoint(x: 270, y: 270)]
        for offset in lampOffsets {
            addLamp(at: CGPoint(x: center.x + offset.x, y: center.y + offset.y), to: map)
        }

        guard !waterfront, !(column == 2 && row == 3) else { return }

        if (column + row) % 2 == 0 {
            addTree(
                at: CGPoint(
                    x: center.x + 270,
                    y: center.y - 145 + random(in: -32 ... 32, using: &generator)
                ),
                to: map,
                using: &generator
            )
        }
        if (column * 3 + row) % 4 == 0 {
            addTree(
                at: CGPoint(
                    x: center.x - 270,
                    y: center.y + 145 + random(in: -30 ... 30, using: &generator)
                ),
                to: map,
                using: &generator
            )
        }
    }

    private static func addTree(
        at position: CGPoint,
        to map: SKNode,
        using generator: inout SeededGenerator
    ) {
        let shadow = SKShapeNode(ellipseOf: CGSize(width: 40, height: 31))
        shadow.position = CGPoint(x: position.x + 8, y: position.y - 8)
        shadow.fillColor = color(0, 0, 0, alpha: 0.3)
        shadow.strokeColor = .clear
        shadow.zPosition = GameLayer.props - 0.2
        map.addChild(shadow)

        let trunk = SKShapeNode(circleOfRadius: 6)
        trunk.position = position
        trunk.fillColor = color(83, 55, 34)
        trunk.strokeColor = color(37, 30, 24)
        trunk.lineWidth = 2
        trunk.zPosition = GameLayer.props
        map.addChild(trunk)

        let greens = [color(35, 101, 59), color(44, 116, 67), color(54, 124, 69), color(33, 89, 55)]
        let crown = SKShapeNode(circleOfRadius: random(in: 18 ... 23, using: &generator))
        crown.fillColor = choose(greens, using: &generator)
        crown.strokeColor = color(15, 57, 38)
        crown.lineWidth = 3
        crown.zPosition = 0.5
        trunk.addChild(crown)

        let highlight = SKShapeNode(circleOfRadius: 8)
        highlight.position = CGPoint(x: -7, y: 7)
        highlight.fillColor = color(103, 159, 89, alpha: 0.5)
        highlight.strokeColor = .clear
        highlight.zPosition = 0.2
        crown.addChild(highlight)
    }

    private static func addLamp(at position: CGPoint, to map: SKNode) {
        let halo = SKShapeNode(circleOfRadius: 22)
        halo.position = position
        halo.fillColor = color(255, 211, 117, alpha: 0.09)
        halo.strokeColor = color(255, 211, 117, alpha: 0.17)
        halo.lineWidth = 1
        halo.zPosition = GameLayer.props - 0.1
        map.addChild(halo)

        let lamp = SKShapeNode(circleOfRadius: 5)
        lamp.position = position
        lamp.fillColor = color(255, 226, 151)
        lamp.strokeColor = color(28, 31, 34)
        lamp.lineWidth = 3
        lamp.zPosition = GameLayer.props + 0.4
        map.addChild(lamp)
    }

    private static func addBench(at position: CGPoint, rotation: CGFloat, to map: SKNode) {
        let bench = SKShapeNode(rectOf: CGSize(width: 44, height: 12), cornerRadius: 2)
        bench.position = position
        bench.zRotation = rotation
        bench.fillColor = color(109, 70, 43)
        bench.strokeColor = color(46, 37, 30)
        bench.lineWidth = 2
        bench.zPosition = GameLayer.props
        map.addChild(bench)
    }

    private static func addDistrictLettering(to map: SKNode) {
        addGroundLabel("CINDER DOCKS", at: CGPoint(x: 1_835, y: 2_118), rotation: .pi / 2, to: map)
        addGroundLabel("FOUNDRY ROW", at: CGPoint(x: -1_850, y: -820), rotation: 0, to: map)
        addGroundLabel("VERDANT SQUARE", at: CGPoint(x: -400, y: 668), rotation: 0, to: map)
    }

    private static func addGroundLabel(
        _ text: String,
        at position: CGPoint,
        rotation: CGFloat,
        to map: SKNode
    ) {
        let label = SKLabelNode(fontNamed: "AvenirNextCondensed-DemiBold")
        label.text = text
        label.fontSize = 22
        label.fontColor = color(218, 220, 202, alpha: 0.34)
        label.position = position
        label.zRotation = rotation
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.zPosition = GameLayer.props - 0.4
        map.addChild(label)
    }

    private static func sidewalkPedestrianSpawns(
        around center: CGPoint,
        using generator: inout SeededGenerator
    ) -> [CGPoint] {
        let alongA = random(in: -205 ... 205, using: &generator)
        let alongB = random(in: -205 ... 205, using: &generator)
        let alongC = random(in: -205 ... 205, using: &generator)
        return [
            CGPoint(x: center.x + alongA, y: center.y + 278),
            CGPoint(x: center.x + 278, y: center.y + alongB),
            CGPoint(x: center.x + alongC, y: center.y - 278)
        ]
    }

    private static func parkPedestrianSpawns(around center: CGPoint) -> [CGPoint] {
        [
            CGPoint(x: center.x - 220, y: center.y),
            CGPoint(x: center.x - 90, y: center.y + 22),
            CGPoint(x: center.x + 45, y: center.y - 10),
            CGPoint(x: center.x + 220, y: center.y + 15),
            CGPoint(x: center.x + 12, y: center.y - 218),
            CGPoint(x: center.x - 4, y: center.y + 220)
        ]
    }

    private static func waterfrontPedestrianSpawns(around center: CGPoint) -> [CGPoint] {
        [
            CGPoint(x: center.x - 246, y: center.y - 214),
            CGPoint(x: center.x - 238, y: center.y - 46),
            CGPoint(x: center.x - 252, y: center.y + 164)
        ]
    }

    private static func makeVehicleSpawns(using generator: inout SeededGenerator) -> [CityLayout.Spawn] {
        var spawns: [CityLayout.Spawn] = []
        spawns.reserveCapacity(28)

        for (index, center) in roadCenters.dropFirst().dropLast().enumerated() {
            let firstBlock = blockCenters[(index * 2 + Int(generator.next() % 2)) % blockCenters.count]
            let secondBlock = blockCenters[(index * 2 + 3 + Int(generator.next() % 2)) % blockCenters.count]
            spawns.append(
                CityLayout.Spawn(
                    position: CGPoint(x: center + 46, y: firstBlock),
                    rotation: 0
                )
            )
            spawns.append(
                CityLayout.Spawn(
                    position: CGPoint(x: center - 46, y: secondBlock),
                    rotation: .pi
                )
            )

            let horizontalA = blockCenters[(index + 1 + Int(generator.next() % 2)) % blockCenters.count]
            let horizontalB = blockCenters[(index + 4 + Int(generator.next() % 2)) % blockCenters.count]
            spawns.append(
                CityLayout.Spawn(
                    position: CGPoint(x: horizontalA, y: center - 46),
                    rotation: -.pi / 2
                )
            )
            spawns.append(
                CityLayout.Spawn(
                    position: CGPoint(x: horizontalB, y: center + 46),
                    rotation: .pi / 2
                )
            )
        }

        spawns.append(CityLayout.Spawn(position: CGPoint(x: -2_000, y: 46), rotation: .pi / 2))
        spawns.append(CityLayout.Spawn(position: CGPoint(x: 1_200, y: -46), rotation: -.pi / 2))
        spawns.append(CityLayout.Spawn(position: CGPoint(x: 1_646, y: 2_000), rotation: 0))
        spawns.append(CityLayout.Spawn(position: CGPoint(x: -846, y: -400), rotation: .pi))
        return spawns
    }

    private static func rect(center: CGPoint, size: CGSize) -> CGRect {
        CGRect(
            x: center.x - size.width / 2,
            y: center.y - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    private static func evenlySpaced(index: Int, count: Int, extent: CGFloat) -> CGFloat {
        guard count > 1 else { return 0 }
        return -extent / 2 + CGFloat(index) * extent / CGFloat(count - 1)
    }

    private static func random(
        in range: ClosedRange<CGFloat>,
        using generator: inout SeededGenerator
    ) -> CGFloat {
        let unit = CGFloat(Double(generator.next()) / Double(UInt64.max))
        return range.lowerBound + (range.upperBound - range.lowerBound) * unit
    }

    private static func choose<Element>(
        _ elements: [Element],
        using generator: inout SeededGenerator
    ) -> Element {
        elements[Int(generator.next() % UInt64(elements.count))]
    }

    private static func color(
        _ red: CGFloat,
        _ green: CGFloat,
        _ blue: CGFloat,
        alpha: CGFloat = 1
    ) -> SKColor {
        SKColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
    }

    private static func shifted(_ color: SKColor, brightness: CGFloat) -> SKColor {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return SKColor(
            red: min(1, red + brightness),
            green: min(1, green + brightness),
            blue: min(1, blue + brightness),
            alpha: alpha
        )
    }
}
