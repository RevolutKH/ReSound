import Combine
import RealityKit
import SwiftUI
import UIKit

/// La stanza d'ascolto in 3D: giradischi, leva montata sulla piastra, cassa dei dischi.
/// Tutto costruito in codice con forme semplici, a misure vere (metri).
struct TurntableScene: UIViewRepresentable {
    let director: RoomDirector
    /// Il piatto gira (sta suonando).
    var spinning: Bool
    /// Braccio: nil = a riposo; altrimenti avanzamento nell'album (0…1).
    var armProgress: Double?
    /// Puntina sollevata (pausa).
    var armLifted: Bool
    /// Volume (0…1): muove anche il cursore sul giradischi.
    var volume: Float
    /// Disco corrente nella cassa.
    var crateIndex: Int
    var albums: [SlowAlbum]

    func makeCoordinator() -> RoomCoordinator { RoomCoordinator() }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(UIColor(red: 0.04, green: 0.035, blue: 0.05, alpha: 1))
        view.renderOptions.insert(.disableMotionBlur)
        context.coordinator.build(in: view)
        director.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        let c = context.coordinator
        director.coordinator = c
        c.coverLoader = director.coverLoader
        c.spinning = spinning
        c.setArm(progress: armProgress, lifted: armLifted)
        c.setVolume(volume)
        c.setAlbums(albums)
        c.setCrateIndex(crateIndex)
    }

    static func dismantleUIView(_ view: ARView, coordinator: RoomCoordinator) {
        coordinator.stop()
    }
}

/// Il "regista": SwiftUI gli chiede le azioni (arrivo, scelta del disco, rimetterlo via).
@MainActor
final class RoomDirector {
    weak var coordinator: RoomCoordinator?
    var coverLoader: ((String) async -> UIImage?)?
}

private struct CameraPose {
    var target: SIMD3<Float>
    var azimuth: Float
    var elevation: Float
    var fov: Float

    static func mix(_ a: CameraPose, _ b: CameraPose, _ t: Float) -> CameraPose {
        CameraPose(target: a.target + (b.target - a.target) * t,
                   azimuth: a.azimuth + (b.azimuth - a.azimuth) * t,
                   elevation: a.elevation + (b.elevation - a.elevation) * t,
                   fov: a.fov + (b.fov - a.fov) * t)
    }
}

private struct CameraMove {
    let from: CameraPose
    let to: CameraPose
    let start: Double
    let duration: Double
    let turns: Float
}

@MainActor
final class RoomCoordinator {
    var spinning = false
    var coverLoader: ((String) async -> UIImage?)?

    private weak var view: ARView?
    private let anchor = AnchorEntity(world: .zero)
    private let camera = PerspectiveCamera()
    private let platter = Entity()
    private let disc = Entity()
    private let discLabel = ModelEntity()
    private let armPivot = Entity()
    private let lever = Entity()
    private let leverPivot = Entity()
    private var leverLEDs: [ModelEntity] = []
    private let faderKnob = ModelEntity()
    private let crate = Entity()
    private let flyDisc = Entity()
    private let flyLabel = ModelEntity()
    private var updates: Cancellable?

    private var platterAngle: Float = 0
    private var armProgress: Double?
    private var armLifted = true
    private var lastOrbitTick = 0

    // Camera
    private let distance: Float = 4
    private var pose: CameraPose
    private var cameraMove: CameraMove?
    private var clock: Double = 0
    private var orbitTicking = false

    // Cassa
    private let crateCenter = SIMD3<Float>(0.02, 0, 0.66)
    private var albums: [SlowAlbum] = []
    private var records: [Entity] = []
    private var recordCovers: [ModelEntity] = []
    private var detached: Set<Int> = []
    private var crateIndex = 0
    private var loadedCovers: Set<Int> = []
    private var textureCache: [String: TextureResource] = [:]

    // Disco sul piatto e busta dietro al giradischi
    private var onPlatter: Int?
    private let sleeveRestPosition = SIMD3<Float>(-0.03, 0, -0.24)

    fileprivate static let turntablePose = CameraPose(target: [0.07, -0.02, 0.07], azimuth: 38, elevation: 33, fov: 11)
    fileprivate var cratePose: CameraPose { CameraPose(target: crateCenter + [0, 0.11, 0.03], azimuth: 0, elevation: 58, fov: 13) }

    // Leva sulla piastra, vicino all'angolo anteriore destro.
    private let leverBase = SIMD3<Float>(0.115, 0.067, 0.112)

    init() {
        pose = Self.turntablePose
    }

    // MARK: - Costruzione

