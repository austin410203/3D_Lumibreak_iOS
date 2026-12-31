# 光襲現場 Lumibreak（暫名）
- 原生 SwiftUI＋ARKit＋RealityKit，iOS 17+，五語。設計與技術選擇見 `DESIGN.md`。
- `Sources/LBCore`：純規則（武器、對戰、命中判定、物件效果、YOLOX 解碼），不可 import ARKit／UIKit；測試在 `Sources/coretest`，`swift run coretest`。
- `App/`：`Arena.swift`（AR 場景）、`Detector.swift`（物件辨識）、`Net.swift`（區網連線）、`Game.swift`（流程）、`Views.swift`。
- 模擬器沒有 ARKit：AR 程式都包在 `#if !targetEnvironment(simulator)`，所以 CI 一定要「模擬器」和「真機」兩種都編譯。
- 辨識模型 `App/Model/YOLOX.mlpackage` 由 `tools/make_detector.py` 在 CI 產生（YOLOX，Apache-2.0）。不可改用 Ultralytics YOLO（AGPL）。
- 3D 模型：`blender -b --factory-startup -P blender/build.py -- drone|boss|blaster`，輸出到 `App/Assets3D/`；參考圖在 `art/raw/`（Gemini）。
- App Store Connect：App ID 6854686715、SKU lumibreak（2026-12-31 建立）。上傳：`python -I tools/gh.py dispatch testflight`。
- Windows 沒有 Swift：先跑 `python tools/syntax.py`，型別錯誤只能靠 CI。
