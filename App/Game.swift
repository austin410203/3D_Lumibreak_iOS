import Combine
import RealityKit
import UIKit
import LBCore

@MainActor final class Game: ObservableObject {
  enum Screen { case home, safety, lobby, play, result }
  @Published var screen: Screen = .home { didSet { arena.showGun = screen == .play } }
  @Published var solo = true
  @Published var code = ""
  @Published var status = ""
  @Published var notice = ""
  @Published var match = Match()
  @Published var weapon: Weapon = .pulse
  @Published var ammo = Weapon.pulse.magazine
  @Published var reloading = false
  @Published var firing = false
  @Published var tracking = false
  @Published var hitFlash = false
  @Published var hurtFlash = false
  @Published var hp = Match.maxHP
  @Published var shield = 0
  @Published var wave = 0
  @Published var score = 0
  @Published var aimed: RoomObjects.Item?
  @Published var aligned = 0
  @Published var hackUntil = 0.0
  @Published var name: String { didSet { UserDefaults.standard.set(name, forKey: "name") } }
  @Published var best = UserDefaults.standard.integer(forKey: "best")
  let me: UUID
  let arena = Arena(), net = Net(), sfx = Sfx()
  var isHost = false
  private var lastShot = 0.0, boostUntil = 0.0, lastPush = 0.0, lastUI = 0.0, noticeUntil = 0.0, nextWaveAt: Double?, reloadToken = 0
  private var pending: (() -> Void)?
  var now: Double { Arena.now }

  init() {
    let d = UserDefaults.standard
    me = d.string(forKey: "me").flatMap(UUID.init) ?? UUID(); d.set(me.uuidString, forKey: "me")
    name = d.string(forKey: "name") ?? "P\(Int.random(in: 10...99))"
    arena.onFrame = { [weak self] t, _ in self?.frame(t) }
    arena.onTracking = { [weak self] in self?.tracking = $0 }
    arena.onCollab = { [weak self] in self?.net.sendCollab($0) }
    arena.onDroneShot = { [weak self] in self?.hurt($0) }
    net.onCollab = { [weak self] in self?.arena.apply($0) }
    net.onMsg = { [weak self] in self?.receive($0, $1) }
    net.onReady = { [weak self] in guard let self, !self.isHost else { return }; self.net.send(.hello(self.profile)) }
    net.onLost = { [weak self] in self?.lost($0) }
    net.onFail = { [weak self] in self?.status = L("netfail") }
  }
  var profile: Player { Player(id: me, name: String(name.prefix(12)), arID: arena.arID) }
  var mine: Player? { match.player(me) }
  var alive: Bool { solo ? hp > 0 : mine?.alive ?? false }

  // MARK: 流程
  func withSafety(_ go: @escaping () -> Void) { pending = go; screen = .safety }
  func acceptSafety() { let p = pending; pending = nil; p?() }
  func startSolo() {
    solo = true; isHost = false; net.stop(); arena.start(multiplayer: false); hp = Match.maxHP; shield = 0; wave = 0; score = 0
    resetGun(); nextWaveAt = now + 4; screen = .play
  }
  func host() {
    solo = false; isHost = true; match = Match(); code = String((0..<4).map { _ in "ABCDEFGHJKMNPQRSTUVWXYZ".randomElement()! })
    arena.start(multiplayer: true); _ = match.join(profile); status = ""; net.host(code: code); screen = .lobby
  }
  func join(_ c: String) {
    solo = false; isHost = false; match = Match(); code = c.uppercased(); arena.start(multiplayer: true)
    status = L("searching"); net.join(code: code); screen = .lobby
  }
  func setMode(_ m: Mode) { guard isHost else { return }; match.setMode(m); push() }
  func startMatch() { guard isHost, match.players.count > 1 else { return }; match.start(now: now); push(); enterMatch() }
  private func enterMatch() { resetGun(); hackUntil = 0; screen = .play }
  func rematch() { if solo { startSolo() } else if isHost { match.phase = .lobby; push(); screen = .lobby } }
  func quit() { net.stop(); arena.stop(); firing = false; status = ""; isHost = false; match = Match(); screen = .home }
  private func resetGun() { reloadToken += 1; reloading = false; firing = false; ammo = weapon.magazine; boostUntil = 0 }

