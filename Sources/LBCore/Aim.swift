import Foundation

/// 另一支手機在「我的」AR 世界裡的位置。
public struct Seen {
  public var id: UUID, friendly: Bool, position: V3, forward: V3
  public init(id: UUID, friendly: Bool, position: V3, forward: V3) {
    self.id = id; self.friendly = friendly; self.position = position; self.forward = forward
  }
}
/// 準星中心的人物像素。person == nil 代表這支手機不支援人物分割。
public struct Pixel {
  public var person: Bool?, depth: Float?
  public init(person: Bool?, depth: Float?) { self.person = person; self.depth = depth }
}
public enum Verdict: Equatable { case hit(UUID, Float), friendly, miss, notAligned }

public enum Aim {
  static let radius: Float = 0.30
  /// 分割在遠處不可靠，超過這個距離沒看到人也接受位置證據。
  static let farAway: Float = 7

  /// 射線與垂直身體軸的最近距離，以及沿射線的距離。
  public static func bodyGap(origin o: V3, dir: V3, _ s: Seen) -> (gap: Float, along: Float) {
    var f = V3(s.forward.x, 0, s.forward.z); f = len(f) > 0.1 ? norm(f) : V3(0, 0, 0)
    let axis = s.position - f * 0.35                       // 手機拿在身體前方約 35 公分
    let top = axis.y + 0.30, bottom = axis.y - 1.25
    var best = (gap: Float.infinity, along: Float(0))
    for i in 0...16 {
      let p = V3(axis.x, bottom + (top - bottom) * Float(i) / 16, axis.z)
      let along = dot(p - o, dir); if along <= 0.2 { continue }
      let gap = len(p - (o + dir * along))
      if gap < best.gap { best = (gap, along) }
    }
    return best
  }

  /// `unseen`：還沒對位的存活玩家（id、是否隊友）。`total`：場上玩家總數（含自己）。
  public static func resolve(origin: V3, dir d: V3, pixel: Pixel, weapon: Weapon, seen: [Seen],
                             unseen: [(id: UUID, friendly: Bool)], total: Int) -> Verdict {
    let dir = norm(d)
    var best: (s: Seen, gap: Float, along: Float)?
    for s in seen {
      let (gap, along) = bodyGap(origin: origin, dir: dir, s)
      let limit: Float
      switch pixel.person {
      case .some(true):
        if let z = pixel.depth, z > 0.1, abs(z - along) > max(1.2, along * 0.35) { continue }
        limit = radius * 2.2                               // 像素已證實有人，位置只用來認人
      case .some(false): limit = along > farAway ? radius : -1
      case .none: limit = radius
      }
      if limit > 0, gap < limit + weapon.spread, gap < (best?.gap ?? .infinity) { best = (s, gap, along) }
    }
    if let b = best { return b.s.friendly ? .friendly : .hit(b.s.id, b.along) }
    guard pixel.person == true, let u = unseen.first else { return .miss }
    // 只有兩個人時不可能認錯；其他情況先要求對位
    if total == 2, unseen.count == 1, !u.friendly { return .hit(u.id, pixel.depth ?? 2) }
    return .notAligned
  }
}
