import Combine
import RealityKit
import SwiftUI
import UIKit

/// La stanza d'ascolto in 3D: giradischi, leva montata sulla piastra, cassa dei dischi.
/// Tutto costruito in codice con forme semplici, a misure vere (metri).
///
/// Per non scaldare il telefono: i tanti LED sono pochi oggetti (una forma unica per gruppo),
/// la cassa usa solo una trentina di dischi "veri" che si riciclano mentre sfogli,
/// le copertine caricate sono poche e la scena si muove solo quando serve.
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
    /// Di quanti punti la scena scivola a sinistra (quando compare il cursore del volume).
    var shift: CGFloat = 0

    func makeCoordinator() -> RoomCoordinator { RoomCoordinator() }

    func makeUIView(context: Context) -> RoomHostView {
        let host = RoomHostView()
        context.coordinator.director = director
        context.coordinator.build(in: host)
        director.coordinator = context.coordinator
        return host
    }

    func updateUIView(_ view: RoomHostView, context: Context) {
        let c = context.coordinator
        director.coordinator = c
        c.setSpinning(spinning)
        c.setArm(progress: armProgress, lifted: armLifted)
        c.setVolume(volume)
        c.setAlbums(albums)
        c.setCrateIndex(crateIndex)
        c.setShift(points: shift)
    }

    static func dismantleUIView(_ view: RoomHostView, coordinator: RoomCoordinator) {
        coordinator.stop()
    }
}

