import Combine
import RealityKit
import SwiftUI
import UIKit

/// Il giradischi in 3D, costruito in codice con forme semplici (niente file 3D da modellare).
/// Misure vere, in metri: base 44 × 34 cm.
struct TurntableScene: UIViewRepresentable {
    /// C'è un disco sul piatto?
    var hasRecord: Bool
    /// Copertina per l'etichetta del disco.
    var label: UIImage?
    /// Il piatto gira (sta suonando).
    var spinning: Bool
    /// Braccio: nil = a riposo; altrimenti avanzamento nell'album (0…1).
    var armProgress: Double?
    /// Puntina sollevata (pausa).
    var armLifted: Bool
    /// Cambia valore per far partire l'arrivo della camera (giro attorno alla console).
    var introToken: Int
    var onIntroFinished: () -> Void = {}

    func makeCoordinator() -> TurntableCoordinator { TurntableCoordinator() }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(UIColor(red: 0.04, green: 0.035, blue: 0.05, alpha: 1))
        view.renderOptions.insert(.disableMotionBlur)
        context.coordinator.build(in: view)
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        let c = context.coordinator
        c.onIntroFinished = onIntroFinished
        c.setRecord(hasRecord, label: label)
        c.spinning = spinning
        c.setArm(progress: armProgress, lifted: armLifted)
        if introToken != c.lastIntroToken {
            c.lastIntroToken = introToken
            c.startIntro()
        }
    }

    static func dismantleUIView(_ view: ARView, coordinator: TurntableCoordinator) {
        coordinator.stop()
    }
}

@MainActor
final class TurntableCoordinator {
    var spinning = false
    var lastIntroToken = 0
    var onIntroFinished: () -> Void = {}

    private var camera = PerspectiveCamera()
    private let platter = Entity()
    private let disc = Entity()
    private let labelEntity = ModelEntity()
    private let armPivot = Entity()
    private var updates: Cancellable?
    private var angle: Float = 0
    private var hasRecord = false
    private var labelImage: UIImage?
    private var armState: (progress: Double?, lifted: Bool) = (nil, true)

    // Inquadratura finale: assonometria con il centro verso l'angolo anteriore destro.
    private let target = SIMD3<Float>(0.07, -0.02, 0.07)
    private let finalAzimuth: Float = 38
    private let finalElevation: Float = 33
    private let finalFOV: Float = 11
    private let distance: Float = 4
    private var introTime: Double?
    private var lastOrbitTick = 0

    // MARK: - Costruzione

    func build(in view: ARView) {
        let anchor = AnchorEntity(world: .zero)
        view.scene.addAnchor(anchor)

        camera.camera.fieldOfViewInDegrees = finalFOV
        anchor.addChild(camera)
        placeCamera(azimuth: finalAzimuth, elevation: finalElevation, fov: finalFOV, lookAt: target)

        let sun = DirectionalLight()
        sun.light.intensity = 2600
        sun.light.color = UIColor(red: 1, green: 0.95, blue: 0.9, alpha: 1)
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 2, depthBias: 2)
        sun.look(at: .zero, from: [-0.6, 1.4, 0.8], relativeTo: nil)
        anchor.addChild(sun)

        let warm = PointLight()
        warm.light.intensity = 9000
        warm.light.color = UIColor(red: 1, green: 0.55, blue: 0.3, alpha: 1)
        warm.light.attenuationRadius = 2
        warm.position = [0.5, 0.35, 0.6]
        anchor.addChild(warm)

        // Piano d'appoggio scuro.
        let floor = ModelEntity(mesh: .generatePlane(width: 4, depth: 4),
                                materials: [SimpleMaterial(color: UIColor(red: 0.06, green: 0.05, blue: 0.07, alpha: 1), roughness: 0.9, isMetallic: false)])
        anchor.addChild(floor)

        anchor.addChild(makeTurntable())

