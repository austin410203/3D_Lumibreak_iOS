import ARKit
import Combine
import RealityKit
import UIKit
import LBCore

/// AR 場景：相機、對位、物件光環、無人機、光束。模擬器上改用假房間。
@MainActor final class Arena: NSObject {
  let view: ARView
  var onFrame: (Double, Float) -> Void = { _, _ in }
  var onCollab: (Data) -> Void = { _ in }
  var onTracking: (Bool) -> Void = { _ in }
  var onDroneShot: (Int) -> Void = { _ in }

  private(set) var objects = RoomObjects()
  private(set) var detectorHasModel = false
  private let root = AnchorEntity(world: .zero)
  private var sub: Cancellable?
  private var rings: [Int: Entity] = [:]
  private let gun = Arena.model("blaster")
  private var kick: Float = 0
  var showGun = false
  private var beams: [(e: Entity, until: Double)] = []
  private struct Bolt { var e: Entity, dir: V3, damage: Int, life: Float }
  private var bolts: [Bolt] = []
  final class Drone { let e: Entity, boss: Bool; var hp: Int, next: Double, seed: Float, home: V3
    init(_ e: Entity, boss: Bool, hp: Int, next: Double, home: V3) { self.e = e; self.boss = boss; self.hp = hp; self.next = next; self.home = home; seed = .random(in: 0...6) } }
  private(set) var drones: [Drone] = []
  private var wave: Wave?
  /// arID → 世界座標
  private(set) var remote: [UUID: simd_float4x4] = [:]
  private var remoteAt: [UUID: Double] = [:]
  private var tags: [UUID: AnchorEntity] = [:]
  static var now: Double { ProcessInfo.processInfo.systemUptime }

  #if targetEnvironment(simulator)
  private let simCam = PerspectiveCamera()
  private(set) var yaw: Float = 0, pitch: Float = 0
  let arID = UUID()
  #else
  private let detector = Detector()
  private var lastDetect = 0.0, tracked = false
  var arID: UUID { view.session.identifier }
  #endif

