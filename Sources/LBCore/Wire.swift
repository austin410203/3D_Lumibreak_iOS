import Foundation

public enum Msg: Codable {
  case hello(Player)
  case refused
  case match(Match)
  case claim(HitClaim)
  case use(Effect, UUID, [UUID])
  case fired(UUID, Weapon)
}

/// 封包：4 位元組長度（大端）＋ 1 位元組種類（0＝JSON，1＝ARKit 協作資料）＋內容。
public struct Framer {
  public static let limit = 8 << 20
  private var buf = Data()
  public init() {}
  public static func pack(kind: UInt8, _ body: Data) -> Data {
    let n = UInt32(body.count + 1)
    var d = Data([UInt8(n >> 24), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255), kind]); d.append(body); return d
  }
  /// 回傳 nil 代表資料不合法，應斷線。
  public mutating func feed(_ d: Data) -> [(kind: UInt8, body: Data)]? {
    buf.append(d); var out: [(kind: UInt8, body: Data)] = []
    while buf.count >= 4 {
      let n = buf.prefix(4).reduce(0) { $0 << 8 | Int($1) }
      guard n >= 1, n <= Framer.limit else { return nil }
      guard buf.count >= 4 + n else { break }
      let f = Data(buf.dropFirst(4).prefix(n)); buf = Data(buf.dropFirst(4 + n))
      out.append((f[0], Data(f.dropFirst())))
    }
    return out
  }
}
