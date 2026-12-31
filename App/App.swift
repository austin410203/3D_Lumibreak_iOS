import SwiftUI
import LBCore

@main struct LumibreakApp: App {
  @StateObject private var game = Game()
  @Environment(\.scenePhase) private var phase
  var body: some Scene {
    WindowGroup {
      Root(g: game)
        .onChange(of: phase) { _, p in if p != .active { game.firing = false } }
        #if targetEnvironment(simulator)
        .task { if ProcessInfo.processInfo.arguments.contains("-demo") { await Demo.run(game) } }
        #endif
    }
  }
}

#if targetEnvironment(simulator)
/// CI 自動玩一輪：單人打物件與無人機，再用假玩家打一場對戰。截圖由 CI 依 CMSHOT 標記拍。
@MainActor enum Demo {
  static func shot(_ n: String) async { print("CMSHOT \(n)"); fflush(stdout)
    // CI 拍完會放一個檔案；最多等 25 秒
    let f = NSTemporaryDirectory() + "shot_" + n
    for _ in 0..<250 where !FileManager.default.fileExists(atPath: f) { try? await Task.sleep(for: .milliseconds(100)) }
  }
  static func check(_ c: Bool, _ n: String) { print(c ? "RULE OK \(n)" : "RULE BAD \(n)"); fflush(stdout) }
  static func shoot(_ g: Game, at p: @escaping () -> V3?, seconds: Double) async {
    g.firing = true; let end = Arena.now + seconds
    while Arena.now < end, let q = p() { g.arena.aim(at: q); try? await Task.sleep(for: .milliseconds(30)) }
    g.firing = false
  }
  static func run(_ g: Game) async {
    try? await Task.sleep(for: .seconds(2)); await shot("home"); check(Arena.assetsOK, "3D models load")
    g.withSafety(g.startSolo); await shot("safety"); g.acceptSafety(); g.tracking = true
    g.arena.simObjects(); g.arena.look(yaw: 0, pitch: 0); try? await Task.sleep(for: .seconds(1))
    let cup = g.arena.objects.items[0]; g.arena.aim(at: cup.position); await shot("object")
    await shoot(g, at: { g.arena.objects.items.first { $0.id == cup.id && $0.readyAt == 0 }?.position }, seconds: 4)
    check(g.arena.objects.items.first { $0.id == cup.id }!.readyAt > 0, "object broke")
    for _ in 0..<40 where g.arena.drones.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
    if let d = g.arena.drones.first { g.arena.aim(at: d.e.position(relativeTo: nil)) }; await shot("drone")
    let s = g.score; await shoot(g, at: { g.arena.drones.first?.e.position(relativeTo: nil) }, seconds: 10)
    check(g.score >= s + 100, "drone shot down")
    g.arena.clearDrones(); g.hp = Match.maxHP; g.wave = 5; g.arena.spawn(Wave(5)); try? await Task.sleep(for: .seconds(1.6))
    if let d = g.arena.drones.first { g.arena.aim(at: d.e.position(relativeTo: nil)) }; await shot("boss"); g.quit()

    g.host(); let foe = Player(id: UUID(), name: "Foe", arID: UUID()); _ = g.match.join(foe)
    g.arena.simPlayer(foe.arID!, at: V3(0.4, 0, -2.5)); await shot("lobby")
    g.startMatch(); g.weapon = .lance; g.ammo = 5; g.hackUntil = Arena.now + 60
    g.arena.aim(at: V3(0.4, 0, -2.5)); await shot("versus")
    await shoot(g, at: { V3(0.4, 0, -2.5) }, seconds: 4.5)
    check((g.mine?.kills ?? 0) >= 1, "player knocked out")
    g.arena.aim(at: V3(-2, 0, -1)); let k = g.match.player(foe.id)!.hp; await shoot(g, at: { V3(-2, 0, -1) }, seconds: 2)
    check(g.match.player(foe.id)!.hp >= k, "missed shots do nothing")
    g.match.remaining = 0.2; try? await Task.sleep(for: .seconds(1)); check(g.screen == .result, "match ends"); await shot("result")
    print("CMSHOT done"); fflush(stdout)
  }
}
#endif