    func build(in view: ARView) {
        self.view = view
        view.scene.addAnchor(anchor)
        anchor.addChild(camera)
        applyCamera(pose)

        let sun = DirectionalLight()
        sun.light.intensity = 2600
        sun.light.color = UIColor(red: 1, green: 0.95, blue: 0.9, alpha: 1)
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 3, depthBias: 2)
        sun.look(at: .zero, from: [-0.6, 1.4, 0.9], relativeTo: nil)
        anchor.addChild(sun)

        let warm = PointLight()
        warm.light.intensity = 9000
        warm.light.color = UIColor(red: 1, green: 0.55, blue: 0.3, alpha: 1)
        warm.light.attenuationRadius = 2
        warm.position = [0.5, 0.35, 0.6]
        anchor.addChild(warm)

        let fill = PointLight()
        fill.light.intensity = 6000
        fill.light.color = UIColor(red: 0.9, green: 0.85, blue: 1, alpha: 1)
        fill.light.attenuationRadius = 1.5
        fill.position = [0, 0.6, 0.75]
        anchor.addChild(fill)

        let floor = ModelEntity(mesh: .generatePlane(width: 5, depth: 5),
                                materials: [SimpleMaterial(color: UIColor(red: 0.06, green: 0.05, blue: 0.07, alpha: 1), roughness: 0.9, isMetallic: false)])
        anchor.addChild(floor)

        anchor.addChild(makeTurntable())
        crate.position = crateCenter
        anchor.addChild(crate)
        buildCrateBox()
        buildFlyDisc()

