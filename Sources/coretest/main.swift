import Foundation
import LBCore
var bad = 0
func ok(_ c: Bool, _ n: String) { print(c ? "ok   \(n)" : "FAIL \(n)"); if !c { bad += 1 } }
let a = UUID(), b = UUID(), c = UUID(), z = V3(0, 0, 0), fwd = V3(0, 0, -1)
func foe(_ id: UUID, _ x: Float, _ d: Float, friendly: Bool = false) -> Seen { Seen(id: id, friendly: friendly, position: V3(x, 0, -d), forward: V3(0, 0, 1)) }
func shot(_ px: Bool?, _ depth: Float?, _ seen: [Seen], unseen: [(id: UUID, friendly: Bool)] = [], total: Int = 3) -> Verdict {
  Aim.resolve(origin: z, dir: fwd, pixel: Pixel(person: px, depth: depth), weapon: .pulse, seen: seen, unseen: unseen, total: total)
}
func isHit(_ v: Verdict, _ id: UUID) -> Bool { if case .hit(let i, _) = v { return i == id }; return false }

ok(isHit(shot(true, 3.3, [foe(b, 0.1, 3)]), b), "aligned person is hit")
ok(shot(false, nil, [foe(b, 0, 3)]) == .miss, "behind cover is a miss")
ok(shot(true, 3, [foe(b, 2, 3)]) == .miss, "bystander is never a hit")
ok(shot(true, 1.2, [foe(b, 0, 6)]) == .miss, "bystander in front of player")
ok(isHit(shot(true, 3, [foe(b, 0.5, 3), foe(c, 0.1, 3)]), c), "nearest identity wins")
ok(shot(true, 3, [foe(b, 0.1, 3, friendly: true)]) == .friendly, "teammate")
ok(isHit(shot(true, 2, [], unseen: [(b, false)], total: 2), b), "duel works before alignment")
ok(shot(true, 2, [], unseen: [(b, false), (c, false)]) == .notAligned, "three players need alignment")
ok(isHit(shot(nil, nil, [foe(b, 0.1, 3)]), b), "no segmentation uses position")
ok(shot(nil, nil, [foe(b, 0, -3)]) == .miss, "behind me")

var m = Match(); _ = m.join(Player(id: a, name: "A")); _ = m.join(Player(id: b, name: "B"))
m.start(now: 0)
let lance = HitClaim(shooter: a, target: b, weapon: .lance, distance: 3)
ok(m.hit(lance, now: 1) && m.player(b)!.hp == 310, "damage")
ok(!m.hit(lance, now: 1.1), "fire rate enforced")
_ = m.hit(lance, now: 3); _ = m.hit(lance, now: 5)
ok(!m.player(b)!.alive && m.player(a)!.kills == 1, "knockout")
ok(!m.hit(lance, now: 7), "cannot hit downed player")
m.tick(now: 10.1); ok(m.player(b)!.alive && m.player(b)!.hp == 500, "respawn")
m.use(.shield, by: b, targets: [], now: 11); _ = m.hit(lance, now: 12)
ok(m.player(b)!.hp == 410 && m.player(b)!.shield == 0, "shield absorbs")
m.use(.blast, by: a, targets: [b, b], now: 13); ok(m.player(b)!.hp == 300, "blast counts once")
m.tick(now: 400); ok(m.phase == .ended, "time up")
var t = Match(); t.setMode(.teams); for i in 0..<7 { ok(t.join(Player(id: UUID(), name: "\(i)")) == (i < 6), "join \(i)") }
ok(t.players.filter { $0.team == 0 }.count == 3, "3v3"); t.start(now: 0)
ok(!t.hit(HitClaim(shooter: t.players[0].id, target: t.players[2].id, weapon: .pulse, distance: 1), now: 1), "no friendly fire")

// YOLOX：在 stride 16 的 (13,13) 放一張椅子，直式 1080×1920 影像
var raw = [Float](repeating: 0, count: 3549 * 85); let cell = (52 * 52 + 13 * 26 + 13) * 85
raw[cell + 2] = log(4); raw[cell + 3] = log(4); raw[cell + 4] = 0.95; raw[cell + 5 + 56] = 0.9
raw[cell + 85] = -1; for j in 2..<85 { raw[cell + 85 + j] = raw[cell + j] }   // 鄰格重複偵測，要被 NMS 去掉
let boxes = YOLOX.decode(raw, size: 416, imageW: 1080, imageH: 1920)
ok(boxes.count == 1 && boxes[0].label == "chair", "decode + nms")
if let q = boxes.first { ok(abs(q.x + q.w / 2 - 0.5) < 0.01 && abs(q.y + q.h / 2 - 0.5) < 0.01 && abs(q.w * 1080 - q.h * 1920) < 1, "letterbox undone") }
ok(Effect.of("person") == nil && Effect.of("dog") == nil && Effect.of("knife") == nil, "never people, pets, knives")
ok(YOLOX.labels.count == 80 && Set(YOLOX.labels).isSuperset(of: ["cup", "laptop", "dining table"]), "labels")

var r = RoomObjects(); for i in 0..<3 { r.see("cup", at: V3(0.02 * Float(i), 0, -2), now: Double(i)) }
ok(r.items.count == 1 && r.items[0].confirmed, "object confirmed")
let it = r.target(origin: z, dir: fwd, now: 3)!
ok(r.damage(it.id, 100, now: 3) == nil && r.damage(it.id, 100, now: 3) == .heal, "object breaks")
ok(r.target(origin: z, dir: fwd, now: 10) == nil && r.target(origin: z, dir: fwd, now: 50) != nil, "object recharges")

let body = try! JSONEncoder().encode(Msg.match(m)), pk = Framer.pack(kind: 0, body) + Framer.pack(kind: 1, Data([7]))
var fr = Framer(), got: [(kind: UInt8, body: Data)] = []
for i in stride(from: 0, to: pk.count, by: 100) { got += fr.feed(Data(pk[i..<min(pk.count, i + 100)]))! }
ok(got.count == 2 && got[0].body == body && got[1].body == Data([7]), "framing across chunks")
if case .match(let q) = try! JSONDecoder().decode(Msg.self, from: got[0].body) { ok(q.players == m.players, "match round-trip") } else { ok(false, "match round-trip") }
var evil = Framer(); ok(evil.feed(Data([255, 255, 255, 255, 0])) == nil, "oversized frame rejected")
print(bad == 0 ? "ALL OK" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