        updates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.tick(event.deltaTime) }
        }
    }

    func stop() {
        updates?.cancel()
        updates = nil
    }

    private func makeTurntable() -> Entity {
        let root = Entity()
        let graphite = SimpleMaterial(color: UIColor(red: 0.10, green: 0.09, blue: 0.12, alpha: 1), roughness: 0.55, isMetallic: false)
        let plate = SimpleMaterial(color: UIColor(red: 0.18, green: 0.16, blue: 0.20, alpha: 1), roughness: 0.32, isMetallic: true)
        let alu = SimpleMaterial(color: UIColor(red: 0.74, green: 0.72, blue: 0.76, alpha: 1), roughness: 0.22, isMetallic: true)
        let chrome = SimpleMaterial(color: .white, roughness: 0.08, isMetallic: true)
        let black = SimpleMaterial(color: UIColor(red: 0.04, green: 0.035, blue: 0.045, alpha: 1), roughness: 0.18, isMetallic: false)
        let felt = SimpleMaterial(color: UIColor(red: 0.08, green: 0.07, blue: 0.09, alpha: 1), roughness: 1, isMetallic: false)
        let led = UnlitMaterial(color: UIColor(red: 1, green: 0.48, blue: 0.24, alpha: 1))
        let green = UnlitMaterial(color: UIColor(red: 0.29, green: 0.87, blue: 0.5, alpha: 1))

        func add(_ mesh: MeshResource, _ material: RealityKit.Material, at position: SIMD3<Float>, to parent: Entity? = nil) -> ModelEntity {
            let entity = ModelEntity(mesh: mesh, materials: [material])
            entity.position = position
            (parent ?? root).addChild(entity)
            return entity
        }

        // Piedini.
        for x: Float in [-0.175, 0.175] {
            for z: Float in [-0.125, 0.125] {
                _ = add(.generateCylinder(height: 0.015, radius: 0.022), alu, at: [x, 0.0075, z])
            }
        }
        // Corpo e piastra superiore.
        _ = add(.generateBox(width: 0.44, height: 0.045, depth: 0.34, cornerRadius: 0.006), graphite, at: [0, 0.0375, 0])
        _ = add(.generateBox(width: 0.44, height: 0.007, depth: 0.34, cornerRadius: 0.003), plate, at: [0, 0.0635, 0])
        // Linea LED frontale, a puntini.
        let dotMesh = MeshResource.generateBox(size: 0.0028)
        var x: Float = -0.19
        while x < 0.12 {
            _ = add(dotMesh, led, at: [x, 0.045, 0.1702])
            x += 0.008
        }

        // Piatto (con lo strobo a LED sul bordo), tappetino, disco, etichetta, perno.
        platter.position = [-0.05, 0.067, 0]
        root.addChild(platter)
        _ = add(.generateCylinder(height: 0.018, radius: 0.15), alu, at: [0, 0.009, 0], to: platter)
        let strobe = MeshResource.generateBox(size: 0.0024)
        for i in 0..<120 {
            let a = Float(i) / 120 * 2 * .pi
            _ = add(strobe, led, at: [cos(a) * 0.1505, 0.013, sin(a) * 0.1505], to: platter)
        }
        _ = add(.generateCylinder(height: 0.002, radius: 0.146), felt, at: [0, 0.019, 0], to: platter)
        disc.position = [0, 0.021, 0]
        platter.addChild(disc)
        _ = add(.generateCylinder(height: 0.002, radius: 0.1435), black, at: [0, 0.001, 0], to: disc)
        // Qualche anello appena più chiaro: i solchi fra i brani.
        let ring = SimpleMaterial(color: UIColor(red: 0.09, green: 0.085, blue: 0.1, alpha: 1), roughness: 0.3, isMetallic: false)
        for r: Float in [0.128, 0.105, 0.082] {
            _ = add(.generateCylinder(height: 0.0021, radius: r), ring, at: [0, 0.001, 0], to: disc)
            _ = add(.generateCylinder(height: 0.0022, radius: r - 0.0012), black, at: [0, 0.001, 0], to: disc)
        }
        labelEntity.model = ModelComponent(mesh: .generatePlane(width: 0.096, depth: 0.096, cornerRadius: 0.048),
                                           materials: [UnlitMaterial(color: UIColor(red: 0.9, green: 0.45, blue: 0.2, alpha: 1))])
        labelEntity.position = [0, 0.00235, 0]
        disc.addChild(labelEntity)
        disc.isEnabled = false
        _ = add(.generateCylinder(height: 0.014, radius: 0.0035), chrome, at: [0.0, 0.026, 0], to: platter)

        // Base del braccio, torretta, quadrante antiskating.
        _ = add(.generateCylinder(height: 0.008, radius: 0.038), plate, at: [0.17, 0.071, -0.10])
        _ = add(.generateCylinder(height: 0.026, radius: 0.015), alu, at: [0.17, 0.088, -0.10])
        _ = add(.generateCylinder(height: 0.006, radius: 0.012), alu, at: [0.132, 0.070, -0.14])

        // Braccio: ruota attorno alla torretta.
        armPivot.position = [0.17, 0.104, -0.10]
        root.addChild(armPivot)
        let tube = add(.generateCylinder(height: 0.214, radius: 0.0032), chrome, at: [0, 0, 0.095], to: armPivot)
        tube.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        let weight = add(.generateCylinder(height: 0.04, radius: 0.017), alu, at: [0, 0, -0.045], to: armPivot)
        weight.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        let shell = Entity()
        shell.position = [0, -0.002, 0.2]
        shell.orientation = simd_quatf(angle: -22 * .pi / 180, axis: [0, 1, 0])
        armPivot.addChild(shell)
        _ = add(.generateBox(width: 0.024, height: 0.005, depth: 0.05, cornerRadius: 0.002), alu, at: [0, 0, 0.022], to: shell)
        _ = add(.generateBox(width: 0.016, height: 0.01, depth: 0.024, cornerRadius: 0.002), led, at: [0, -0.008, 0.026], to: shell)
        _ = add(.generateBox(width: 0.018, height: 0.003, depth: 0.005), chrome, at: [0.018, 0.001, 0.036], to: shell)
        setArmImmediate(angle: 0, lifted: true)

        // Appoggio del braccio, leva di sollevamento, accensione, tasti 33/45.
        _ = add(.generateCylinder(height: 0.026, radius: 0.006), alu, at: [0.19, 0.08, 0.10])
        _ = add(.generateBox(width: 0.018, height: 0.01, depth: 0.04, cornerRadius: 0.002), plate, at: [0.203, 0.072, -0.03])
        _ = add(.generateBox(width: 0.004, height: 0.004, depth: 0.03), chrome, at: [0.203, 0.08, -0.04])
        _ = add(.generateCylinder(height: 0.012, radius: 0.015), alu, at: [0.196, 0.073, 0.036])
        _ = add(.generateSphere(radius: 0.0025), green, at: [0.196, 0.0795, 0.026])
        for (i, on) in [true, false].enumerated() {
            let key = add(.generateBox(width: 0.032, height: 0.005, depth: 0.018, cornerRadius: 0.002), graphite,
                          at: [0.05 + Float(i) * 0.038, 0.0695, 0.145])
            _ = add(.generateSphere(radius: 0.002), on ? green : UnlitMaterial(color: .darkGray),
                    at: [0.011, 0.003, 0], to: key)
        }
        // Cerniere del coperchio, dietro.
        for hx: Float in [-0.13, 0.13] {
            _ = add(.generateBox(width: 0.054, height: 0.012, depth: 0.012, cornerRadius: 0.002), alu, at: [hx, 0.073, -0.162])
        }
        return root
    }

    // MARK: - Stato

    func setRecord(_ present: Bool, label: UIImage?) {
        if present != hasRecord {
            hasRecord = present
            if present {
                disc.isEnabled = true
                // Il disco scende sul piatto.
                disc.position = [0, 0.18, 0]
                var down = disc.transform
                down.translation = [0, 0.021, 0]
                disc.move(to: down, relativeTo: platter, duration: 1.8, timingFunction: .easeInOut)
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.8))
                    Haptics.play(.medium)
                }
            } else {
                var up = disc.transform
                up.translation = [0, 0.25, 0]
                disc.move(to: up, relativeTo: platter, duration: 1.4, timingFunction: .easeInOut)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(1.4))
                    guard let self, !self.hasRecord else { return }
                    self.disc.isEnabled = false
                }
            }
        }
        if let label, label !== labelImage {
            labelImage = label
            if let cg = label.cgImage, let texture = try? TextureResource.generate(from: cg, options: .init(semantic: .color)) {
                var material = UnlitMaterial()
                material.color = .init(tint: .white, texture: .init(texture))
                labelEntity.model?.materials = [material]
            }
        }
    }

    /// Angolo del braccio: 0 = a riposo; da -30° (primo solco) a -42° (ultimo).
    func setArm(progress: Double?, lifted: Bool) {
        let changed = armState.progress.map { _ in true } != progress.map { _ in true } || armState.lifted != lifted
        let moved = abs((armState.progress ?? -1) - (progress ?? -1)) > 0.004
        guard changed || moved else { return }
        let wasResting = armState.progress == nil
        armState = (progress, lifted)
        let angle: Float = progress.map { -30 - 12 * Float(min(max($0, 0), 1)) } ?? 0
        let duration: TimeInterval = changed ? 2.6 : 0.5
        var t = armPivot.transform
        t.rotation = simd_quatf(angle: angle * .pi / 180, axis: [0, 1, 0])
        t.translation = [0.17, lifted ? 0.116 : 0.104, -0.10]
        armPivot.move(to: t, relativeTo: armPivot.parent, duration: duration, timingFunction: .easeInOut)
        if changed {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(duration))
                // Puntina giù: colpo deciso. Su: click secco.
                Haptics.play(lifted ? .click : (wasResting ? .heavy : .medium))
            }
        }
    }

    private func setArmImmediate(angle: Float, lifted: Bool) {
        armPivot.orientation = simd_quatf(angle: angle * .pi / 180, axis: [0, 1, 0])
        armPivot.position = [0.17, lifted ? 0.116 : 0.104, -0.10]
    }

    // MARK: - Camera

    private func placeCamera(azimuth: Float, elevation: Float, fov: Float, lookAt point: SIMD3<Float>) {
        let az = azimuth * .pi / 180
        let el = elevation * .pi / 180
        let dir = SIMD3<Float>(sin(az) * cos(el), sin(el), cos(az) * cos(el))
        camera.camera.fieldOfViewInDegrees = fov
        camera.look(at: point, from: point + dir * distance, relativeTo: nil)
    }

    /// L'arrivo: dall'alto e da vicino si allarga all'assonometria,
    /// fa un giro completo attorno alla console e si ferma nell'inquadratura finale.
    func startIntro() {
        introTime = 0
        lastOrbitTick = 0
    }

    private func tick(_ dt: TimeInterval) {
        if spinning {
            angle -= Float(dt) * 2 * .pi * (33.333 / 60)
            platter.orientation = simd_quatf(angle: angle, axis: [0, 1, 0])
        }
        guard var t = introTime else { return }
        t += dt
        introTime = t
        let total = 10.0
        let p = min(t / total, 1)
        let start = SIMD3<Float>(-0.05, 0.07, 0)
        if p < 0.28 {
            // Dall'alto, vicinissimo, verso l'assonometria.
            let k = Float(ease(p / 0.28))
            placeCamera(azimuth: finalAzimuth,
                        elevation: 88 + (finalElevation - 88) * k,
                        fov: 4 + (finalFOV * 1.5 - 4) * k,
                        lookAt: start + (target - start) * k)
        } else if p < 0.82 {
            // Giro completo attorno alla console, con piccole vibrazioni continue.
            let k = Float(ease((p - 0.28) / 0.54))
            placeCamera(azimuth: finalAzimuth + 360 * k, elevation: finalElevation, fov: finalFOV * 1.5, lookAt: target)
            let step = Int(t / 0.16)
            if step != lastOrbitTick {
                lastOrbitTick = step
                Haptics.play(.tick)
            }
        } else {
            let k = Float(ease((p - 0.82) / 0.18))
            placeCamera(azimuth: finalAzimuth, elevation: finalElevation, fov: finalFOV * 1.5 + (finalFOV - finalFOV * 1.5) * k, lookAt: target)
        }
        if p >= 1 {
            introTime = nil
            placeCamera(azimuth: finalAzimuth, elevation: finalElevation, fov: finalFOV, lookAt: target)
            onIntroFinished()
        }
    }

    private func ease(_ x: Double) -> Double {
        x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }
}
