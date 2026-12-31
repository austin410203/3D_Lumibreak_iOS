import Foundation
import Network
import LBCore

/// 區網／點對點連線。房主是星狀中心，並把 ARKit 協作資料轉給其他人。
@MainActor final class Net {
  final class Peer {
    let c: NWConnection; var framer = Framer(); var id: UUID?
    init(_ c: NWConnection) { self.c = c }
  }
  private static let service = "_lumibreak._tcp"
  private var listener: NWListener?, browser: NWBrowser?
  private(set) var peers: [Peer] = []
  private(set) var hosting = false
  var onMsg: (Msg, Peer) -> Void = { _, _ in }
  var onCollab: (Data) -> Void = { _ in }
  var onReady: () -> Void = {}
  var onLost: (UUID?) -> Void = { _ in }
  var onFail: () -> Void = {}

  private var params: NWParameters {
    let tcp = NWProtocolTCP.Options(); tcp.noDelay = true; tcp.enableKeepalive = true; tcp.keepaliveIdle = 5
    let p = NWParameters(tls: nil, tcp: tcp); p.includePeerToPeer = true; return p
  }

  func host(code: String) {
    stop(); hosting = true
    guard let l = try? NWListener(using: params) else { onFail(); return }
    l.service = NWListener.Service(name: code, type: Net.service)
    l.newConnectionHandler = { [weak self] c in
      MainActor.assumeIsolated {
        guard let self, self.peers.count < Match.maxPlayers + 2 else { c.cancel(); return }
        self.open(c)
      }
    }
    l.stateUpdateHandler = { [weak self] s in MainActor.assumeIsolated { if case .failed = s { self?.onFail() } } }
    listener = l; l.start(queue: .main)
  }

  func join(code: String) {
    stop()
    let b = NWBrowser(for: .bonjour(type: Net.service, domain: nil), using: params)
    b.browseResultsChangedHandler = { [weak self] found, _ in
      MainActor.assumeIsolated {
        guard let self, self.peers.isEmpty else { return }
        // Bonjour 撞名時系統會加「 (2)」，所以用開頭比對
        for r in found { if case .service(let n, _, _, _) = r.endpoint, n.hasPrefix(code) {
          self.browser?.cancel(); self.browser = nil; self.open(NWConnection(to: r.endpoint, using: self.params)); return
        } }
      }
    }
    b.stateUpdateHandler = { [weak self] s in MainActor.assumeIsolated { if case .failed = s { self?.onFail() } } }
    browser = b; b.start(queue: .main)
  }

  func stop() {
    listener?.cancel(); browser?.cancel(); listener = nil; browser = nil; hosting = false
    let old = peers; peers = []; old.forEach { $0.c.cancel() }
  }

  private func open(_ c: NWConnection) {
    let p = Peer(c); peers.append(p)
    c.stateUpdateHandler = { [weak self, weak p] s in
      MainActor.assumeIsolated {
        guard let self, let p else { return }
        switch s {
        case .ready: self.onReady()
        case .failed, .cancelled: self.drop(p)
        default: break
        }
      }
    }
    c.start(queue: .main); read(p)
  }
  func drop(_ p: Peer) {
    guard let i = peers.firstIndex(where: { $0 === p }) else { return }
    peers.remove(at: i); p.c.cancel(); onLost(p.id)
  }

  private func read(_ p: Peer) {
    p.c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self, weak p] d, _, end, err in
      MainActor.assumeIsolated {
        guard let self, let p, self.peers.contains(where: { $0 === p }) else { return }
        if let d {
          guard let frames = p.framer.feed(d) else { self.drop(p); return }
          for f in frames {
            if f.kind == 1 {
              // 沒加入成功的連線不能送協作資料
              guard !self.hosting || p.id != nil else { continue }
              self.onCollab(f.body); if self.hosting { self.write(1, f.body, except: p) }
            } else if let m = try? JSONDecoder().decode(Msg.self, from: f.body) { self.onMsg(m, p) }
          }
        }
        if end || err != nil { self.drop(p) } else { self.read(p) }
      }
    }
  }
  private func write(_ kind: UInt8, _ body: Data, except: Peer? = nil, only: Peer? = nil) {
    let d = Framer.pack(kind: kind, body)
    for p in peers where p !== except && (only == nil || p === only) && (!hosting || p.id != nil || only != nil) {
      p.c.send(content: d, completion: .contentProcessed { _ in })
    }
  }
  func send(_ m: Msg, to: Peer? = nil, except: Peer? = nil) { if let d = try? JSONEncoder().encode(m) { write(0, d, except: except, only: to) } }
  func sendCollab(_ d: Data) { write(1, d) }
}
