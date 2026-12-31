import AVFoundation
import UIKit

/// 程式合成的短音效，沒有外部音檔。
@MainActor final class Sfx {
  enum Kind: CaseIterable { case pulse, lance, scatter, hit, hurt, pop, power, reload, down, empty }
  private let engine = AVAudioEngine()
  private var nodes: [AVAudioPlayerNode] = [], next = 0, bank: [Kind: AVAudioPCMBuffer] = [:]
  private let light = UIImpactFeedbackGenerator(style: .light), heavy = UIImpactFeedbackGenerator(style: .heavy)

  init() {
    try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
    let f = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    for _ in 0..<8 { let n = AVAudioPlayerNode(); engine.attach(n); engine.connect(n, to: engine.mainMixerNode, format: f); nodes.append(n) }
    for k in Kind.allCases { bank[k] = Sfx.make(k, f) }
    try? engine.start()
  }
  func play(_ k: Kind, volume: Float = 0.6) {
    if !engine.isRunning { try? engine.start() }
    guard engine.isRunning, let b = bank[k] else { return }
    let n = nodes[next]; next = (next + 1) % nodes.count
    n.stop(); n.volume = volume; n.scheduleBuffer(b); n.play()
    switch k { case .hurt, .down, .lance: heavy.impactOccurred(); case .pulse, .scatter, .hit, .pop: light.impactOccurred(); default: break }
  }
  /// 起始頻率、結束頻率、長度、雜訊比例
  private static func make(_ k: Kind, _ f: AVAudioFormat) -> AVAudioPCMBuffer? {
    let s: (Float, Float, Float, Float)
    switch k {
    case .pulse: s = (1500, 320, 0.13, 0.05); case .lance: s = (2400, 90, 0.5, 0.12); case .scatter: s = (700, 120, 0.24, 0.45)
    case .hit: s = (1900, 2500, 0.07, 0); case .hurt: s = (190, 70, 0.28, 0.4); case .pop: s = (520, 60, 0.42, 0.55)
    case .power: s = (440, 1320, 0.4, 0); case .reload: s = (260, 620, 0.2, 0.15); case .down: s = (620, 50, 0.9, 0.15); case .empty: s = (170, 150, 0.05, 0.2)
    }
    let n = Int(44100 * s.2); guard let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(n)), let o = b.floatChannelData?[0] else { return nil }
    b.frameLength = AVAudioFrameCount(n); var ph: Float = 0
    for i in 0..<n {
      let t = Float(i) / Float(n); ph += 2 * .pi * s.0 * pow(s.1 / s.0, t) / 44100
      let env = min(1, Float(i) / 90) * pow(1 - t, 2)
      o[i] = ((sin(ph) + 0.3 * sin(2 * ph)) * (1 - s.3) + Float.random(in: -1...1) * s.3) * env * 0.6
    }
    return b
  }
}