/// Contenitore della scena: sotto il 3D (solo quando qualcosa si muove), sopra la sua foto
/// quando è tutto fermo, e il riflesso di luce sul disco che gira.
final class RoomHostView: UIView {
    let still = UIImageView()
    let sheen = CALayer()
    let sheenGradient = CAGradientLayer()
    let sheenMask = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.04, green: 0.035, blue: 0.05, alpha: 1)
        isUserInteractionEnabled = false
        still.contentMode = .scaleToFill
        still.isHidden = true
        addSubview(still)
        sheen.isHidden = true
        sheenGradient.type = .conic
        sheenGradient.startPoint = CGPoint(x: 0.5, y: 0.5)
        sheenGradient.endPoint = CGPoint(x: 0.5, y: 0)
        // Riflessi irregolari sui solchi: due più forti, uno di fronte all'altro, e qualche filo leggero.
        let alphas: [CGFloat] = [0, 0.16, 0, 0.05, 0, 0.03, 0, 0.14, 0, 0.06, 0, 0.03, 0]
        let stops: [Double] = [0, 0.05, 0.12, 0.2, 0.27, 0.36, 0.45, 0.55, 0.62, 0.7, 0.77, 0.87, 1]
        sheenGradient.colors = alphas.map { UIColor.white.withAlphaComponent($0).cgColor }
        sheenGradient.locations = stops.map { NSNumber(value: $0) }
        sheenMask.fillRule = .evenOdd
        sheen.mask = sheenMask
        sheen.addSublayer(sheenGradient)
        layer.addSublayer(sheen)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }

    override func layoutSubviews() {
        super.layoutSubviews()
        still.frame = bounds
        for view in subviews where view is ARView { view.frame = bounds }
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

/// Un disco della cassa: busta (con il colore del suo dorso) e copertina davanti.
@MainActor
private final class RecordSlot {
    let hinge = Entity()
    let sleeve = ModelEntity()
    let cover = ModelEntity()
    var index = -1
    var coverKey: String?

    init(sleeveMesh: MeshResource, coverMesh: MeshResource) {
        sleeve.model = ModelComponent(mesh: sleeveMesh, materials: [])
        sleeve.position = [0, 0.1575, 0]
        hinge.addChild(sleeve)
        cover.model = ModelComponent(mesh: coverMesh, materials: [])
        cover.position = [0, 0.1575, 0.0016]
        cover.isEnabled = false
        hinge.addChild(cover)
        hinge.isEnabled = false
    }
}

@MainActor
final class RoomCoordinator {
    private(set) var spinning = false
    weak var director: RoomDirector?

    private weak var host: RoomHostView?
    /// Il motore 3D: c'è solo mentre qualcosa si muove. Da fermo resta la sua foto.
    private var arView: ARView?
    /// Lo stesso motore, messo da parte quando dorme (fuori dallo schermo e con la scena vuota).
    private var parkedView: ARView?
    private var awakeUntil: CFTimeInterval = 0
    private var framesSinceWake = 0
    private var sleepToken = 0
    private var snapshotting = false
    private var sheenEllipse: (center: CGPoint, a: CGVector, b: CGVector)?
    private let anchor = AnchorEntity(world: .zero)
    private let camera = PerspectiveCamera()
    private let platter = Entity()
    private let disc = Entity()
    private let discLabel = ModelEntity()
    private let armPivot = Entity()
    private let lever = Entity()
    private let leverPivot = Entity()
    private let leverLEDs = ModelEntity()
    private var leverHome = Transform()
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
    private var shift: Float = 0
    private var shiftTarget: Float = 0

    // Cassa
    private let crateCenter = SIMD3<Float>(0.02, 0, 0.66)
    private let flippedVisible = 6
    private let standingVisible = 26
    private var albums: [SlowAlbum] = []
    private var slots: [RecordSlot] = []
    private var crateIndex = 0
    private var crateSettled = true
    private var sleeveMaterials: [SimpleMaterial] = []

    // Copertine: poche in memoria, le ultime usate.
    private var textureCache: [String: TextureResource] = [:]
    private var textureOrder: [String] = []
    private var loading: Set<String> = []
    private let textureLimit = 24

    // Disco scelto: la sua busta esce dalla cassa e va dietro al giradischi.
    private var picked: RecordSlot!
    private var pickedIndex: Int?
    private var onPlatter: Int?
    private var restPose: Transform {
        let rotation = simd_quatf(angle: 28 * .pi / 180, axis: [0, 1, 0]) * simd_quatf(angle: -24 * .pi / 180, axis: [1, 0, 0])
        return Transform(scale: .one, rotation: rotation, translation: [-0.12, 0, -0.29])
    }

    fileprivate static let turntablePose = CameraPose(target: [0.07, -0.02, 0.07], azimuth: 38, elevation: 33, fov: 11)
    fileprivate var cratePose: CameraPose { CameraPose(target: crateCenter + [0, 0.1, 0.035], azimuth: 0, elevation: 60, fov: 14.5) }

    // Leva sulla piastra, vicino all'angolo anteriore destro.
    private let leverBase = SIMD3<Float>(0.115, 0.067, 0.112)

    init() {
        pose = Self.turntablePose
    }

    // MARK: - Costruzione

    func build(in host: RoomHostView) {
        self.host = host
        anchor.addChild(camera)
        applyCamera(pose)

        let sun = DirectionalLight()
        sun.light.intensity = 2600
        sun.light.color = UIColor(red: 1, green: 0.95, blue: 0.9, alpha: 1)
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 2, depthBias: 2)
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
        buildCrate()
        buildFlyDisc()
        wake(for: 1)
    }

    func stop() {
        cameraMove = nil
        orbitTicking = false
        sleepToken += 1
        updates?.cancel()
        updates = nil
        for view in [arView, parkedView].compactMap({ $0 }) {
            view.scene.anchors.removeAll()
            view.removeFromSuperview()
        }
        arView = nil
        parkedView = nil
    }

    // MARK: - Sveglia e riposo del 3D

    /// Accende il 3D (se è spento) e lo tiene acceso almeno per `seconds`.
    private func wake(for seconds: Double) {
        awakeUntil = max(awakeUntil, CACurrentMediaTime() + seconds)
        sleepToken += 1      // annulla una foto in corso
        snapshotting = false
        guard arView == nil, let host else { return }
        let view: ARView
        if let parked = parkedView {
            view = parked
            parkedView = nil
        } else {
            view = ARView(frame: host.bounds, cameraMode: .nonAR, automaticallyConfigureSession: false)
            view.environment.background = .color(UIColor(red: 0.04, green: 0.035, blue: 0.05, alpha: 1))
            // Effetti che qui non servono e costano batteria.
            view.renderOptions.formUnion([.disableMotionBlur, .disableDepthOfField, .disableCameraGrain,
                                          .disableGroundingShadows, .disableAREnvironmentLighting, .disableHDR])
            view.isUserInteractionEnabled = false
        }
        view.frame = host.bounds
        host.insertSubview(view, at: 0)
        view.scene.addAnchor(anchor)
        arView = view
        framesSinceWake = 0
        updates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.tick(event.deltaTime) }
        }
        applyCamera(pose)
    }

    /// Tutto fermo: foto della scena, poi il 3D si spegne.
    private func sleepIfIdle() {
        guard let arView, !snapshotting, CACurrentMediaTime() > awakeUntil, cameraMove == nil, crateSettled,
              abs(shift - shiftTarget) < 0.05, framesSinceWake > 3 else { return }
        sleepToken += 1
        let token = sleepToken
        snapshotting = true
        measureDisc()
        arView.snapshot(saveToHDR: false) { [weak self] image in
            MainActor.assumeIsolated {
                guard let self, token == self.sleepToken else { return }
                self.snapshotting = false
                guard let image, let host = self.host else {
                    self.awakeUntil = CACurrentMediaTime() + 1
                    return
                }
                host.still.image = image
                host.still.isHidden = false
                self.updates?.cancel()
                self.updates = nil
                arView.scene.anchors.removeAll()
                arView.removeFromSuperview()
                self.parkedView = arView
                self.arView = nil
                self.updateSheen()
            }
        }
    }

    /// Dove sta il disco sullo schermo (un'ellisse), per disegnarci sopra il riflesso.
    private func measureDisc() {
        guard let arView, disc.isEnabled, onPlatter != nil else {
            sheenEllipse = nil
            return
        }
        let center = world(of: disc).translation + [0, 0.0024, 0]
        let r: Float = 0.1435
        guard let c = arView.project(center), let x = arView.project(center + [r, 0, 0]),
              let z = arView.project(center + [0, 0, r]) else {
            sheenEllipse = nil
            return
        }
        sheenEllipse = (c, CGVector(dx: x.x - c.x, dy: x.y - c.y), CGVector(dx: z.x - c.x, dy: z.y - c.y))
    }

    func setSpinning(_ value: Bool) {
        guard value != spinning else { return }
        spinning = value
        updateSheen()
    }

    /// Il disco nero non cambia: gira solo la luce sui solchi, a 33⅓ giri.
    private func updateSheen() {
        guard let host else { return }
        let show = arView == nil && spinning && sheenEllipse != nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard show, let e = sheenEllipse else {
            host.sheen.isHidden = true
            host.sheenGradient.removeAnimation(forKey: "spin")
            return
        }
        let radius = max(hypot(e.a.dx, e.a.dy), hypot(e.b.dx, e.b.dy), 10)
        let box = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        host.sheen.setAffineTransform(.identity)
        host.sheen.bounds = box
        host.sheen.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        host.sheen.position = .zero
        host.sheen.setAffineTransform(CGAffineTransform(a: e.a.dx / radius, b: e.a.dy / radius,
                                                        c: e.b.dx / radius, d: e.b.dy / radius,
                                                        tx: e.center.x, ty: e.center.y))
        host.sheenGradient.frame = box
        let ring = UIBezierPath(ovalIn: box.insetBy(dx: radius * 0.01, dy: radius * 0.01))
        ring.append(UIBezierPath(ovalIn: box.insetBy(dx: radius * 0.68, dy: radius * 0.68)))
        host.sheenMask.frame = box
        host.sheenMask.path = ring.cgPath
        host.sheen.isHidden = false
        if host.sheenGradient.animation(forKey: "spin") == nil {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = 2 * Double.pi
            spin.duration = 60 / 33.333
            spin.repeatCount = .infinity
            host.sheenGradient.add(spin, forKey: "spin")
        }
    }

    private static let graphite = SimpleMaterial(color: UIColor(red: 0.10, green: 0.09, blue: 0.12, alpha: 1), roughness: 0.55, isMetallic: false)
    private static let plateMat = SimpleMaterial(color: UIColor(red: 0.18, green: 0.16, blue: 0.20, alpha: 1), roughness: 0.32, isMetallic: true)
    private static let alu = SimpleMaterial(color: UIColor(red: 0.74, green: 0.72, blue: 0.76, alpha: 1), roughness: 0.22, isMetallic: true)
    private static let chrome = SimpleMaterial(color: .white, roughness: 0.06, isMetallic: true)
    /// Vinile nero, poco lucido: non deve sembrare grigio sotto le luci.
    private static let vinyl: PhysicallyBasedMaterial = {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(red: 0.012, green: 0.011, blue: 0.014, alpha: 1))
        m.roughness = .init(floatLiteral: 0.55)
        m.metallic = .init(floatLiteral: 0)
        m.specular = .init(floatLiteral: 0.18)
        return m
    }()
    private static let groove: PhysicallyBasedMaterial = {
        var m = RoomCoordinator.vinyl
        m.baseColor = .init(tint: UIColor(red: 0.045, green: 0.042, blue: 0.05, alpha: 1))
        m.roughness = .init(floatLiteral: 0.35)
        return m
    }()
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

    /// Tanti piccoli parallelepipedi uniti in una sola forma: un solo oggetto da disegnare invece di cento.
    private static func boxes(at centers: [SIMD3<Float>], size: SIMD3<Float>) -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        let h = size / 2
        // normale, asse u, asse v (u × v = normale: facce rivolte verso l'esterno).
        let faces: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            ([1, 0, 0], [0, 1, 0], [0, 0, 1]), ([-1, 0, 0], [0, 0, 1], [0, 1, 0]),
            ([0, 1, 0], [0, 0, 1], [1, 0, 0]), ([0, -1, 0], [1, 0, 0], [0, 0, 1]),
            ([0, 0, 1], [1, 0, 0], [0, 1, 0]), ([0, 0, -1], [0, 1, 0], [1, 0, 0])
        ]
        for c in centers {
            for (n, u, v) in faces {
                let base = UInt32(positions.count)
                let mid = c + n * h
                let du = u * h
                let dv = v * h
                let low: SIMD3<Float> = mid - dv
                let high: SIMD3<Float> = mid + dv
                positions.append(low - du)
                positions.append(low + du)
                positions.append(high + du)
                positions.append(high - du)
                for _ in 0..<4 { normals.append(n) }
                let quad: [UInt32] = [0, 1, 2, 0, 2, 3]
                for offset in quad { indices.append(base + offset) }
            }
        }
        var descriptor = MeshDescriptor(name: "boxes")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(indices)
        return (try? MeshResource.generate(from: [descriptor])) ?? .generateBox(size: size)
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
        var front: [SIMD3<Float>] = []
        var x: Float = -0.19
        while x < 0.06 {
            front.append([x, 0.045, 0.1702])
            x += 0.008
        }
        add(Self.boxes(at: front, size: [0.0028, 0.0028, 0.0028]), Self.ledOn, at: .zero, to: root)

        // Piatto con strobo, tappetino, disco, etichetta, perno.
        platter.position = [-0.05, 0.067, 0]
        root.addChild(platter)
        add(.generateCylinder(height: 0.018, radius: 0.15), Self.alu, at: [0, 0.009, 0], to: platter)
        let strobe = (0..<120).map { i -> SIMD3<Float> in
            let a = Float(i) / 120 * 2 * .pi
            return [cos(a) * 0.1505, 0.013, sin(a) * 0.1505]
        }
        add(Self.boxes(at: strobe, size: [0.0024, 0.0024, 0.0024]), Self.ledOn, at: .zero, to: platter)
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
        let ticks = (0...10).map { i -> SIMD3<Float> in [0.196, 0.0672, -0.015 + Float(i) * 0.01] }
        add(Self.boxes(at: ticks, size: [0.005, 0.0008, 0.0008]), Self.alu, at: .zero, to: root)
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
        return root
    }

    private func buildDisc(in parent: Entity, label: ModelEntity) {
        add(.generateCylinder(height: 0.002, radius: 0.1435), Self.vinyl, at: [0, 0.001, 0], to: parent)
        for r: Float in [0.128, 0.105, 0.082] {
            add(.generateCylinder(height: 0.0021, radius: r), Self.groove, at: [0, 0.001, 0], to: parent)
            add(.generateCylinder(height: 0.0022, radius: r - 0.0012), Self.vinyl, at: [0, 0.001, 0], to: parent)
        }
        // Etichetta nera opaca: la copertina sta sulla busta, dietro al giradischi.
        label.model = ModelComponent(mesh: .generatePlane(width: 0.096, depth: 0.096, cornerRadius: 0.048),
                                     materials: [SimpleMaterial(color: UIColor(red: 0.035, green: 0.033, blue: 0.04, alpha: 1),
                                                                roughness: 0.95, isMetallic: false)])
        label.position = [0, 0.00235, 0]
        parent.addChild(label)
    }

    /// La leva vera, sulla piastra: tasto scuro con LED a puntini, dado, boccola e asta cromata.
    private func buildLever() {
        lever.position = leverBase
        add(.generateBox(width: 0.036, height: 0.012, depth: 0.036, cornerRadius: 0.008), Self.graphite, at: [0, 0.006, 0], to: lever)
        // LED a puntini lungo un quadrato.
        let half: Float = 0.0125
        var points: [SIMD3<Float>] = []
        for i in 0..<7 {
            let t = -half + Float(i) / 6 * (2 * half)
            points.append([t, 0.0121, -half - 0.001])
            points.append([t, 0.0121, half + 0.001])
            points.append([-half - 0.001, 0.0121, t])
            points.append([half + 0.001, 0.0121, t])
        }
        leverLEDs.model = ModelComponent(mesh: Self.boxes(at: points, size: [0.0016, 0.0016, 0.0016]), materials: [Self.ledOff])
        lever.addChild(leverLEDs)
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
        leverHome = lever.transform
        setLever(up: false, animated: false)
    }

    /// Leva su (SLOW): l'asta pende verso il fondo; giù (HOME): verso di te.
    func setLever(up: Bool, animated: Bool) {
        let angle: Float = (up ? -25 : 25) * .pi / 180
        var t = leverPivot.transform
        t.rotation = simd_quatf(angle: angle, axis: [1, 0, 0])
        if animated {
            wake(for: 0.4)
            leverPivot.move(to: t, relativeTo: lever, duration: 0.18, timingFunction: .easeIn)
        } else {
            leverPivot.transform = t
        }
        leverLEDs.model?.materials = [up ? Self.ledOn : Self.ledOff]
    }

    func setLeverVisible(_ visible: Bool) {
        lever.isEnabled = visible
    }

    /// La leva salta fuori dalla piastra (ancora in assonometria), resta sospesa un attimo,
    /// poi ruota verso di te e vola fino all'incavo sul muro. `arrived` arriva quando è lì:
    /// da quel momento la sostituisce la leva dell'interfaccia, che fa il «pop» dentro l'incavo.
    func popLever(toScreen point: CGPoint, apparentSize: CGFloat, arrived: @escaping () -> Void) {
        wake(for: 3.5)
        lever.isEnabled = true
        setLever(up: true, animated: false)
        let home = leverHome
        Task { @MainActor [weak self] in
            guard let self else { return }
            // Pop: fuori dalla piastra, con un piccolo rimbalzo.
            var out = home
            out.translation += [0, 0.034, 0]
            self.lever.move(to: out, relativeTo: self.lever.parent, duration: 0.16, timingFunction: .easeOut)
            Haptics.play(.click)
            try? await Task.sleep(for: .seconds(0.16))
            var settle = home
            settle.translation += [0, 0.026, 0]
            self.lever.move(to: settle, relativeTo: self.lever.parent, duration: 0.14, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(0.2))
            // Sospesa: galleggia piano.
            var high = home
            high.translation += [0, 0.031, 0]
            self.lever.move(to: high, relativeTo: self.lever.parent, duration: 0.45, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(0.45))
            self.lever.move(to: settle, relativeTo: self.lever.parent, duration: 0.45, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(0.45))

            // Ruota verso di te e vola al muro: la faccia del tasto guarda la camera
            // e la sua base appare grande quanto la leva dell'interfaccia.
            self.wake(for: 1.5)
            guard let view = self.arView, let ray = view.ray(through: point) else {
                self.lever.isEnabled = false
                arrived()
                return
            }
            let rotation = self.camera.orientation(relativeTo: nil) * simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            let direction = simd_normalize(ray.direction)
            // Misura: a 1 m dalla camera quanto appare larga la base? Poi la distanza giusta in proporzione.
            let probe = ray.origin + direction * 1
            var depth: Float = 1.8
            if let p1 = view.project(probe + rotation.act([-0.018, 0, 0])),
               let p2 = view.project(probe + rotation.act([0.018, 0, 0])) {
                let atOneMeter = Float(hypot(p2.x - p1.x, p2.y - p1.y))
                if atOneMeter > 1 { depth = atOneMeter / max(Float(apparentSize), 1) }
            }
            let top = ray.origin + direction * depth
            let destination = Transform(scale: .one, rotation: rotation, translation: top - rotation.act([0, 0.012, 0]))
            self.lever.move(to: destination, relativeTo: nil, duration: 0.6, timingFunction: .easeInOut)
            Haptics.play(.swipe)
            try? await Task.sleep(for: .seconds(0.6))
            arrived()
            // Un fotogramma dopo, quella 3D sparisce e torna al suo posto (nascosta).
            try? await Task.sleep(for: .seconds(0.05))
            self.lever.isEnabled = false
            self.lever.transform = home
        }
    }

    // MARK: - Cassa

    private func buildCrate() {
        let wood = SimpleMaterial(color: UIColor(red: 0.16, green: 0.14, blue: 0.18, alpha: 1), roughness: 0.7, isMetallic: false)
        let inner = SimpleMaterial(color: UIColor(red: 0.07, green: 0.06, blue: 0.08, alpha: 1), roughness: 0.9, isMetallic: false)
        add(.generateBox(width: 0.37, height: 0.012, depth: 0.37, cornerRadius: 0.004), inner, at: [0, 0.006, 0], to: crate)
        add(.generateBox(width: 0.37, height: 0.13, depth: 0.012, cornerRadius: 0.004), wood, at: [0, 0.065, 0.179], to: crate)
        add(.generateBox(width: 0.37, height: 0.2, depth: 0.012, cornerRadius: 0.004), wood, at: [0, 0.1, -0.179], to: crate)
        add(.generateBox(width: 0.012, height: 0.2, depth: 0.37, cornerRadius: 0.004), wood, at: [-0.179, 0.1, 0], to: crate)
        add(.generateBox(width: 0.012, height: 0.2, depth: 0.37, cornerRadius: 0.004), wood, at: [0.179, 0.1, 0], to: crate)
        // Striscia LED a puntini sul fronte.
        var dots: [SIMD3<Float>] = []
        var x: Float = -0.15
        while x <= 0.15 {
            dots.append([x, 0.11, 0.1855])
            x += 0.01
        }
        add(Self.boxes(at: dots, size: [0.0028, 0.0028, 0.0028]), Self.ledOn, at: .zero, to: crate)

        // Colori dei dorsi delle buste: dall'alto i dischi non sono tutti uguali.
        let tints: [(CGFloat, CGFloat, CGFloat)] = [
            (0.82, 0.78, 0.72), (0.90, 0.89, 0.86), (0.07, 0.07, 0.08), (0.17, 0.16, 0.18),
            (0.55, 0.42, 0.30), (0.42, 0.14, 0.12), (0.13, 0.17, 0.28), (0.31, 0.32, 0.21)
        ]
        sleeveMaterials = tints.map { SimpleMaterial(color: UIColor(red: $0.0, green: $0.1, blue: $0.2, alpha: 1), roughness: 0.85, isMetallic: false) }

        let sleeveMesh = MeshResource.generateBox(width: 0.315, height: 0.315, depth: 0.003, cornerRadius: 0.001)
        let coverMesh = MeshResource.generatePlane(width: 0.31, height: 0.31)
        for _ in 0..<(flippedVisible + standingVisible) {
            let slot = RecordSlot(sleeveMesh: sleeveMesh, coverMesh: coverMesh)
            crate.addChild(slot.hinge)
            slots.append(slot)
        }
        picked = RecordSlot(sleeveMesh: sleeveMesh, coverMesh: coverMesh)
        anchor.addChild(picked.hinge)
    }

    private func sleeveMaterial(for index: Int) -> SimpleMaterial {
        guard albums.indices.contains(index), !sleeveMaterials.isEmpty else { return Self.graphite }
        // Sempre lo stesso colore per lo stesso album (anche dopo un riavvio).
        let sum = albums[index].id.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        return sleeveMaterials[Int(sum % UInt32(sleeveMaterials.count))]
    }

    func setAlbums(_ list: [SlowAlbum]) {
        // Confronto veloce: viene chiamato spesso.
        let same = list.count == albums.count && list.first?.id == albums.first?.id
            && list.last?.id == albums.last?.id && list[safe: list.count / 2]?.id == albums[safe: albums.count / 2]?.id
        guard !same else { return }
        albums = list
        wake(for: 0.6)
        crateIndex = min(crateIndex, max(list.count - 1, 0))
        if let index = pickedIndex, !list.indices.contains(index) { pickedIndex = nil }
        for slot in slots { slot.index = -1 }
        assignSlots(immediate: true)
    }

    func setCrateIndex(_ index: Int) {
        guard index != crateIndex, albums.indices.contains(index) else { return }
        crateIndex = index
        // In cassa si sfoglia a raffica: il 3D resta sveglio un po' di più.
        wake(for: 1.5)
        assignSlots(immediate: false)
    }

    /// Dove sta ogni disco: quelli già sfogliati sono inclinati in avanti, appoggiati al fronte;
    /// gli altri in piedi dietro.
    private func crateTarget(_ k: Int) -> (position: SIMD3<Float>, rotation: simd_quatf) {
        let front: Float = 0.04
        let i = crateIndex
        if k < i {
            let n = Float(min(i - k, flippedVisible))
            return ([0, 0.012, front + 0.010 + (n - 1) * 0.0042], simd_quatf(angle: 40 * .pi / 180, axis: [1, 0, 0]))
        } else {
            let n = Float(k - i)
            let angle: Float = (k == i ? -9 : -7) * .pi / 180
            return ([0, 0.012, front - n * 0.0075], simd_quatf(angle: angle, axis: [1, 0, 0]))
        }
    }

    /// Assegna i dischi "veri" agli album vicini a quello che stai guardando.
    private func assignSlots(immediate: Bool) {
        guard !albums.isEmpty else {
            for slot in slots { slot.index = -1; slot.hinge.isEnabled = false }
            return
        }
        let lo = max(crateIndex - flippedVisible, 0)
        let hi = min(crateIndex + standingVisible - 1, albums.count - 1)
        var wanted = lo <= hi ? Set(lo...hi) : []
        if let pickedIndex { wanted.remove(pickedIndex) }
        var free: [RecordSlot] = []
        for slot in slots {
            if slot.index >= 0, wanted.contains(slot.index) {
                wanted.remove(slot.index)
            } else {
                free.append(slot)
            }
        }
        for k in wanted.sorted() {
            guard let slot = free.popLast() else { break }
            slot.index = k
            slot.hinge.isEnabled = true
            let target = crateTarget(k)
            slot.hinge.position = target.position
            slot.hinge.orientation = target.rotation
            slot.sleeve.model?.materials = [sleeveMaterial(for: k)]
            slot.coverKey = nil
            slot.cover.isEnabled = false
            slot.cover.model?.materials = []
        }
        for slot in free {
            slot.index = -1
            slot.hinge.isEnabled = false
        }
        if immediate {
            for slot in slots where slot.index >= 0 {
                let target = crateTarget(slot.index)
                slot.hinge.position = target.position
                slot.hinge.orientation = target.rotation
            }
        }
        crateSettled = false
        refreshCovers()
    }

    private func layoutCrate(dt: Double) {
        guard !crateSettled else { return }
        let k = Float(1 - exp(-dt * 14))
        var moving = false
        for slot in slots where slot.index >= 0 {
            let target = crateTarget(slot.index)
            let position = slot.hinge.position + (target.position - slot.hinge.position) * k
            let rotation = simd_slerp(slot.hinge.orientation, target.rotation, k)
            if simd_distance(position, target.position) > 0.0003 || abs(simd_dot(rotation.vector, target.rotation.vector)) < 0.99999 {
                moving = true
            }
            slot.hinge.position = position
            slot.hinge.orientation = rotation
        }
        if !moving {
            for slot in slots where slot.index >= 0 {
                let target = crateTarget(slot.index)
                slot.hinge.position = target.position
                slot.hinge.orientation = target.rotation
            }
            crateSettled = true
        }
    }

    // MARK: - Copertine

    /// Mostra le copertine solo dei dischi che si vedono (quello davanti e i tre dietro),
    /// e prepara quelle dei vicini.
    func refreshCovers() {
        guard !albums.isEmpty else { return }
        let showLo = crateIndex
        let showHi = min(crateIndex + 3, albums.count - 1)
        for slot in slots {
            guard slot.index >= 0 else { continue }
            if slot.index >= showLo, slot.index <= showHi, let key = albums[slot.index].coverArt {
                if slot.coverKey != key, let texture = textureCache[key] {
                    slot.cover.model?.materials = [Self.coverMaterial(texture)]
                    slot.cover.isEnabled = true
                    slot.coverKey = key
                    touch(key)
                }
            } else if slot.coverKey != nil {
                slot.cover.isEnabled = false
                slot.cover.model?.materials = []
                slot.coverKey = nil
            }
        }
        let prefetchLo = max(crateIndex - 2, 0)
        let prefetchHi = min(crateIndex + 6, albums.count - 1)
        guard prefetchLo <= prefetchHi else { return }
        // Prima quelle visibili, poi le vicine.
        for k in Array(showLo...showHi) + Array(prefetchLo...prefetchHi) {
            if let key = albums[k].coverArt { requestTexture(key) }
        }
    }

    private static func coverMaterial(_ texture: TextureResource) -> UnlitMaterial {
        var material = UnlitMaterial()
        material.color = .init(tint: .white, texture: .init(texture))
        return material
    }

    private func requestTexture(_ key: String) {
        guard textureCache[key] == nil, !loading.contains(key), let loader = director?.coverLoader else { return }
        loading.insert(key)
        Task { @MainActor [weak self] in
            let image = await loader(key)
            guard let self else { return }
            self.loading.remove(key)
            guard let cg = image?.cgImage,
                  let texture = try? TextureResource.generate(from: cg, options: .init(semantic: .color)) else { return }
            self.store(texture, for: key)
            self.refreshCovers()
        }
    }

    /// La copertina subito (serve quando scegli un disco).
    private func textureNow(_ key: String?) async -> TextureResource? {
        guard let key else { return nil }
        if let cached = textureCache[key] { return cached }
        guard let loader = director?.coverLoader, let cg = await loader(key)?.cgImage,
              let texture = try? TextureResource.generate(from: cg, options: .init(semantic: .color)) else { return nil }
        store(texture, for: key)
        return texture
    }

    private func touch(_ key: String) {
        textureOrder.removeAll { $0 == key }
        textureOrder.append(key)
    }

    private func store(_ texture: TextureResource, for key: String) {
        textureCache[key] = texture
        touch(key)
        // Tiene in memoria solo le ultime copertine usate.
        let inUse = Set(slots.compactMap(\.coverKey) + [picked.coverKey].compactMap { $0 })
        var index = 0
        while textureCache.count > textureLimit, index < textureOrder.count {
            let old = textureOrder[index]
            if inUse.contains(old) {
                index += 1
            } else {
                textureCache[old] = nil
                textureOrder.remove(at: index)
            }
        }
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

    /// Il disco in primo piano, davanti alla cassa, girato verso di te.
    private func presentPose() -> Transform {
        let cam = cameraPosition(for: cratePose)
        let target = cratePose.target
        let towards = simd_normalize(cam - target)
        let center = target + towards * 0.12 + [0, 0.015, 0]
        let rotation = facing(cam, from: center)
        return Transform(scale: .one, rotation: rotation, translation: center - rotation.act([0, 0.1575, 0]))
    }

    private func setPickedLooks(index: Int) async {
        picked.sleeve.model?.materials = [sleeveMaterial(for: index)]
        let key = albums[index].coverArt
        if let texture = await textureNow(key) {
            let material = Self.coverMaterial(texture)
            picked.cover.model?.materials = [material]
            picked.cover.isEnabled = true
            picked.coverKey = key
        } else {
            picked.cover.isEnabled = false
        }
    }

    /// 1. il disco si alza dalla cassa, 2. arriva in primo piano, 3. il vinile sfila dalla busta,
    /// 4. ruota sull'asse orizzontale fino a stare piatto, 5. si posa sul piatto;
    /// la busta va in piedi dietro al giradischi.
    func pick(_ index: Int, completion: @escaping () -> Void) {
        guard albums.indices.contains(index), let slot = slots.first(where: { $0.index == index }) else {
            completion()
            return
        }
        wake(for: 7.5)
        // La busta "scelta" prende il posto di quella nella cassa.
        picked.hinge.transform = world(of: slot.hinge)
        picked.sleeve.model?.materials = slot.sleeve.model?.materials ?? []
        picked.cover.model?.materials = slot.cover.model?.materials ?? []
        picked.cover.isEnabled = slot.cover.isEnabled
        picked.coverKey = slot.coverKey
        picked.hinge.isEnabled = true
        picked.index = index
        pickedIndex = index
        assignSlots(immediate: false)

        Task { @MainActor [weak self] in
            guard let self else { return }
            let record = self.picked.hinge
            await self.setPickedLooks(index: index)

            // 1. Su, fuori dalla cassa.
            var lift = self.world(of: record)
            lift.translation += [0, 0.3, 0]
            lift.rotation = simd_quatf(angle: -0.2, axis: [1, 0, 0])
            record.move(to: lift, relativeTo: nil, duration: 0.55, timingFunction: .easeOut)
            Haptics.play(.click)
            try? await Task.sleep(for: .seconds(0.6))

            // 2. In primo piano, girato verso di te: si presenta.
            let present = self.presentPose()
            record.move(to: present, relativeTo: nil, duration: 0.7, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(0.7))
            Haptics.play(.open)
            try? await Task.sleep(for: .seconds(0.55))

            // 3. Il vinile sfila dalla busta verso destra, mentre la busta si sposta un po' a sinistra.
            let r = present.rotation
            let center = present.translation + r.act([0, 0.1575, 0])
            let towards = simd_normalize(self.cameraPosition(for: self.cratePose) - center)
            var inSleeve = Transform()
            inSleeve.rotation = r * simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            inSleeve.translation = center + r.act([0, 0, -0.0005])
            self.flyDisc.transform = inSleeve
            self.flyDisc.isEnabled = true
            var out = inSleeve
            out.translation = center + r.act([0.1, 0, 0.004])
            self.flyDisc.move(to: out, relativeTo: nil, duration: 0.65, timingFunction: .easeInOut)
            var aside = present
            aside.translation += r.act([-0.07, 0, 0])
            record.move(to: aside, relativeTo: nil, duration: 0.65, timingFunction: .easeInOut)
            Task { @MainActor in
                for _ in 0..<6 {
                    Haptics.play(.tick)
                    try? await Task.sleep(for: .seconds(0.09))
                }
            }
            try? await Task.sleep(for: .seconds(0.85))

            // 4. Ruota sull'asse orizzontale: da in piedi a piatto, salendo sopra la busta.
            let landing = self.world(of: self.disc)
            var flat = Transform()
            flat.rotation = landing.rotation
            flat.translation = center + towards * 0.06 + [0, 0.2, 0]
            self.flyDisc.move(to: flat, relativeTo: nil, duration: 0.75, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(0.75))
            Haptics.play(.click)
            try? await Task.sleep(for: .seconds(0.25))

            // 5. Vola sul piatto, mentre la camera torna al giradischi; la busta va dietro.
            self.animateCamera(to: Self.turntablePose, duration: 1.5)
            var above = landing
            above.translation += [0, 0.05, 0]
            self.flyDisc.move(to: above, relativeTo: nil, duration: 1.3, timingFunction: .easeInOut)
            record.move(to: self.restPose, relativeTo: nil, duration: 1.4, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(1.4))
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
        guard let index = onPlatter ?? pickedIndex else {
            disc.isEnabled = false
            completion()
            return
        }
        wake(for: 7)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let record = self.picked.hinge
            // Il disco si alza dal piatto.
            let landing = self.world(of: self.disc)
            self.flyDisc.transform = landing
            self.flyDisc.isEnabled = true
            self.disc.isEnabled = false
            var up = landing
            up.translation += [0, 0.1, 0]
            self.flyDisc.move(to: up, relativeTo: nil, duration: 0.5, timingFunction: .easeOut)
            Haptics.play(.open)
            try? await Task.sleep(for: .seconds(0.55))

            // La camera torna alla cassa; la busta si presenta, il disco piatto davanti.
            self.animateCamera(to: self.cratePose, duration: 1.4)
            let present = self.presentPose()
            let r = present.rotation
            let center = present.translation + r.act([0, 0.1575, 0])
            let towards = simd_normalize(self.cameraPosition(for: self.cratePose) - center)
            var aside = present
            aside.translation += r.act([-0.07, 0, 0])
            record.move(to: aside, relativeTo: nil, duration: 1.3, timingFunction: .easeInOut)
            var flat = Transform()
            flat.rotation = landing.rotation
            flat.translation = center + towards * 0.06 + [0, 0.2, 0]
            self.flyDisc.move(to: flat, relativeTo: nil, duration: 1.3, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(1.5))

            // Si raddrizza accanto alla busta…
            var beside = Transform()
            beside.rotation = r * simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            beside.translation = center + r.act([0.1, 0, 0.004])
            self.flyDisc.move(to: beside, relativeTo: nil, duration: 0.6, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(0.7))

            // …e rientra, mentre la busta torna al centro.
            var inside = beside
            inside.translation = center + r.act([0, 0, -0.0005])
            self.flyDisc.move(to: inside, relativeTo: nil, duration: 0.55, timingFunction: .easeInOut)
            record.move(to: present, relativeTo: nil, duration: 0.55, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(0.6))
            self.flyDisc.isEnabled = false
            Haptics.play(.click)
            try? await Task.sleep(for: .seconds(0.3))

            // La busta torna al suo posto nella cassa.
            let slot = self.crateTarget(index)
            let back = Transform(scale: .one, rotation: slot.rotation, translation: self.crateCenter + slot.position)
            record.move(to: back, relativeTo: nil, duration: 0.7, timingFunction: .easeInOut)
            try? await Task.sleep(for: .seconds(0.7))
            Haptics.play(.medium)
            self.onPlatter = nil
            self.pickedIndex = nil
            self.picked.index = -1
            self.assignSlots(immediate: true)
            self.picked.hinge.isEnabled = false
            self.picked.coverKey = nil
            completion()
        }
    }

    /// Disco già sul piatto (riaprendo l'app dentro la sala).
    func restorePlatter(index: Int?) {
        guard let index, albums.indices.contains(index) else { return }
        wake(for: 1)
        pickedIndex = index
        onPlatter = index
        picked.index = index
        picked.hinge.transform = restPose
        picked.hinge.isEnabled = true
        assignSlots(immediate: true)
        disc.isEnabled = true
        Task { @MainActor [weak self] in
            await self?.setPickedLooks(index: index)
        }
    }

    // MARK: - Braccio e volume

    func setArm(progress: Double?, lifted: Bool) {
        let changed = (armProgress == nil) != (progress == nil) || armLifted != lifted
        // Da fermo il braccio si aggiorna solo ogni tanto (2% dell'album, meno di mezzo grado):
        // così il 3D non si riaccende di continuo.
        let step = arView == nil ? 0.02 : 0.004
        let moved = abs((armProgress ?? -1) - (progress ?? -1)) > step
        guard changed || moved else { return }
        let wasResting = armProgress == nil
        armProgress = progress
        armLifted = lifted
        let angle: Float = progress.map { -30 - 12 * Float(min(max($0, 0), 1)) } ?? 0
        let duration: TimeInterval = changed ? 1.1 : 0.5
        wake(for: duration + 0.3)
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

    private var lastVolume: Float = -1

    func setVolume(_ volume: Float) {
        let v = min(max(volume, 0), 1)
        guard abs(v - lastVolume) > 0.001 else { return }
        if lastVolume >= 0 { wake(for: 0.8) }
        lastVolume = v
        // Su = verso il fondo (volume alto), come il cursore sullo schermo.
        faderKnob.position.z = 0.08 - v * 0.09
    }

    // MARK: - Camera

    /// La scena scivola a sinistra di qualche punto (spostando la camera, così non resta una striscia vuota).
    func setShift(points: CGFloat) {
        let target = Float(points)
        guard target != shiftTarget else { return }
        shiftTarget = target
        wake(for: 1)
    }

    private func cameraPosition(for pose: CameraPose) -> SIMD3<Float> {
        let az = pose.azimuth * .pi / 180
        let el = pose.elevation * .pi / 180
        let dir = SIMD3<Float>(sin(az) * cos(el), sin(el), cos(az) * cos(el))
        return pose.target + dir * distance
    }

    private func applyCamera(_ pose: CameraPose) {
        self.pose = pose
        camera.camera.fieldOfViewInDegrees = pose.fov
        var offset = SIMD3<Float>.zero
        if shift != 0, let height = host.map({ Float($0.bounds.height) }), height > 0 {
            let az = pose.azimuth * .pi / 180
            let right = SIMD3<Float>(cos(az), 0, -sin(az))
            let metersPerPoint = 2 * distance * tan(pose.fov * .pi / 360) / height
            offset = right * shift * metersPerPoint
        }
        camera.look(at: pose.target + offset, from: cameraPosition(for: pose) + offset, relativeTo: nil)
    }

    private func animateCamera(to target: CameraPose, duration: Double, turns: Float = 0) {
        cameraMove = CameraMove(from: pose, to: target, start: clock, duration: duration, turns: turns)
    }

    func showCrate(duration: Double = 1.6) {
        wake(for: duration + 0.3)
        animateCamera(to: cratePose, duration: duration)
    }

    func showTurntable(duration: Double = 1.5) {
        wake(for: duration + 0.3)
        animateCamera(to: Self.turntablePose, duration: duration)
    }

    /// Posa immediata (quando si riapre l'app già dentro la sala).
    func jump(toCrate: Bool) {
        wake(for: 0.6)
        cameraMove = nil
        applyCamera(toCrate ? cratePose : Self.turntablePose)
        setLeverVisible(false)
    }

    /// L'arrivo: macro dall'alto sulla leva (dove era quella della Home), poi la camera si allontana
    /// fino all'assonometria, fa un giro completo e si ferma. Poi tocca alla leva (`popLever`).
    func startIntro(leverScreenY: CGFloat, finished: @escaping () -> Void) {
        guard let host else { return }
        wake(for: 11)
        setLever(up: true, animated: false)
        setLeverVisible(true)
        let size = host.bounds.size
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
            try? await Task.sleep(for: .seconds(1.1))
            finished()
        }
    }

    // MARK: - Ogni fotogramma

    private func tick(_ dt: TimeInterval) {
        clock += dt
        framesSinceWake += 1
        if framesSinceWake == 2, let host {
            // Il 3D ha già disegnato: via la foto (e il riflesso finto: ora gira il piatto vero).
            host.still.isHidden = true
            updateSheen()
        }
        if spinning {
            platterAngle -= Float(dt) * 2 * .pi * (33.333 / 60)
            platter.orientation = simd_quatf(angle: platterAngle, axis: [0, 1, 0])
        }
        var cameraDirty = false
        if abs(shift - shiftTarget) > 0.05 {
            shift += (shiftTarget - shift) * min(Float(dt) * 9, 1)
            if abs(shift - shiftTarget) <= 0.05 { shift = shiftTarget }
            cameraDirty = true
        }
        if let move = cameraMove {
            let p = min((clock - move.start) / move.duration, 1)
            let k = Float(move.turns > 0 ? easeSine(p) : easeCubic(p))
            var next = CameraPose.mix(move.from, move.to, k)
            if move.turns > 0 { next.azimuth = move.from.azimuth + 360 * move.turns * k }
            applyCamera(next)
            cameraDirty = false
            if p >= 1 {
                cameraMove = nil
                if move.turns > 0 {
                    var settled = move.to
                    settled.azimuth = move.to.azimuth.truncatingRemainder(dividingBy: 360)
                    applyCamera(settled)
                }
            }
        }
        if cameraDirty { applyCamera(pose) }
        if orbitTicking {
            let step = Int(clock / 0.14)
            if step != lastOrbitTick {
                lastOrbitTick = step
                Haptics.play(.tick)
            }
        }
        layoutCrate(dt: dt)
        sleepIfIdle()
    }

    private func easeCubic(_ x: Double) -> Double {
        x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }

    private func easeSine(_ x: Double) -> Double {
        -(cos(.pi * x) - 1) / 2
    }
}
