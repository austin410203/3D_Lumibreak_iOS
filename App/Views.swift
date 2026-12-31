import RealityKit
import SwiftUI
import LBCore

struct ArenaView: UIViewRepresentable {
  let arena: Arena
  func makeUIView(context: Context) -> ARView { arena.view }
  func updateUIView(_ v: ARView, context: Context) {}
}
private let ink = Color(red: 0.03, green: 0.05, blue: 0.10), neon = Color(red: 0.25, green: 0.92, blue: 1)

struct Root: View {
  @ObservedObject var g: Game
  var body: some View {
    ZStack {
      ink.ignoresSafeArea()
      if g.screen == .play || g.screen == .lobby || g.screen == .result { ArenaView(arena: g.arena).ignoresSafeArea() }
      switch g.screen {
      case .home: Home(g: g)
      case .safety: Safety(g: g)
      case .lobby: Lobby(g: g)
      case .play: Hud(g: g)
      case .result: Result(g: g)
      }
    }
    .preferredColorScheme(.dark).statusBarHidden(g.screen == .play)
  }
}

struct Big: ButtonStyle {
  var fill = neon
  @Environment(\.isEnabled) private var on
  func makeBody(configuration c: Configuration) -> some View {
    c.label.font(.headline).multilineTextAlignment(.center).foregroundStyle(ink).frame(maxWidth: .infinity, minHeight: 54).padding(.horizontal, 12)
      .background(fill.opacity(on ? (c.isPressed ? 0.6 : 1) : 0.3), in: RoundedRectangle(cornerRadius: 14))
  }
}

struct Home: View {
  @ObservedObject var g: Game
  @State private var code = ""
  var body: some View {
    ScrollView {
      VStack(spacing: 18) {
        Image(systemName: "scope").font(.system(size: 74, weight: .thin)).foregroundStyle(neon).padding(.top, 50)
        Text(L("title")).font(.system(size: 44, weight: .black)).minimumScaleFactor(0.6).lineLimit(1)
        Text(L("tag")).foregroundStyle(.secondary)
        if !g.status.isEmpty { Text(g.status).font(.callout).foregroundStyle(.orange).multilineTextAlignment(.center) }
        Button(L("solo")) { g.withSafety(g.startSolo) }.buttonStyle(Big())
        if g.best > 0 { Text("\(L("best")) \(g.best)").font(.callout.monospacedDigit()).foregroundStyle(.secondary) }
        Divider().padding(.vertical, 6)
        HStack { Text(L("name")); TextField(L("name"), text: $g.name).textFieldStyle(.roundedBorder).autocorrectionDisabled() }
        Button(L("host")) { g.withSafety(g.host) }.buttonStyle(Big(fill: .orange))
        HStack {
          TextField(L("code"), text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled().textFieldStyle(.roundedBorder).font(.title3.monospaced())
            .onChange(of: code) { _, v in let c = String(v.uppercased().filter(\.isLetter).prefix(4)); if c != v { code = c } }
          Button(L("join")) { let c = code; g.withSafety { g.join(c) } }.buttonStyle(Big(fill: .orange)).disabled(code.count != 4).frame(width: 130)
        }
      }.padding(24).frame(maxWidth: 520).frame(maxWidth: .infinity)
    }
  }
}

struct Safety: View {
  @ObservedObject var g: Game
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        Label(L("safeT"), systemImage: "exclamationmark.triangle.fill").font(.title.bold()).foregroundStyle(.yellow)
        Text(L("safe")).lineSpacing(7)
        Button(L("ok")) { g.acceptSafety() }.buttonStyle(Big())
        Button(L("back")) { g.screen = .home }.frame(maxWidth: .infinity, minHeight: 44)
      }.padding(24).padding(.top, 40).frame(maxWidth: 560).frame(maxWidth: .infinity)
    }
  }
}

struct Lobby: View {
  @ObservedObject var g: Game
  var body: some View {
    VStack(spacing: 14) {
      Text(g.code).font(.system(size: 52, weight: .black, design: .monospaced)).foregroundStyle(neon)
      if !g.status.isEmpty { Text(g.status).multilineTextAlignment(.center).foregroundStyle(.orange) }
      Spacer()
      VStack(alignment: .leading, spacing: 10) {
        ForEach(g.match.players) { p in
          HStack {
            Circle().fill(Color(g.color(p.id))).frame(width: 12); Text(p.name); Spacer()
            if p.id != g.me { Image(systemName: p.arID.map { g.arena.remote[$0] != nil } ?? false ? "checkmark.circle.fill" : "viewfinder").foregroundStyle(neon) }
          }
        }
        if g.match.players.count > 1 { Text("\(L("aligned")) \(g.aligned)/\(g.match.players.count - 1)").font(.callout.monospacedDigit()).foregroundStyle(neon) }
        Text(L("alignhelp")).font(.footnote).foregroundStyle(.secondary)
        if g.isHost {
          Picker("", selection: Binding(get: { g.match.mode }, set: { g.setMode($0) })) { ForEach(Mode.allCases, id: \.self) { Text(L($0.rawValue)).tag($0) } }.pickerStyle(.segmented)
          Button(L("start")) { g.startMatch() }.buttonStyle(Big()).disabled(g.match.players.count < 2)
        } else { Text(L("wait")).frame(maxWidth: .infinity) }
        Button(L("back")) { g.quit() }.frame(maxWidth: .infinity, minHeight: 44)
      }.padding(16).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18)).frame(maxWidth: 520)
    }.padding()
  }
}