  override init() {
    #if targetEnvironment(simulator)
    view = ARView(frame: .zero)
    #else
    view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    detectorHasModel = detector.usesModel
    #endif
    super.init()
    view.scene.addAnchor(root)
    if let gun { gun.isEnabled = false; root.addChild(gun) }
    #if targetEnvironment(simulator)
    simRoom()
    #else
    view.session.delegate = self
    #endif
    sub = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] e in
      let dt = Float(min(e.deltaTime, 0.1)); MainActor.assumeIsolated { self?.step(dt) }
    }
  }

  // MARK: 開始與結束
  func start(multiplayer: Bool) {
    clearDrones(); rings.values.forEach { $0.removeFromParent() }; rings = [:]; objects = RoomObjects()
    tags.values.forEach { $0.removeFromParent() }; tags = [:]; remote = [:]; remoteAt = [:]
    UIApplication.shared.isIdleTimerDisabled = true
    #if !targetEnvironment(simulator)
    let c = ARWorldTrackingConfiguration()
    c.planeDetection = [.horizontal, .vertical]
    c.isCollaborationEnabled = multiplayer
    if ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentationWithDepth) { c.frameSemantics.insert(.personSegmentationWithDepth) }
    if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
      c.sceneReconstruction = .mesh; view.environment.sceneUnderstanding.options.insert(.occlusion)
    }
    view.session.run(c, options: [.resetTracking, .removeExistingAnchors])
    #endif
  }
  func stop() {
    clearDrones(); UIApplication.shared.isIdleTimerDisabled = false
    #if !targetEnvironment(simulator)
    view.session.pause()
    #endif
  }

  var camera: (pos: V3, dir: V3, m: simd_float4x4) {
    let m = view.cameraTransform.matrix
    return (V3(m.columns.3.x, m.columns.3.y, m.columns.3.z), norm(-V3(m.columns.2.x, m.columns.2.y, m.columns.2.z)), m)
  }

  // MARK: 準星證據
  var pixel: Pixel {
    #if targetEnvironment(simulator)
    return Pixel(person: nil, depth: nil)
    #else
    guard let f = view.session.currentFrame, let seg = f.segmentationBuffer else { return Pixel(person: nil, depth: nil) }
    // 分割圖與相機影像同方向、同中心，準星在畫面正中央，所以直接取圖中心 5×5
    CVPixelBufferLockBaseAddress(seg, .readOnly); defer { CVPixelBufferUnlockBaseAddress(seg, .readOnly) }
    guard let p = CVPixelBufferGetBaseAddress(seg) else { return Pixel(person: nil, depth: nil) }
    let w = CVPixelBufferGetWidth(seg), h = CVPixelBufferGetHeight(seg), row = CVPixelBufferGetBytesPerRow(seg)
    var spots: [(Int, Int)] = []
    for y in h / 2 - 2...h / 2 + 2 { for x in w / 2 - 2...w / 2 + 2 where p.load(fromByteOffset: y * row + x, as: UInt8.self) > 127 { spots.append((x, y)) } }
    guard spots.count >= 5 else { return Pixel(person: false, depth: nil) }
    var depth: Float?
    if let d = f.estimatedDepthData {
      CVPixelBufferLockBaseAddress(d, .readOnly); defer { CVPixelBufferUnlockBaseAddress(d, .readOnly) }
      if let q = CVPixelBufferGetBaseAddress(d) {
        let dw = CVPixelBufferGetWidth(d), dh = CVPixelBufferGetHeight(d), dr = CVPixelBufferGetBytesPerRow(d)
        let v = spots.map { q.load(fromByteOffset: ($0.1 * dh / h) * dr + ($0.0 * dw / w) * 4, as: Float32.self) }.filter { $0.isFinite && $0 > 0 }.sorted()
        if !v.isEmpty { depth = v[v.count / 2] }
      }
    }
    return Pixel(person: true, depth: depth)
    #endif
  }

  func apply(_ d: Data) {
    #if !targetEnvironment(simulator)
    if let c = try? NSKeyedUnarchiver.unarchivedObject(ofClass: ARSession.CollaborationData.self, from: d) { view.session.update(with: c) }
    #endif
  }

  // MARK: 每格更新
  private func step(_ dt: Float) {
    let now = Arena.now, cam = camera
    holdGun(dt)
    // ARKit 不提供參與者的追蹤狀態：3 秒沒更新就當作「未對位」，不用過期位置判定
    for (id, t) in remoteAt where now - t > 3 { remote[id] = nil; remoteAt[id] = nil }
    beams.removeAll { b in if now > b.until { b.e.removeFromParent(); return true }; return false }
    for d in drones {
      let t = Float(now) + d.seed
      let bob = V3(sin(t * 0.9) * 0.45, sin(t * 1.7) * 0.18, cos(t * 0.7) * 0.3)
      let p = d.e.position(relativeTo: nil); d.e.setPosition(p + (d.home + bob - p) * min(1, dt * 2.5), relativeTo: nil)
      if len(cam.pos - p) > 0.05 { d.e.look(at: cam.pos, from: d.e.position(relativeTo: nil), relativeTo: nil) }
      if let w = wave, now > d.next {
        d.next = now + w.fireEvery * .random(in: 0.8...1.3)
        for k in 0..<(d.boss ? 3 : 1) {
          let e = ModelEntity(mesh: .generateSphere(radius: 0.045), materials: [UnlitMaterial(color: .systemPink)]); root.addChild(e)
          e.setPosition(p, relativeTo: nil)
          bolts.append(Bolt(e: e, dir: norm(cam.pos + V3(Float(k) * 0.5 - (d.boss ? 0.5 : 0), 0, 0) - p), damage: w.damage, life: 4))
        }
      }
    }
    for i in bolts.indices.reversed() {
      bolts[i].life -= dt; bolts[i].e.setPosition(bolts[i].e.position(relativeTo: nil) + bolts[i].dir * dt * 2.4, relativeTo: nil)
      let near = len(bolts[i].e.position(relativeTo: nil) - cam.pos) < 0.2
      if near { onDroneShot(bolts[i].damage) }
      if near || bolts[i].life < 0 { bolts[i].e.removeFromParent(); bolts.remove(at: i) }
    }
    for it in objects.items where it.confirmed {
      let r = rings[it.id] ?? { let e = Arena.ring(it.effect.color); root.addChild(e); rings[it.id] = e; return e }()
      r.setPosition(it.position, relativeTo: nil); r.isEnabled = now >= it.readyAt
      r.orientation = simd_quatf(angle: Float(now), axis: [0, 1, 0])
      r.scale = .one * (0.6 + 0.4 * Float(it.hp) / Float(RoomObjects.hp))
    }
    for (id, e) in rings where !objects.items.contains(where: { $0.id == id }) { e.removeFromParent(); rings[id] = nil }
    onFrame(now, dt)
  }

  // MARK: 射擊
  func droneTarget(spread: Float) -> Drone? {
    let c = camera
    return drones.compactMap { d -> (Drone, Float)? in
      let v = d.e.position(relativeTo: nil) - c.pos, along = simd_dot(v, c.dir); guard along > 0.1 else { return nil }
      let gap = len(v - c.dir * along); return gap < (d.boss ? 0.42 : 0.24) + spread ? (d, along) : nil
    }.min { $0.1 < $1.1 }?.0
  }
  /// true＝擊落
  func damage(_ d: Drone, _ n: Int) -> Bool {
    d.hp -= n; guard d.hp <= 0 else { return false }
    burst(d.e.position(relativeTo: nil), .systemPink); d.e.removeFromParent(); drones.removeAll { $0 === d }; return true
  }
  func blastDrones(_ n: Int) -> Int { drones.filter { damage($0, n) }.count }
  func hitObject(_ id: Int, _ n: Int) -> Effect? {
    guard let it = objects.items.first(where: { $0.id == id }) else { return nil }
    let e = objects.damage(id, n, now: Arena.now); if e != nil { burst(it.position, it.effect.color) }; return e
  }
  func beam(_ w: Weapon, to distance: Float, color: UIColor) {
    let c = camera
    kick = w == .pulse ? 0.45 : 1
    line(from: muzzle, to: c.pos + c.dir * distance, w == .lance ? 0.022 : 0.009, color)
  }
  /// 其他玩家開槍：光束從他手機在我世界裡的位置射出
  func remoteBeam(_ arID: UUID, _ w: Weapon, color: UIColor) {
    guard let m = remote[arID] else { return }
    let p = V3(m.columns.3.x, m.columns.3.y, m.columns.3.z), d = norm(-V3(m.columns.2.x, m.columns.2.y, m.columns.2.z))
    line(from: p + d * 0.2, to: p + d * 8, w == .lance ? 0.03 : 0.014, color)
  }
  private func line(from a: V3, to b: V3, _ t: Float, _ color: UIColor) {
    let l = len(b - a); guard l > 0.05 else { return }
    let e = ModelEntity(mesh: .generateBox(size: [t, t, l]), materials: [UnlitMaterial(color: color)]); root.addChild(e)
    e.look(at: b, from: (a + b) / 2, relativeTo: nil); beams.append((e, Arena.now + 0.09))
  }
  func burst(_ p: V3, _ color: UIColor) {
    for _ in 0..<14 {
      let e = ModelEntity(mesh: .generateBox(size: Float.random(in: 0.015...0.045)), materials: [UnlitMaterial(color: color)])
      root.addChild(e); e.setPosition(p, relativeTo: nil)
      var t = e.transform; t.translation += V3(Float.random(in: -0.6...0.6), Float.random(in: -0.5...0.7), Float.random(in: -0.6...0.6)); t.scale = V3(repeating: 0.05)
      e.move(to: t, relativeTo: root, duration: 0.55, timingFunction: .easeOut); beams.append((e, Arena.now + 0.55))
    }
  }

  // MARK: 無人機
  func spawn(_ w: Wave) {
    wave = w; let c = camera, yaw0 = atan2(c.dir.x, c.dir.z)
    for i in 0..<w.drones {
      let a = yaw0 + (w.boss ? 0 : Float(i) / Float(max(1, w.drones - 1)) * 2.2 - 1.1), r: Float = w.boss ? 2.8 : .random(in: 1.8...3)
      let e = Arena.drone(boss: w.boss); root.addChild(e)
      let home = c.pos + V3(sin(a) * r, .random(in: 0...0.6), cos(a) * r)
      e.setPosition(home + V3(0, 1.5, 0), relativeTo: nil)
      drones.append(Drone(e, boss: w.boss, hp: w.hp, next: Arena.now + 1.5 + .random(in: 0...2), home: home))
    }
  }
  func clearDrones() { drones.forEach { $0.e.removeFromParent() }; drones = []; bolts.forEach { $0.e.removeFromParent() }; bolts = []; wave = nil }

  // 模型由 blender/build.py 產生，正面朝 -Z
  private static func model(_ n: String) -> Entity? {
    guard let u = Bundle.main.url(forResource: n, withExtension: "usdz") else { return nil }
    return try? Entity.load(contentsOf: u)
  }
  private static let droneAsset = model("drone"), bossAsset = model("boss")
  static var assetsOK: Bool { droneAsset != nil && bossAsset != nil && model("blaster") != nil }
  private static func drone(boss: Bool) -> Entity {
    let e = Entity(); e.scale = V3(repeating: boss ? 1.9 : 1)
    if let a = boss ? bossAsset : droneAsset { e.addChild(a.clone(recursive: true)) }
    return e
  }

  // MARK: 手上的光槍
  private func holdGun(_ dt: Float) {
    guard let gun else { return }
    gun.isEnabled = showGun; guard showGun else { return }
    kick = max(0, kick - dt * 7)
    let m = camera.m, sway = Float(Arena.now)
    let local = Transform(scale: V3(repeating: 0.85), rotation: simd_quatf(angle: kick * 0.16, axis: [1, 0, 0]) * simd_quatf(angle: 0.07, axis: [0, 1, 0]),
                          translation: [0.055, -0.105 + sin(sway * 1.6) * 0.0015 + kick * 0.006, -0.34 + kick * 0.03])
    gun.setTransformMatrix(m * local.matrix, relativeTo: nil)
  }
  private var muzzle: V3 { let c = camera; return gun?.convert(position: V3(0, 0.005, -0.13), to: nil) ?? c.pos + c.dir * 0.2 }
  private static func ring(_ color: UIColor) -> Entity {
    let e = Entity(), m = UnlitMaterial(color: color)
    for i in 0..<10 {
      let a = Float(i) / 10 * 2 * .pi, b = ModelEntity(mesh: .generateBox(size: [0.05, 0.01, 0.01], cornerRadius: 0.004), materials: [m])
      b.position = [cos(a) * 0.14, 0, sin(a) * 0.14]; b.orientation = simd_quatf(angle: -a + .pi / 2, axis: [0, 1, 0]); e.addChild(b)
    }
    let gem = ModelEntity(mesh: .generateBox(size: 0.035), materials: [m]); gem.position.y = 0.16; gem.orientation = simd_quatf(angle: .pi / 4, axis: norm([1, 0, 1])); e.addChild(gem)
    return e
  }

  // MARK: 玩家標記
  func mark(_ arID: UUID, color: UIColor, visible: Bool) {
    guard let m = remote[arID] else { return }
    let a = tags[arID] ?? {
      let a = AnchorEntity(world: .zero), g = Arena.ring(color); g.scale = .one * 1.6; a.addChild(g); view.scene.addAnchor(a); tags[arID] = a; return a
    }()
    a.isEnabled = visible
    a.setPosition(V3(m.columns.3.x, m.columns.3.y + 0.45, m.columns.3.z), relativeTo: nil)
  }

  // MARK: 模擬器假房間（自動測試用）
  #if targetEnvironment(simulator)
  private func simRoom() {
    view.environment.background = .color(UIColor(red: 0.10, green: 0.12, blue: 0.17, alpha: 1))
    root.addChild(simCam)
    let floor = ModelEntity(mesh: .generatePlane(width: 9, depth: 9), materials: [SimpleMaterial(color: .darkGray, isMetallic: false)]); floor.position.y = -1.4; root.addChild(floor)
    let sun = DirectionalLight(); sun.light.intensity = 3000; sun.look(at: .zero, from: [2, 4, 3], relativeTo: nil); root.addChild(sun)
  }
  func simObjects() { for (l, p) in [("cup", V3(-0.5, -0.4, -2)), ("chair", V3(0.7, -0.6, -2.4)), ("laptop", V3(0, 0.5, -2.2))] { for _ in 0..<3 { objects.see(l, at: p, now: Arena.now) } } }
  func simPlayer(_ id: UUID, at p: V3) { var m = matrix_identity_float4x4; m.columns.3 = [p.x, p.y, p.z, 1]; remote[id] = m }
  func look(yaw y: Float, pitch p: Float) {
    yaw = y; pitch = max(-1.2, min(1.2, p))
    simCam.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: pitch, axis: [1, 0, 0])
  }
  func aim(at p: V3) { let d = norm(p - camera.pos); look(yaw: atan2(-d.x, -d.z), pitch: asin(d.y)) }
  #endif
}

