import Foundation

public typealias V3 = SIMD3<Float>
public func dot(_ a: V3, _ b: V3) -> Float { a.x * b.x + a.y * b.y + a.z * b.z }
public func len(_ a: V3) -> Float { dot(a, a).squareRoot() }
public func norm(_ a: V3) -> V3 { let l = len(a); return l > 1e-6 ? a / l : V3(0, 0, -1) }

public enum Weapon: String, Codable, CaseIterable {
  case pulse, lance, scatter
  public var damage: Int { switch self { case .pulse: return 40; case .lance: return 190; case .scatter: return 130 } }
  public var interval: Double { switch self { case .pulse: return 0.16; case .lance: return 1.1; case .scatter: return 0.7 } }
  public var magazine: Int { switch self { case .pulse: return 24; case .lance: return 5; case .scatter: return 8 } }
  public var reload: Double { switch self { case .pulse: return 1.4; case .lance: return 2.0; case .scatter: return 1.7 } }
  /// 額外命中半徑（公尺）
  public var spread: Float { self == .scatter ? 0.22 : 0 }
  public func damage(at distance: Float) -> Int {
    guard self == .scatter else { return damage }
    return Int(Float(damage) * max(0.25, min(1, 1.4 - distance * 0.16)))
  }
}

public enum Mode: String, Codable, CaseIterable { case ffa, teams }

public struct Player: Codable, Identifiable, Equatable {
  public var id: UUID
  public var name: String
  public var team: Int
  /// 這支手機的 ARSession 識別碼，用來對應 ARParticipantAnchor
  public var arID: UUID?
  public var hp = Match.maxHP
  public var shield = 0
  public var kills = 0
  public var deaths = 0
  public var respawnAt: Double?
  public var alive: Bool { respawnAt == nil }
  public init(id: UUID, name: String, team: Int = 0, arID: UUID? = nil) {
    self.id = id; self.name = name; self.team = team; self.arID = arID
  }
}

public struct HitClaim: Codable {
  public var shooter: UUID, target: UUID, weapon: Weapon, distance: Float
  public init(shooter: UUID, target: UUID, weapon: Weapon, distance: Float) {
    self.shooter = shooter; self.target = target; self.weapon = weapon; self.distance = distance
  }
}

/// 只在房主手機上執行；其他手機收到的是它的副本。
public struct Match: Codable {
  public static let maxHP = 500, maxShield = 200, maxPlayers = 6, goal = 10
  public static let length = 180.0, respawn = 5.0
  public enum Phase: String, Codable { case lobby, playing, ended }
  public var mode: Mode = .ffa
  public var phase: Phase = .lobby
  public var players: [Player] = []
  public var remaining = Match.length
  private var lastHit: [String: Double] = [:]
  private var boostUntil: [String: Double] = [:]
  private var lastTick: Double?
  private var usedAt: [String: Double] = [:]

  public init() {}
  public func player(_ id: UUID) -> Player? { players.first { $0.id == id } }

  public mutating func join(_ p: Player) -> Bool {
    if let i = players.firstIndex(where: { $0.id == p.id }) {
      players[i].arID = p.arID; players[i].name = p.name; return true
    }
    guard phase == .lobby, players.count < Match.maxPlayers else { return false }
    players.append(p); assignTeams(); return true
  }
  public mutating func leave(_ id: UUID) { players.removeAll { $0.id == id }; if phase == .lobby { assignTeams() } }
  public mutating func setMode(_ m: Mode) { guard phase == .lobby else { return }; mode = m; assignTeams() }
  private mutating func assignTeams() { for i in players.indices { players[i].team = mode == .teams ? i % 2 : i } }

  public mutating func start(now: Double) {
    phase = .playing; remaining = Match.length; lastTick = now; lastHit = [:]; boostUntil = [:]; usedAt = [:]
    for i in players.indices {
      players[i].hp = Match.maxHP; players[i].shield = 0; players[i].kills = 0; players[i].deaths = 0; players[i].respawnAt = nil
    }
  }