        updates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.tick(event.deltaTime) }
        }
    }

    func stop() {
        updates?.cancel()
        updates = nil
    }

    private static let graphite = SimpleMaterial(color: UIColor(red: 0.10, green: 0.09, blue: 0.12, alpha: 1), roughness: 0.55, isMetallic: false)
    private static let plateMat = SimpleMaterial(color: UIColor(red: 0.18, green: 0.16, blue: 0.20, alpha: 1), roughness: 0.32, isMetallic: true)
    private static let alu = SimpleMaterial(color: UIColor(red: 0.74, green: 0.72, blue: 0.76, alpha: 1), roughness: 0.22, isMetallic: true)
    private static let chrome = SimpleMaterial(color: .white, roughness: 0.06, isMetallic: true)
    private static let vinyl = SimpleMaterial(color: UIColor(red: 0.04, green: 0.035, blue: 0.045, alpha: 1), roughness: 0.18, isMetallic: false)
    private static let ledOn = UnlitMaterial(color: UIColor(red: 1, green: 0.48, blue: 0.24, alpha: 1))
    private static let ledOff = UnlitMaterial(color: UIColor(red: 0.23, green: 0.2, blue: 0.25, alpha: 1))
    private static let green = UnlitMaterial(color: UIColor(red: 0.29, green: 0.87, blue: 0.5, alpha: 1))

    @discardableResult
    private func add(_ mesh: MeshResource, _ material: RealityKit.Material, at position: SIMD3<Float>, to parent: Entity) -> ModelEntity {
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = position
        parent.addChild(entity)
        return entity
    }

    private func makeTurntable() -> Entity {
        let root = Entity()
        let felt = SimpleMaterial(color: UIColor(red: 0.08, green: 0.07, blue: 0.09, alpha: 1), roughness: 1, isMetallic: false)

        for x: Float in [-0.175, 0.175] {
            for z: Float in [-0.125, 0.125] {
                add(.generateCylinder(height: 0.015, radius: 0.022), Self.alu, at: [x, 0.0075, z], to: root)
            }
        }
        add(.generateBox(width: 0.44, height: 0.045, depth: 0.34, cornerRadius: 0.006), Self.graphite, at: [0, 0.0375, 0], to: root)
        add(.generateBox(width: 0.44, height: 0.007, depth: 0.34, cornerRadius: 0.003), Self.plateMat, at: [0, 0.0635, 0], to: root)
        // Linea LED frontale, a puntini.
        let dotMesh = MeshResource.generateBox(size: 0.0028)
        var x: Float = -0.19
        while x < 0.06 {
            add(dotMesh, Self.ledOn, at: [x, 0.045, 0.1702], to: root)
            x += 0.008
        }

        // Piatto con strobo, tappetino, disco, etichetta, perno.
        platter.position = [-0.05, 0.067, 0]
        root.addChild(platter)
        add(.generateCylinder(height: 0.018, radius: 0.15), Self.alu, at: [0, 0.009, 0], to: platter)
        let strobe = MeshResource.generateBox(size: 0.0024)
        for i in 0..<120 {
            let a = Float(i) / 120 * 2 * .pi
            add(strobe, Self.ledOn, at: [cos(a) * 0.1505, 0.013, sin(a) * 0.1505], to: platter)
        }
        add(.generateCylinder(height: 0.002, radius: 0.146), felt, at: [0, 0.019, 0], to: platter)
        disc.position = [0, 0.021, 0]
        platter.addChild(disc)
        buildDisc(in: disc, label: discLabel)
        disc.isEnabled = false
        add(.generateCylinder(height: 0.014, radius: 0.0035), Self.chrome, at: [0, 0.026, 0], to: platter)

        // Base del braccio, torretta, antiskating.
        add(.generateCylinder(height: 0.008, radius: 0.038), Self.plateMat, at: [0.17, 0.071, -0.10], to: root)
        add(.generateCylinder(height: 0.026, radius: 0.015), Self.alu, at: [0.17, 0.088, -0.10], to: root)
        add(.generateCylinder(height: 0.006, radius: 0.012), Self.alu, at: [0.132, 0.070, -0.14], to: root)

        // Braccio.
        armPivot.position = [0.17, 0.116, -0.10]
        root.addChild(armPivot)
        let tube = add(.generateCylinder(height: 0.214, radius: 0.0032), Self.chrome, at: [0, 0, 0.095], to: armPivot)
        tube.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        let weight = add(.generateCylinder(height: 0.04, radius: 0.017), Self.alu, at: [0, 0, -0.045], to: armPivot)
        weight.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        let shell = Entity()
        shell.position = [0, -0.002, 0.2]
        shell.orientation = simd_quatf(angle: -22 * .pi / 180, axis: [0, 1, 0])
        armPivot.addChild(shell)
        add(.generateBox(width: 0.024, height: 0.005, depth: 0.05, cornerRadius: 0.002), Self.alu, at: [0, 0, 0.022], to: shell)
        add(.generateBox(width: 0.016, height: 0.01, depth: 0.024, cornerRadius: 0.002), Self.ledOn, at: [0, -0.008, 0.026], to: shell)
        add(.generateBox(width: 0.018, height: 0.003, depth: 0.005), Self.chrome, at: [0.018, 0.001, 0.036], to: shell)

        // Appoggio del braccio, leva di sollevamento, accensione, tasti 33/45.
        add(.generateCylinder(height: 0.026, radius: 0.006), Self.alu, at: [0.19, 0.08, 0.10], to: root)
        add(.generateBox(width: 0.018, height: 0.01, depth: 0.04, cornerRadius: 0.002), Self.plateMat, at: [0.203, 0.072, -0.03], to: root)
        add(.generateCylinder(height: 0.012, radius: 0.015), Self.alu, at: [0.196, 0.073, -0.075], to: root)
        add(.generateSphere(radius: 0.0025), Self.green, at: [0.196, 0.0795, -0.085], to: root)
        for (i, on) in [true, false].enumerated() {
            let key = add(.generateBox(width: 0.032, height: 0.005, depth: 0.018, cornerRadius: 0.002), Self.graphite,
                          at: [0.0 + Float(i) * 0.038, 0.0695, 0.145], to: root)
            add(.generateSphere(radius: 0.002), on ? Self.green : Self.ledOff, at: [0.011, 0.003, 0], to: key)
        }
        // Cursore del volume, come quello dei giradischi da DJ.
        add(.generateBox(width: 0.007, height: 0.0012, depth: 0.1, cornerRadius: 0.0005),
            UnlitMaterial(color: UIColor(red: 0.02, green: 0.02, blue: 0.025, alpha: 1)), at: [0.205, 0.0672, 0.035], to: root)
        for i in 0...10 {
            add(.generateBox(width: 0.005, height: 0.0008, depth: 0.0008), Self.alu,
                at: [0.196, 0.0672, -0.015 + Float(i) * 0.01], to: root)
        }
        faderKnob.model = ModelComponent(mesh: .generateBox(width: 0.016, height: 0.008, depth: 0.011, cornerRadius: 0.0015),
                                         materials: [Self.alu])
        faderKnob.position = [0.205, 0.0715, 0.035]
        root.addChild(faderKnob)
        add(.generateBox(width: 0.0165, height: 0.0006, depth: 0.0015), UnlitMaterial(color: .black), at: [0, 0.004, 0], to: faderKnob)
        // Cerniere del coperchio.
        for hx: Float in [-0.13, 0.13] {
            add(.generateBox(width: 0.054, height: 0.012, depth: 0.012, cornerRadius: 0.002), Self.alu, at: [hx, 0.073, -0.162], to: root)
        }

        buildLever()
        root.addChild(lever)
        armPivot.orientation = simd_quatf(angle: 0, axis: [0, 1, 0])
        return root
    }

    private func buildDisc(in parent: Entity, label: ModelEntity) {
        add(.generateCylinder(height: 0.002, radius: 0.1435), Self.vinyl, at: [0, 0.001, 0], to: parent)
        let ring = SimpleMaterial(color: UIColor(red: 0.09, green: 0.085, blue: 0.1, alpha: 1), roughness: 0.3, isMetallic: false)
        for r: Float in [0.128, 0.105, 0.082] {
            add(.generateCylinder(height: 0.0021, radius: r), ring, at: [0, 0.001, 0], to: parent)
            add(.generateCylinder(height: 0.0022, radius: r - 0.0012), Self.vinyl, at: [0, 0.001, 0], to: parent)
        }
        label.model = ModelComponent(mesh: .generatePlane(width: 0.096, depth: 0.096, cornerRadius: 0.048),
                                     materials: [UnlitMaterial(color: UIColor(red: 0.9, green: 0.45, blue: 0.2, alpha: 1))])
        label.position = [0, 0.00235, 0]
        parent.addChild(label)
    }

    /// La leva vera, sulla piastra: tasto scuro con LED a puntini, dado, boccola e asta cromata.
    private func buildLever() {
        lever.position = leverBase
        add(.generateBox(width: 0.036, height: 0.012, depth: 0.036, cornerRadius: 0.008), Self.graphite, at: [0, 0.006, 0], to: lever)
        // LED a puntini lungo un quadrato.
        let dot = MeshResource.generateSphere(radius: 0.0008)
        let half: Float = 0.0125
        var points: [SIMD2<Float>] = []
        for i in 0..<7 {
            let t = -half + Float(i) / 6 * (2 * half)
            points.append([t, -half - 0.001])
            points.append([t, half + 0.001])
            points.append([-half - 0.001, t])
            points.append([half + 0.001, t])
        }
        for p in points {
            leverLEDs.append(add(dot, Self.ledOff, at: [p.x, 0.0121, p.y], to: lever))
        }
        add(.generateCylinder(height: 0.0015, radius: 0.0085), Self.chrome, at: [0, 0.0128, 0], to: lever)
        add(.generateCylinder(height: 0.003, radius: 0.0066), Self.alu, at: [0, 0.015, 0], to: lever)
        add(.generateCylinder(height: 0.006, radius: 0.0042), Self.chrome, at: [0, 0.0195, 0], to: lever)
        add(.generateCylinder(height: 0.0003, radius: 0.0026), UnlitMaterial(color: .black), at: [0, 0.0226, 0], to: lever)
        leverPivot.position = [0, 0.019, 0]
        lever.addChild(leverPivot)
        // Asta in un pezzo: più sottile alla base, più larga in cima, punta tonda.
        add(.generateCylinder(height: 0.009, radius: 0.0011), Self.chrome, at: [0, 0.0045, 0], to: leverPivot)
        add(.generateCylinder(height: 0.005, radius: 0.0014), Self.chrome, at: [0, 0.011, 0], to: leverPivot)
        add(.generateCylinder(height: 0.003, radius: 0.0017), Self.chrome, at: [0, 0.0145, 0], to: leverPivot)
        add(.generateSphere(radius: 0.0017), Self.chrome, at: [0, 0.016, 0], to: leverPivot)
        setLever(up: false, animated: false)
    }

    /// Leva su (SLOW): l'asta pende verso il fondo; giù (HOME): verso di te.
    func setLever(up: Bool, animated: Bool) {
        let angle: Float = (up ? -25 : 25) * .pi / 180
        var t = leverPivot.transform
        t.rotation = simd_quatf(angle: angle, axis: [1, 0, 0])
        if animated {
            leverPivot.move(to: t, relativeTo: lever, duration: 0.18, timingFunction: .easeIn)
        } else {
            leverPivot.transform = t
        }
        for led in leverLEDs { led.model?.materials = [up ? Self.ledOn : Self.ledOff] }
    }

    func setLeverVisible(_ visible: Bool) {
        lever.isEnabled = visible
    }

    // MARK: - Cassa

    private func buildCrateBox() {
        let wood = SimpleMaterial(color: UIColor(red: 0.16, green: 0.14, blue: 0.18, alpha: 1), roughness: 0.7, isMetallic: false)
        let inner = SimpleMaterial(color: UIColor(red: 0.07, green: 0.06, blue: 0.08, alpha: 1), roughness: 0.9, isMetallic: false)
        add(.generateBox(width: 0.37, height: 0.012, depth: 0.37, cornerRadius: 0.004), inner, at: [0, 0.006, 0], to: crate)
        add(.generateBox(width: 0.37, height: 0.13, depth: 0.012, cornerRadius: 0.004), wood, at: [0, 0.065, 0.179], to: crate)
        add(.generateBox(width: 0.37, height: 0.2, depth: 0.012, cornerRadius: 0.004), wood, at: [0, 0.1, -0.179], to: crate)
        add(.generateBox(width: 0.012, height: 0.2, depth: 0.37, cornerRadius: 0.004), wood, at: [-0.179, 0.1, 0], to: crate)
        add(.generateBox(width: 0.012, height: 0.2, depth: 0.37, cornerRadius: 0.004), wood, at: [0.179, 0.1, 0], to: crate)
        // Striscia LED a puntini sul fronte.
        let dot = MeshResource.generateSphere(radius: 0.0016)
        var x: Float = -0.15
        while x <= 0.15 {
            add(dot, Self.ledOn, at: [x, 0.11, 0.1855], to: crate)
            x += 0.01
        }
    }

    func setAlbums(_ list: [SlowAlbum]) {
        guard list.map(\.id) != albums.map(\.id) else { return }
        albums = list
        for record in records { record.removeFromParent() }
        records = []
        recordCovers = []
        loadedCovers = []
        detached = []
        onPlatter = nil
        let sleeveMesh = MeshResource.generateBox(width: 0.315, height: 0.315, depth: 0.003, cornerRadius: 0.001)
        let coverMesh = MeshResource.generatePlane(width: 0.31, height: 0.31)
        let card = SimpleMaterial(color: UIColor(red: 0.78, green: 0.74, blue: 0.68, alpha: 1), roughness: 0.9, isMetallic: false)
        let back = SimpleMaterial(color: UIColor(red: 0.12, green: 0.11, blue: 0.13, alpha: 1), roughness: 0.85, isMetallic: false)
        let blank = SimpleMaterial(color: UIColor(red: 0.2, green: 0.18, blue: 0.22, alpha: 1), roughness: 0.8, isMetallic: false)
        for _ in list.indices {
            let hinge = Entity()
            add(sleeveMesh, card, at: [0, 0.1575, 0], to: hinge)
            let cover = add(coverMesh, blank, at: [0, 0.1575, 0.0016], to: hinge)
            let backFace = add(coverMesh, back, at: [0, 0.1575, -0.0016], to: hinge)
            backFace.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0])
            hinge.isEnabled = false
            crate.addChild(hinge)
            records.append(hinge)
            recordCovers.append(cover)
        }
        crateIndex = min(crateIndex, max(list.count - 1, 0))
        layoutCrate(immediate: true)
    }

    func setCrateIndex(_ index: Int) {
        guard index != crateIndex, albums.indices.contains(index) else { return }
        crateIndex = index
        loadCovers()
    }

    /// Dove sta ogni disco: quelli già sfogliati sono ribaltati in avanti, gli altri in piedi dietro.
    private func crateTarget(_ k: Int) -> (position: SIMD3<Float>, rotation: simd_quatf, visible: Bool) {
        let front: Float = 0.04
        let i = crateIndex
        if k < i {
            let n = Float(i - k)
            let angle: Float = 56 * .pi / 180
            return ([0, 0.012, front + 0.014 + (n - 1) * 0.0055], simd_quatf(angle: angle, axis: [1, 0, 0]), i - k <= 14)
        } else {
            let n = Float(k - i)
            let z = front - n * 0.0065
            let angle: Float = (k == i ? -9 : -7) * .pi / 180
            return ([0, 0.012, z], simd_quatf(angle: angle, axis: [1, 0, 0]), z > -0.165)
        }
    }

    private func layoutCrate(immediate: Bool, dt: Double = 0) {
        let k = immediate ? Float(1) : Float(1 - exp(-dt * 14))
        for (index, record) in records.enumerated() where !detached.contains(index) {
            let target = crateTarget(index)
            record.isEnabled = target.visible
            guard target.visible else { continue }
            record.position = immediate ? target.position : record.position + (target.position - record.position) * k
            record.orientation = immediate ? target.rotation : simd_slerp(record.orientation, target.rotation, k)
        }
        if immediate { loadCovers() }
    }

    private func loadCovers() {
        guard !albums.isEmpty else { return }
        let lo = max(crateIndex - 6, 0)
        let hi = min(crateIndex + 14, albums.count - 1)
        guard lo <= hi else { return }
        for k in lo...hi where !loadedCovers.contains(k) {
            loadedCovers.insert(k)
            let album = albums[k]
            Task { @MainActor [weak self] in
                guard let self, let texture = await self.texture(for: album.coverArt), self.recordCovers.indices.contains(k) else { return }
                var material = UnlitMaterial()
                material.color = .init(tint: .white, texture: .init(texture))
                self.recordCovers[k].model?.materials = [material]
            }
        }
    }

    private func texture(for coverArt: String?) async -> TextureResource? {
        guard let coverArt else { return nil }
        if let cached = textureCache[coverArt] { return cached }
        guard let image = await coverLoader?(coverArt), let cg = image.cgImage,
              let texture = try? TextureResource.generate(from: cg, options: .init(semantic: .color)) else { return nil }
        textureCache[coverArt] = texture
        return texture
    }

    // MARK: - Scegliere un disco e rimetterlo via

    private func buildFlyDisc() {
        buildDisc(in: flyDisc, label: flyLabel)
        flyDisc.isEnabled = false
        anchor.addChild(flyDisc)
    }

    private func world(of entity: Entity) -> Transform {
        Transform(matrix: entity.transformMatrix(relativeTo: nil))
    }

    /// Orientamento che mette la faccia +z (la copertina) verso la camera.
    private func facing(_ camera: SIMD3<Float>, from position: SIMD3<Float>) -> simd_quatf {
        let probe = Entity()
        // look(at:) punta il -z verso il bersaglio: guardando dalla parte opposta, il +z guarda la camera.
        probe.look(at: position - (camera - position), from: position, relativeTo: nil)
        return probe.orientation(relativeTo: nil)
    }

    private func presentPose(cameraAt cam: SIMD3<Float>) -> Transform {
        let center = cratePose.target + [0, 0.05, 0]
        let towards = simd_normalize(cam - center)
        let position = center + towards * 0.9 - [0, 0.15, 0]
        return Transform(scale: [1, 1, 1], rotation: facing(cam, from: position + [0, 0.1575, 0]), translation: position)
    }

    /// 1. il disco si alza dalla cassa, 2. arriva in primo piano, 3. il vinile sfila dalla busta,
    /// ruota sull'asse orizzontale e si posa sul piatto; la busta va in piedi dietro al giradischi.
    func pick(_ index: Int, completion: @escaping () -> Void) {
        guard records.indices.contains(index) else { return }
        let record = records[index]
        detached.insert(index)
        let album = albums[index]
        Task { @MainActor [weak self] in
            guard let self else { return }
            // 1. Su, fuori dalla cassa.
            var lift = self.world(of: record)
            lift.translation += [0, 0.34, 0]
            lift.rotation = simd_quatf(angle: -0.25, axis: [1, 0, 0])
            record.move(to: lift, relativeTo: nil, duration: 0.55, timingFunction: .easeOut)
            Haptics.play(.click)
            try? await Task.sleep(for: .seconds(0.6))

            // 2. In primo piano, girato verso di te: si presenta.
            let present = self.presentPose(cameraAt: self.cameraPosition(for: self.cratePose))
            record.move(to: present, relativeTo: nil, duration: 0.7, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(0.7))
            Haptics.play(.open)
            try? await Task.sleep(for: .seconds(0.7))

            // 3. Il vinile sfila dalla busta.
            if let texture = await self.texture(for: album.coverArt) {
                var material = UnlitMaterial()
                material.color = .init(tint: .white, texture: .init(texture))
                self.flyLabel.model?.materials = [material]
                self.discLabel.model?.materials = [material]
            }
            let sleeve = self.world(of: record)
            let sleeveCenter = sleeve.translation + sleeve.rotation.act([0, 0.1575, 0])
            var inSleeve = Transform()
            inSleeve.translation = sleeveCenter + sleeve.rotation.act([0, 0, -0.0005])
            inSleeve.rotation = sleeve.rotation * simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            self.flyDisc.transform = inSleeve
            self.flyDisc.isEnabled = true
            var out = inSleeve
            out.translation = sleeveCenter + sleeve.rotation.act([0.2, 0, 0.004])
            self.flyDisc.move(to: out, relativeTo: nil, duration: 0.65, timingFunction: .easeInOut)
            Task { @MainActor in
                for _ in 0..<6 {
                    Haptics.play(.tick)
                    try? await Task.sleep(for: .seconds(0.09))
                }
            }
            try? await Task.sleep(for: .seconds(0.8))

            // 4. Ruota sull'asse orizzontale e vola sul piatto, mentre la camera torna al giradischi.
            self.animateCamera(to: Self.turntablePose, duration: 1.5)
            let landing = self.world(of: self.disc)
            var above = landing
            above.translation += [0, 0.05, 0]
            self.flyDisc.move(to: above, relativeTo: nil, duration: 1.3, timingFunction: .easeInOut)
            // La busta va in piedi, appoggiata dietro al giradischi.
            let rest = Transform(scale: [1, 1, 1], rotation: simd_quatf(angle: -12 * .pi / 180, axis: [1, 0, 0]),
                                 translation: self.sleeveRestPosition)
            record.move(to: rest, relativeTo: nil, duration: 1.4, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(1.35))
            self.flyDisc.move(to: landing, relativeTo: nil, duration: 0.35, timingFunction: .easeIn)
            try? await Task.sleep(for: .seconds(0.35))
            Haptics.play(.medium)
            self.flyDisc.isEnabled = false
            self.disc.isEnabled = true
            self.onPlatter = index
            completion()
        }
    }

    /// Scorri in alto sul disco: il vinile torna nella sua busta e la busta nella cassa.
    func putBack(completion: @escaping () -> Void) {
        guard let index = onPlatter, records.indices.contains(index) else {
            disc.isEnabled = false
            completion()
            return
        }
        let record = records[index]
        Task { @MainActor [weak self] in
            guard let self else { return }
            // Il disco si alza dal piatto.
            self.flyDisc.transform = self.world(of: self.disc)
            self.flyDisc.isEnabled = true
            self.disc.isEnabled = false
            var up = self.flyDisc.transform
            up.translation += [0, 0.12, 0]
            self.flyDisc.move(to: up, relativeTo: nil, duration: 0.5, timingFunction: .easeOut)
            Haptics.play(.open)
            try? await Task.sleep(for: .seconds(0.5))

            // La camera torna alla cassa; busta e disco si incontrano in primo piano.
            self.animateCamera(to: self.cratePose, duration: 1.4)
            let present = self.presentPose(cameraAt: self.cameraPosition(for: self.cratePose))
            record.move(to: present, relativeTo: nil, duration: 1.3, timingFunction: .easeInOut)
            let center = present.translation + present.rotation.act([0, 0.1575, 0])
            var beside = Transform()
            beside.rotation = present.rotation * simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            beside.translation = center + present.rotation.act([0.2, 0, 0.004])
            self.flyDisc.move(to: beside, relativeTo: nil, duration: 1.3, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(1.45))

            // Il vinile rientra nella busta.
            var inside = beside
            inside.translation = center + present.rotation.act([0, 0, -0.0005])
            self.flyDisc.move(to: inside, relativeTo: nil, duration: 0.55, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(0.6))
            self.flyDisc.isEnabled = false
            Haptics.play(.click)
            try? await Task.sleep(for: .seconds(0.35))

            // La busta torna al suo posto nella cassa.
            let slot = self.crateTarget(index)
            let back = Transform(scale: [1, 1, 1], rotation: slot.rotation, translation: self.crateCenter + slot.position)
            record.move(to: back, relativeTo: nil, duration: 0.7, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(0.7))
            Haptics.play(.medium)
            self.detached.remove(index)
            self.onPlatter = nil
            completion()
        }
    }

    /// Disco già sul piatto (riaprendo l'app dentro la sala).
    func restorePlatter(index: Int?) {
        guard let index, records.indices.contains(index) else { return }
        detached.insert(index)
        onPlatter = index
        let record = records[index]
        record.isEnabled = true
        record.transform = Transform(scale: [1, 1, 1], rotation: simd_quatf(angle: -12 * .pi / 180, axis: [1, 0, 0]),
                                     translation: sleeveRestPosition - crateCenter)
        disc.isEnabled = true
        let album = albums[index]
        Task { @MainActor [weak self] in
            guard let self, let texture = await self.texture(for: album.coverArt) else { return }
            var material = UnlitMaterial()
            material.color = .init(tint: .white, texture: .init(texture))
            self.discLabel.model?.materials = [material]
        }
    }

    // MARK: - Braccio e volume

    func setArm(progress: Double?, lifted: Bool) {
        let changed = (armProgress == nil) != (progress == nil) || armLifted != lifted
        let moved = abs((armProgress ?? -1) - (progress ?? -1)) > 0.004
        guard changed || moved else { return }
        let wasResting = armProgress == nil
        armProgress = progress
        armLifted = lifted
        let angle: Float = progress.map { -30 - 12 * Float(min(max($0, 0), 1)) } ?? 0
        let duration: TimeInterval = changed ? 1.1 : 0.5
        var t = armPivot.transform
        t.rotation = simd_quatf(angle: angle * .pi / 180, axis: [0, 1, 0])
        t.translation = [0.17, lifted ? 0.116 : 0.104, -0.10]
        armPivot.move(to: t, relativeTo: armPivot.parent, duration: duration, timingFunction: .easeInOut)
        if changed {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(duration))
                Haptics.play(lifted ? .click : (wasResting ? .heavy : .medium))
            }
        }
    }

    func setVolume(_ volume: Float) {
        let v = min(max(volume, 0), 1)
        // Su = verso il fondo (volume alto), come il cursore sullo schermo.
        faderKnob.position.z = 0.08 - v * 0.09
    }

    // MARK: - Camera

    private func cameraPosition(for pose: CameraPose) -> SIMD3<Float> {
        let az = pose.azimuth * .pi / 180
        let el = pose.elevation * .pi / 180
        let dir = SIMD3<Float>(sin(az) * cos(el), sin(el), cos(az) * cos(el))
        return pose.target + dir * distance
    }

    private func applyCamera(_ pose: CameraPose) {
        self.pose = pose
        camera.camera.fieldOfViewInDegrees = pose.fov
        camera.look(at: pose.target, from: cameraPosition(for: pose), relativeTo: nil)
    }

    private func animateCamera(to target: CameraPose, duration: Double, turns: Float = 0) {
        cameraMove = CameraMove(from: pose, to: target, start: clock, duration: duration, turns: turns)
    }

    func showCrate(duration: Double = 1.6) {
        animateCamera(to: cratePose, duration: duration)
    }

    func showTurntable(duration: Double = 1.5) {
        animateCamera(to: Self.turntablePose, duration: duration)
    }

    /// Posa immediata (quando si riapre l'app già dentro la sala).
    func jump(toCrate: Bool) {
        cameraMove = nil
        applyCamera(toCrate ? cratePose : Self.turntablePose)
        setLeverVisible(false)
    }

    /// L'arrivo: macro dall'alto sulla leva (dove era quella della Home), poi la camera si allontana
    /// fino all'assonometria, fa un giro completo e si ferma. Alla fine dice dove si trova la leva sullo schermo.
    func startIntro(leverScreenY: CGFloat, finished: @escaping (CGPoint, CGFloat) -> Void) {
        guard let view else { return }
        setLever(up: true, animated: false)
        setLeverVisible(true)
        let size = view.bounds.size
        let height = max(Float(size.height), 1)
        // La base della leva (3,6 cm) deve apparire larga 80 punti, nello stesso punto della Home.
        let metersPerPoint: Float = 0.036 / 80
        let visibleHeight = height * metersPerPoint
        let fov = 2 * atan(visibleHeight / 2 / distance) * 180 / .pi
        let leverTop = leverBase + [0, 0.012, 0]
        let dy = Float(leverScreenY) - height / 2
        // Vista dall'alto, dal fronte: il "su" dello schermo è verso il fondo (-z).
        let macro = CameraPose(target: leverTop + [0, 0, -dy * metersPerPoint], azimuth: 0, elevation: 88, fov: fov)
        applyCamera(macro)
        lastOrbitTick = 0
        Task { @MainActor [weak self] in
            guard let self else { return }
            // La Home si apre e si vede la macro: un respiro.
            try? await Task.sleep(for: .seconds(1.5))
            // Si allontana e si inclina verso l'assonometria.
            var wide = Self.turntablePose
            wide.fov *= 1.45
            self.animateCamera(to: wide, duration: 2.0)
            try? await Task.sleep(for: .seconds(2.05))
            // Giro completo attorno alla console, con piccole vibrazioni.
            self.orbitTicking = true
            self.animateCamera(to: wide, duration: 5.0, turns: 1)
            try? await Task.sleep(for: .seconds(5.0))
            self.orbitTicking = false
            self.animateCamera(to: Self.turntablePose, duration: 0.9)
            try? await Task.sleep(for: .seconds(1.0))
            let center = CGPoint(x: Double(size.width) / 2, y: Double(size.height) / 2)
            let point = view.project(self.leverBase + [0, 0.012, 0]) ?? center
            let a = view.project(self.leverBase + [-0.018, 0.012, 0]) ?? .zero
            let b = view.project(self.leverBase + [0.018, 0.012, 0]) ?? CGPoint(x: 20, y: 0)
            let apparent = max(hypot(b.x - a.x, b.y - a.y), 8)
            finished(point, apparent)
        }
    }

    // MARK: - Ogni fotogramma

    private func tick(_ dt: TimeInterval) {
        clock += dt
        if spinning {
            platterAngle -= Float(dt) * 2 * .pi * (33.333 / 60)
            platter.orientation = simd_quatf(angle: platterAngle, axis: [0, 1, 0])
        }
        if let move = cameraMove {
            let p = min((clock - move.start) / move.duration, 1)
            let k = Float(move.turns > 0 ? easeSine(p) : easeCubic(p))
            var next = CameraPose.mix(move.from, move.to, k)
            if move.turns > 0 { next.azimuth = move.from.azimuth + 360 * move.turns * k }
            applyCamera(next)
            if p >= 1 {
                cameraMove = nil
                if move.turns > 0 {
                    var settled = move.to
                    settled.azimuth = move.to.azimuth.truncatingRemainder(dividingBy: 360)
                    applyCamera(settled)
                }
            }
        }
        if orbitTicking {
            let step = Int(clock / 0.14)
            if step != lastOrbitTick {
                lastOrbitTick = step
                Haptics.play(.tick)
            }
        }
        layoutCrate(immediate: false, dt: dt)
    }

    private func easeCubic(_ x: Double) -> Double {
        x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }

    private func easeSine(_ x: Double) -> Double {
        -(cos(.pi * x) - 1) / 2
    }
}