  // MARK: 網路
  private func push() { net.send(.match(match)); lastPush = now }
  private func receive(_ m: Msg, _ p: Net.Peer) {
    if isHost {
      switch m {
      case .hello(let pl):
        guard p.id == nil, pl.id != me, !net.peers.contains(where: { $0.id == pl.id }) else { net.drop(p); return }
        var clean = Player(id: pl.id, name: String(pl.name.prefix(12)), arID: pl.arID); clean.team = 0
        if match.join(clean) { p.id = pl.id; push() } else { net.send(.refused, to: p) }
      // 只接受本人提出的命中與效果
      case .claim(let c): if c.shooter == p.id, match.hit(c, now: now) { push() }
      case .use(let e, let id, let t): if id == p.id { match.use(e, by: id, targets: t, now: now); push() }
      case .fired(let id, let w): if id == p.id { net.send(m, except: p); remoteFire(id, w) }
      default: break
      }
    } else {
      switch m {
      case .match(let n): adopt(n)
      case .refused: status = L("full"); net.stop()
      case .fired(let id, let w): if id != me { remoteFire(id, w) }
      default: break
      }
    }
  }
  private func adopt(_ n: Match) {
    let old = match; match = n; status = ""
    if old.phase != .playing, n.phase == .playing { enterMatch() }
    if n.phase == .lobby, screen == .result { screen = .lobby }
    react(old)
  }
  /// 比對前後狀態，播放受傷、倒地、結束
  private func react(_ old: Match) {
    guard match.phase != .lobby, let a = old.player(me), let b = mine else { return }
    if a.alive, !b.alive { sfx.play(.down); firing = false }
    else if b.hp + b.shield < a.hp + a.shield, b.alive { flashHurt() }
    if !a.alive, b.alive { resetGun() }
    if b.kills > a.kills { say(L("knockout")) }
    if old.phase == .playing, match.phase == .ended { firing = false; sfx.play(.power); screen = .result }
  }
  private func remoteFire(_ id: UUID, _ w: Weapon) { if let a = match.player(id)?.arID { arena.remoteBeam(a, w, color: color(id)); sfx.play(sound(w), volume: 0.2) } }
  private func lost(_ id: UUID?) {
    if isHost { if let id { let old = match; match.leave(id); match.tick(now: now); react(old); push() } }
    else if !solo, screen != .home { quit(); status = L("hostleft") }
  }
  func color(_ id: UUID) -> UIColor {
    let c: [UIColor] = [.systemCyan, .systemOrange, .systemGreen, .systemPurple, .systemYellow, .systemPink]
    return c[abs(match.player(id)?.team ?? 0) % c.count]
  }

  // MARK: 每格
  private func frame(_ t: Double) {
    guard screen == .play || screen == .lobby else { return }
    if isHost, match.phase == .playing { let old = match; match.tick(now: t); react(old); if t - lastPush > 0.5 { push() } }
    if t - lastUI > 0.1 {
      lastUI = t
      if !solo {
        let others = match.players.filter { $0.id != me }
        aligned = others.filter { $0.arID.map { arena.remote[$0] != nil } ?? false }.count
        for p in others { if let a = p.arID {
          // 隊友一直顯示；敵人只有入侵期間才標出
          arena.mark(a, color: color(p.id), visible: screen == .lobby || p.team == mine?.team || t < hackUntil)
        } }
      }
      let c = arena.camera, a = arena.objects.target(origin: c.pos, dir: c.dir, now: t); if a != aimed { aimed = a }
      if noticeUntil > 0, t > noticeUntil { notice = ""; noticeUntil = 0 }
    }
    guard screen == .play else { return }
    if solo, arena.drones.isEmpty, hp > 0 {
      if let n = nextWaveAt { if t >= n { nextWaveAt = nil; wave += 1; arena.spawn(Wave(wave)); say(L(wave % 5 == 0 ? "boss" : "wave") + " \(wave)") } }
      else { nextWaveAt = t + 3; hp = min(Match.maxHP, hp + 60) }
    }
    if firing { fire(t) }
  }