  @discardableResult
  public mutating func hit(_ c: HitClaim, now: Double) -> Bool {
    guard phase == .playing, c.shooter != c.target, c.distance.isFinite, c.distance >= 0,
          let s = players.firstIndex(where: { $0.id == c.shooter }), let t = players.firstIndex(where: { $0.id == c.target }),
          players[s].alive, players[t].alive, players[s].team != players[t].team else { return false }
    // 射速核對；留 35% 餘裕給網路抖動
    let rate = c.weapon.interval * (now < boostUntil[c.shooter.uuidString, default: 0] ? 0.5 : 1)
    guard now - lastHit[c.shooter.uuidString, default: -99] >= rate * 0.65 else { return false }
    lastHit[c.shooter.uuidString] = now
    damage(t, c.weapon.damage(at: c.distance), by: s, now: now)
    return true
  }

  private mutating func damage(_ t: Int, _ amount: Int, by s: Int, now: Double) {
    let absorbed = min(players[t].shield, amount)
    players[t].shield -= absorbed
    players[t].hp = max(0, players[t].hp - (amount - absorbed))
    if players[t].hp == 0 {
      players[t].deaths += 1; players[t].respawnAt = now + Match.respawn; players[s].kills += 1
      if score(players[s].team) >= Match.goal { phase = .ended }
    }
  }

  /// 打破真實物件得到的效果。入侵只影響自己的畫面，不改對戰狀態。
  public mutating func use(_ e: Effect, by id: UUID, targets: [UUID], now: Double) {
    guard phase == .playing, let i = players.firstIndex(where: { $0.id == id }), players[i].alive else { return }
    // 同一人兩次效果至少隔 1 秒，避免重送
    guard now - usedAt[id.uuidString, default: -99] >= 1 else { return }
    usedAt[id.uuidString] = now
    switch e {
    case .heal: players[i].hp = min(Match.maxHP, players[i].hp + 120)
    case .shield: players[i].shield = min(Match.maxShield, players[i].shield + 100)
    case .boost: boostUntil[id.uuidString] = now + 6
    case .hack: break
    case .blast:
      for t in Set(targets) {
        if let k = players.firstIndex(where: { $0.id == t }), k != i, players[k].alive, players[k].team != players[i].team {
          damage(k, 110, by: i, now: now)
        }
      }
    }
  }

  public mutating func tick(now: Double) {
    guard phase == .playing else { return }
    remaining = max(0, remaining - max(0, now - (lastTick ?? now))); lastTick = now
    for i in players.indices {
      if let r = players[i].respawnAt, now >= r { players[i].respawnAt = nil; players[i].hp = Match.maxHP; players[i].shield = 0 }
    }
    if remaining == 0 || Set(players.map(\.team)).count < 2 { phase = .ended }
  }
  public func score(_ team: Int) -> Int { players.filter { $0.team == team }.reduce(0) { $0 + $1.kills } }
  public var ranking: [Player] { players.sorted { ($0.kills, -$0.deaths) > ($1.kills, -$1.deaths) } }
}

public enum Effect: String, Codable, CaseIterable {
  case heal, hack, shield, blast, boost
  /// COCO 類別 → 效果。人、動物、車輛、刀具刻意不列。
  public static func of(_ label: String) -> Effect? { table[label] }
  static let table: [String: Effect] = {
    var t: [String: Effect] = [:]
    for l in ["cup", "bowl", "wine glass", "banana", "apple", "orange", "sandwich", "broccoli", "carrot", "pizza", "donut", "cake"] { t[l] = .heal }
    for l in ["laptop", "tv", "cell phone", "keyboard", "mouse", "remote"] { t[l] = .hack }
    for l in ["chair", "couch", "bed", "dining table", "refrigerator"] { t[l] = .shield }
    for l in ["bottle", "backpack", "handbag", "suitcase", "sports ball"] { t[l] = .blast }
    for l in ["clock", "book", "potted plant", "vase", "umbrella", "teddy bear", "microwave"] { t[l] = .boost }
    return t
  }()
}

/// 單人模式的一波。
public struct Wave {
  public let drones: Int, hp: Int, boss: Bool, fireEvery: Double, damage: Int
  public init(_ n: Int) {
    boss = n % 5 == 0
    drones = boss ? 1 : min(2 + n, 8)
    hp = boss ? 900 + n * 80 : 80 + n * 12
    fireEvery = max(1.2, 3.2 - Double(n) * 0.12)
    damage = min(80, 22 + n * 3)
  }
}
