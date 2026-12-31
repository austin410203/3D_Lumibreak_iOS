"""在 CI（macOS）產生 App/Model/YOLOX.mlpackage。YOLOX-tiny，Apache-2.0，COCO 80 類。
輸出 [1,3549,85]：未解碼的框＋已 sigmoid 的分數，解碼在 LBCore/Vision.swift。"""
import pathlib, numpy as np, torch, coremltools as ct
m = torch.hub.load('Megvii-BaseDetection/YOLOX:0.1.1rc0', 'yolox_tiny', pretrained=True, trust_repo=True, device='cpu').eval()
m.head.decode_in_inference = False
x = torch.rand(1, 3, 416, 416) * 255
with torch.no_grad(): t = torch.jit.trace(m, x); y = t(x).numpy()
assert y.shape == (1, 3549, 85), y.shape
c = ct.convert(t, inputs=[ct.ImageType(name='image', shape=(1, 3, 416, 416), color_layout=ct.colorlayout.BGR)],
               minimum_deployment_target=ct.target.iOS17, convert_to='mlprogram')
c.license = 'Apache-2.0 (Megvii YOLOX)'
out = pathlib.Path('App/Model'); out.mkdir(exist_ok=True); c.save(str(out / 'YOLOX.mlpackage'))
# 轉檔前後用同一張圖比對
from PIL import Image
a = np.random.default_rng(1).integers(0, 255, (416, 416, 3), np.uint8)
p = list(c.predict({'image': Image.fromarray(a)}).values())[0]
with torch.no_grad(): q = m(torch.from_numpy(a[:, :, ::-1].copy()).permute(2, 0, 1)[None].float()).numpy()
d = float(np.abs(p - q).max()); print('max diff', d); assert d < 0.5, d
