import Foundation

public struct Box: Equatable {
  public var label: String, score: Float
  /// 直式影像的正規化座標，原點左上
  public var x: Float, y: Float, w: Float, h: Float
  public init(label: String, score: Float, x: Float, y: Float, w: Float, h: Float) {
    self.label = label; self.score = score; self.x = x; self.y = y; self.w = w; self.h = h
  }
  public func iou(_ b: Box) -> Float {
    let iw = max(0, min(x + w, b.x + b.w) - max(x, b.x)), ih = max(0, min(y + h, b.y + b.h) - max(y, b.y))
    let i = iw * ih; return i / max(1e-6, w * h + b.w * b.h - i)
  }
}

public enum YOLOX {
  public static let labels = ["person","bicycle","car","motorcycle","airplane","bus","train","truck","boat","traffic light","fire hydrant","stop sign","parking meter","bench","bird","cat","dog","horse","sheep","cow","elephant","bear","zebra","giraffe","backpack","umbrella","handbag","tie","suitcase","frisbee","skis","snowboard","sports ball","kite","baseball bat","baseball glove","skateboard","surfboard","tennis racket","bottle","wine glass","cup","fork","knife","spoon","bowl","banana","apple","sandwich","orange","broccoli","carrot","hot dog","pizza","donut","cake","chair","couch","potted plant","bed","dining table","toilet","tv","laptop","mouse","remote","keyboard","cell phone","microwave","oven","toaster","sink","refrigerator","book","clock","vase","scissors","teddy bear","hair drier","toothbrush"]

  /// 原始輸出 [N × 85]（未解碼的 dx,dy,dw,dh，已過 sigmoid 的 obj 與類別）→ 影像正規化方框。
  /// 影像是置中縮放進 size×size（Vision 的 scaleFit）。
  public static func decode(_ v: [Float], size: Int, imageW: Float, imageH: Float, threshold: Float = 0.4) -> [Box] {
    let strides = [8, 16, 32], S = Float(size)
    guard v.count == strides.reduce(0, { $0 + (size / $1) * (size / $1) }) * 85, imageW > 0, imageH > 0 else { return [] }
    let k = min(S / imageW, S / imageH), padX = (S - imageW * k) / 2, padY = (S - imageH * k) / 2
    var out: [Box] = [], o = 0
    for s in strides {
      let g = size / s
      for gy in 0..<g { for gx in 0..<g {
        defer { o += 85 }
        let obj = v[o + 4]; if obj < threshold { continue }
        var c = 0, p: Float = 0
        for j in 0..<80 where v[o + 5 + j] > p { p = v[o + 5 + j]; c = j }
        let score = obj * p; if score < threshold { continue }
        let f = Float(s), cx = (v[o] + Float(gx)) * f, cy = (v[o + 1] + Float(gy)) * f
        let w = exp(min(v[o + 2], 8)) * f, h = exp(min(v[o + 3], 8)) * f
        out.append(Box(label: labels[c], score: score, x: (cx - w / 2 - padX) / k / imageW, y: (cy - h / 2 - padY) / k / imageH,
                       w: w / k / imageW, h: h / k / imageH))
      } }
    }
    out.sort { $0.score > $1.score }
    var keep: [Box] = []
    for b in out where !keep.contains(where: { $0.label == b.label && $0.iou(b) > 0.45 }) { keep.append(b); if keep.count == 20 { break } }
    return keep
  }
}

/// 把一格一格的辨識結果累積成房間裡固定的物件。
public struct RoomObjects {
  public struct Item: Identifiable, Equatable {
    public let id: Int
    public var label: String, effect: Effect, position: V3, sightings = 1, hp = RoomObjects.hp, readyAt = 0.0, lastSeen: Double
    public var confirmed: Bool { sightings >= 3 }
  }
  public static let hp = 160, cooldown = 45.0
  public private(set) var items: [Item] = []
  private var next = 1
  public init() {}

  public mutating func see(_ label: String, at p: V3, now: Double) {
    guard let e = Effect.of(label) else { return }
    // 同效果 0.45 公尺內視為同一個，避免 cup／bowl 來回跳
    if let i = items.indices.filter({ items[$0].effect == e && len(items[$0].position - p) < 0.45 })
      .min(by: { len(items[$0].position - p) < len(items[$1].position - p) }) {
      items[i].position += (p - items[i].position) * 0.25
      items[i].sightings += 1; items[i].lastSeen = now
    } else {
      items.append(Item(id: next, label: label, effect: e, position: p, lastSeen: now)); next += 1
    }
    items.removeAll { !$0.confirmed && now - $0.lastSeen > 3 }
    if items.count > 24, let old = items.indices.min(by: { items[$0].lastSeen < items[$1].lastSeen }) { items.remove(at: old) }
  }
  /// 準星最靠近、可以打的物件。
  public func target(origin: V3, dir d: V3, now: Double) -> Item? {
    let dir = norm(d)
    return items.filter { $0.confirmed && now >= $0.readyAt }.compactMap { it -> (Item, Float)? in
      let along = dot(it.position - origin, dir); guard along > 0.2, along < 8 else { return nil }
      let gap = len(it.position - (origin + dir * along))
      return gap < 0.16 + along * 0.035 ? (it, gap) : nil
    }.min { $0.1 < $1.1 }?.0
  }
  /// 回傳效果＝被打破了
  public mutating func damage(_ id: Int, _ n: Int, now: Double) -> Effect? {
    guard let i = items.firstIndex(where: { $0.id == id }), now >= items[i].readyAt else { return nil }
    items[i].hp -= n; guard items[i].hp <= 0 else { return nil }
    items[i].hp = RoomObjects.hp; items[i].readyAt = now + RoomObjects.cooldown
    return items[i].effect
  }
}