  // MARK: 射擊
  func select(_ w: Weapon) { weapon = w; reloadToken += 1; reloading = false; ammo = 0; reload() }
  func reload() {
    guard !reloading, ammo < weapon.magazine else { return }
    reloading = true; reloadToken += 1; let k = reloadToken, w = weapon; sfx.play(.reload)
    DispatchQueue.main.asyncAfter(deadline: .now() + w.reload) { [weak self] in
      guard let self, self.reloadToken == k else { return }; self.reloading = false; self.ammo = w.magazine
    }
  }
  private func sound(_ w: Weapon) -> Sfx.Kind { switch w { case .pulse: return .pulse; case .lance: return .lance; case .scatter: return .scatter } }
  func fire(_ t: Double) {
    guard alive, !reloading, t - lastShot >= weapon.interval * (t < boostUntil ? 0.5 : 1) else { return }
    guard ammo > 0 else { reload(); return }
    lastShot = t; ammo -= 1; sfx.play(sound(weapon))
    if !solo { net.send(.fired(me, weapon)) }
    var reach: Float = 8
    if solo, let d = arena.droneTarget(spread: weapon.spread) {
      reach = len(d.e.position(relativeTo: nil) - arena.camera.pos); score += 5; confirmHit()
      if arena.damage(d, weapon.damage(at: reach)) { score += d.boss ? 1000 : 100; sfx.play(.pop) }
    } else if !solo, let r = shootPlayers() { reach = r }
    else { reach = shootObject() ?? reach }
    arena.beam(weapon, to: reach, color: solo ? .systemCyan : color(me))
    if ammo == 0 { reload() }
  }
  /// 回傳距離＝這一槍已經用在玩家身上
  private func shootPlayers() -> Float? {
    guard let mine else { return nil }
    var seen: [Seen] = [], unseen: [(id: UUID, friendly: Bool)] = []
    for p in match.players where p.id != me && p.alive {
      let f = p.team == mine.team
      if let a = p.arID, let m = arena.remote[a] {
        seen.append(Seen(id: p.id, friendly: f, position: V3(m.columns.3.x, m.columns.3.y, m.columns.3.z), forward: -V3(m.columns.2.x, m.columns.2.y, m.columns.2.z)))
      } else { unseen.append((p.id, f)) }
    }
    let c = arena.camera
    switch Aim.resolve(origin: c.pos, dir: c.dir, pixel: arena.pixel, weapon: weapon, seen: seen, unseen: unseen, total: match.players.count) {
    case .hit(let id, let d):
      let claim = HitClaim(shooter: me, target: id, weapon: weapon, distance: d); confirmHit()
      if isHost { let old = match; if match.hit(claim, now: now) { push(); react(old) } } else { net.send(.claim(claim)) }
      return d
    case .friendly: say(L("friendly")); return 3
    case .notAligned: say(L("align")); return 3
    case .miss: return nil
    }
  }
  private func shootObject() -> Float? {
    let c = arena.camera; guard let it = arena.objects.target(origin: c.pos, dir: c.dir, now: now) else { return nil }
    confirmHit()
    if let e = arena.hitObject(it.id, weapon.damage) { trigger(e) }
    return len(it.position - c.pos)
  }
  private func trigger(_ e: Effect) {
    sfx.play(.pop); sfx.play(.power); say(L("fx_" + e.rawValue))
    if e == .boost { boostUntil = now + 6 }; if e == .hack { hackUntil = now + 8 }
    if solo {
      switch e {
      case .heal: hp = min(Match.maxHP, hp + 120)
      case .shield: shield = min(Match.maxShield, shield + 100)
      case .blast: score += arena.blastDrones(150) * 100
      case .hack: score += arena.blastDrones(40) * 100
      case .boost: break
      }
      return
    }
    // 震波：5 公尺內、已對位的對手
    let c = arena.camera.pos
    let near = match.players.filter { p in p.id != me && (p.arID.flatMap { arena.remote[$0] }.map { len(V3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z) - c) < 5 } ?? false) }.map(\.id)
    if isHost { let old = match; match.use(e, by: me, targets: near, now: now); push(); react(old) } else { net.send(.use(e, me, near)) }
  }
  private func hurt(_ n: Int) {
    guard solo, screen == .play, hp > 0 else { return }
    let s = min(shield, n); shield -= s; hp = max(0, hp - n + s); flashHurt()
    if hp == 0 {
      firing = false; sfx.play(.down); arena.clearDrones()
      if score > best { best = score; UserDefaults.standard.set(best, forKey: "best") }
      screen = .result
    }
  }
  private func confirmHit() { sfx.play(.hit, volume: 0.3); hitFlash = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.hitFlash = false } }
  private func flashHurt() { sfx.play(.hurt); hurtFlash = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in self?.hurtFlash = false } }
  private func say(_ s: String) { notice = s; noticeUntil = now + 1.6 }
}