struct Hud: View {
  @ObservedObject var g: Game
  private var hp: Int { g.solo ? g.hp : g.mine?.hp ?? 0 }
  private var sh: Int { g.solo ? g.shield : g.mine?.shield ?? 0 }
  var body: some View {
    GeometryReader { geo in
      // 準星必須在 AR 畫面的正中央（與安全區無關）
      ZStack {
        Rectangle().strokeBorder(.red.opacity(g.hurtFlash ? 0.8 : 0), lineWidth: 26)
        cross.position(x: geo.size.width / 2, y: geo.size.height / 2)
      }.allowsHitTesting(false)
    }.ignoresSafeArea()
    VStack {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          bar(hp, Match.maxHP, hp < 150 ? .red : .green); if sh > 0 { bar(sh, Match.maxShield, .cyan) }
          Text("\(hp)").font(.title2.bold().monospacedDigit())
        }.frame(width: 150)
        Spacer()
        if g.solo { VStack(alignment: .trailing) { Text("\(g.score)").font(.title2.bold().monospacedDigit()); Text("\(L("wave")) \(g.wave)").font(.caption) } }
        else {
          VStack(alignment: .trailing) {
            Text(String(format: "%d:%02d", Int(g.match.remaining) / 60, Int(g.match.remaining) % 60)).font(.title2.bold().monospacedDigit())
            ForEach(g.match.ranking.prefix(4)) { p in Text("\(p.name) \(p.kills)").font(.caption.monospacedDigit()).foregroundStyle(Color(g.color(p.id))) }
          }
        }
        Button { g.quit() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
      }.shadow(color: .black, radius: 3)
      if !g.tracking { pill(L("scan")) }
      if !g.notice.isEmpty { pill(g.notice) }
      if !g.solo, !g.alive { pill(L("respawn")) }
      Spacer()
      HStack(alignment: .bottom) {
        VStack(alignment: .leading, spacing: 8) {
          ForEach(Weapon.allCases, id: \.self) { w in
            Button { g.select(w) } label: { Text(L(w.rawValue)).font(.callout.bold()).frame(width: 96, height: 44).background(g.weapon == w ? neon.opacity(0.85) : .black.opacity(0.5), in: Capsule()).foregroundStyle(g.weapon == w ? ink : .white) }
          }
        }
        Spacer()
        Button { g.reload() } label: {
          VStack { Text(g.reloading ? "…" : "\(g.ammo)").font(.title.bold().monospacedDigit()); Image(systemName: "arrow.clockwise") }.frame(width: 64, height: 64).background(.black.opacity(0.5), in: Circle())
        }
        Text(L("fire")).font(.headline).minimumScaleFactor(0.6).lineLimit(1).padding(8).foregroundStyle(ink).frame(width: 108, height: 108)
          .background(g.firing ? .white : neon, in: Circle())
          .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !g.firing { g.firing = true } }.onEnded { _ in g.firing = false })
          .accessibilityAddTraits(.isButton)
      }.foregroundStyle(.white)
    }.padding()
  }
  private var cross: some View {
    ZStack {
      Circle().stroke(g.hitFlash ? .red : .white, lineWidth: 2).frame(width: 34); Circle().fill(g.hitFlash ? .red : neon).frame(width: 5)
      if let a = g.aimed {
        Label(L(a.effect.rawValue), systemImage: a.effect.icon).font(.caption.bold()).padding(6).background(Color(a.effect.color).opacity(0.85), in: Capsule()).foregroundStyle(.black).fixedSize().offset(y: 40)
      }
    }
  }
  private func bar(_ v: Int, _ m: Int, _ c: Color) -> some View {
    ZStack(alignment: .leading) { Capsule().fill(.black.opacity(0.5)); Capsule().fill(c).frame(width: 150 * CGFloat(v) / CGFloat(m)) }.frame(width: 150, height: 10)
  }
  private func pill(_ s: String) -> some View { Text(s).font(.headline).multilineTextAlignment(.center).padding(.horizontal, 16).padding(.vertical, 8).background(.black.opacity(0.6), in: Capsule()) }
}

struct Result: View {
  @ObservedObject var g: Game
  var body: some View {
    VStack(spacing: 14) {
      Text(L("over")).font(.largeTitle.bold())
      if g.solo { Text("\(L("score")) \(g.score)").font(.title.monospacedDigit()).foregroundStyle(neon); Text("\(L("best")) \(g.best)").foregroundStyle(.secondary) }
      else { ForEach(g.match.ranking) { p in HStack { Text(p.name).foregroundStyle(Color(g.color(p.id))); Spacer(); Text("\(p.kills) / \(p.deaths)").monospacedDigit() } } }
      if g.solo || g.isHost { Button(L("again")) { g.rematch() }.buttonStyle(Big()) } else { Text(L("wait")) }
      Button(L("home")) { g.quit() }.frame(minHeight: 44)
    }.padding(24).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22)).padding(24).frame(maxWidth: 520)
  }
}