#if !targetEnvironment(simulator)
extension Arena: ARSessionDelegate {
  func session(_ session: ARSession, didUpdate frame: ARFrame) {
    var ok = false; if case .normal = frame.camera.trackingState { ok = true }
    if ok != tracked { tracked = ok; onTracking(ok) }
    let now = Arena.now
    // 辨識每秒最多 5 次；機身過熱時降到 2 次
    let hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
    guard ok, now - lastDetect > (hot ? 0.5 : 0.2) else { return }; lastDetect = now
    // 先算好這一格的投影，辨識完成時相機可能已經轉開
    let size = view.bounds.size; guard size.width > 0 else { return }
    let camM = frame.camera.transform, K = frame.camera.intrinsics, res = frame.camera.imageResolution
    detector.run(frame.capturedImage) { [weak self] boxes in
      guard let self else { return }
      for b in boxes where Effect.of(b.label) != nil {
        // 直式 (u,v) → 感光元件橫式像素 → 當時相機的射線
        let u = b.x + b.w / 2, v = b.y + b.h / 2
        let px = v * Float(res.width), py = (1 - u) * Float(res.height)
        let local = V3((px - K[2][0]) / K[0][0], -(py - K[2][1]) / K[1][1], -1), w = camM * SIMD4<Float>(local, 0)
        let o = V3(camM.columns.3.x, camM.columns.3.y, camM.columns.3.z), dir = norm(V3(w.x, w.y, w.z))
        let q = ARRaycastQuery(origin: o, direction: dir, allowing: .estimatedPlane, alignment: .any)
        guard let hit = self.view.session.raycast(q).first else { continue }
        let c = hit.worldTransform.columns.3, p = V3(c.x, c.y, c.z)
        if len(p - o) < 7 { self.objects.see(b.label, at: p, now: now) }
      }
    }
  }
  func session(_ session: ARSession, didOutputCollaborationData data: ARSession.CollaborationData) {
    if let d = try? NSKeyedArchiver.archivedData(withRootObject: data, requiringSecureCoding: true) { onCollab(d) }
  }
  func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { track(anchors) }
  func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { track(anchors) }
  func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
    for case let a as ARParticipantAnchor in anchors { if let s = a.sessionIdentifier { remote[s] = nil; tags.removeValue(forKey: s)?.removeFromParent() } }
  }
  private func track(_ anchors: [ARAnchor]) {
    for case let a as ARParticipantAnchor in anchors {
      guard let s = a.sessionIdentifier else { continue }
      if a.transform.columns.3.x.isFinite { remote[s] = a.transform; remoteAt[s] = Arena.now } else { remote[s] = nil; remoteAt[s] = nil }
    }
  }
}
#endif

extension Effect {
  var color: UIColor {
    switch self { case .heal: return .systemGreen; case .hack: return .systemPurple; case .shield: return .systemCyan; case .blast: return .systemOrange; case .boost: return .systemYellow }
  }
  var icon: String {
    switch self { case .heal: return "cross.fill"; case .hack: return "eye.fill"; case .shield: return "shield.fill"; case .blast: return "burst.fill"; case .boost: return "bolt.fill" }
  }
}
