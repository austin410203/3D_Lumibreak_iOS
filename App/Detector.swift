import CoreML
import CoreVideo
import Foundation
import ImageIO
import Vision
import LBCore

/// 相機影像 → 物件方框（直式影像正規化座標）。只在手機上跑，不存影像。
final class Detector {
  private let queue = DispatchQueue(label: "detector", qos: .userInitiated)
  private let model: VNCoreMLModel?
  private var busy = false            // 只在主執行緒讀寫
  var usesModel: Bool { model != nil }

  init() {
    if let u = Bundle.main.url(forResource: "YOLOX", withExtension: "mlmodelc"),
       let m = try? MLModel(contentsOf: u, configuration: MLModelConfiguration()) { model = try? VNCoreMLModel(for: m) } else { model = nil }
  }

  /// 主執行緒呼叫；忙碌時直接略過這一格。
  func run(_ px: CVPixelBuffer, done: @escaping ([Box]) -> Void) {
    guard !busy else { return }; busy = true
    let W = Float(CVPixelBufferGetHeight(px)), H = Float(CVPixelBufferGetWidth(px))   // 轉成直式後的寬高
    queue.async { [model] in
      let h = VNImageRequestHandler(cvPixelBuffer: px, orientation: .right, options: [:])
      let boxes = model.map { Detector.yolox(h, $0, W, H) } ?? Detector.classify(h)
      DispatchQueue.main.async { self.busy = false; done(boxes) }
    }
  }

  private static func yolox(_ h: VNImageRequestHandler, _ m: VNCoreMLModel, _ W: Float, _ H: Float) -> [Box] {
    let r = VNCoreMLRequest(model: m); r.imageCropAndScaleOption = .scaleFit
    try? h.perform([r])
    guard let a = (r.results as? [VNCoreMLFeatureValueObservation])?.first?.featureValue.multiArrayValue else { return [] }
    return YOLOX.decode(MLShapedArray<Float>(converting: a).scalars, size: 416, imageW: W, imageH: H)
  }

  /// 沒有模型檔時的備案：系統分類器只看準星那一塊。
  private static func classify(_ h: VNImageRequestHandler) -> [Box] {
    let r = VNClassifyImageRequest(); r.regionOfInterest = CGRect(x: 0.25, y: 0.36, width: 0.5, height: 0.28)
    try? h.perform([r])
    let map = ["mug": "cup", "cup": "cup", "drinking_glass": "cup", "laptop": "laptop", "computer_monitor": "tv", "television": "tv",
               "computer_keyboard": "keyboard", "phone": "cell phone", "chair": "chair", "sofa": "couch", "bed": "bed", "table": "dining table",
               "bottle": "bottle", "backpack": "backpack", "luggage": "suitcase", "ball": "sports ball", "clock": "clock", "book": "book",
               "houseplant": "potted plant", "vase": "vase"]
    for o in (r.results ?? []).prefix(12) where o.confidence > 0.3 {
      if let l = map[o.identifier] { return [Box(label: l, score: o.confidence, x: 0.3, y: 0.4, w: 0.4, h: 0.2)] }
    }
    return []
  }
}
