"""Draw one rolling-band frame on the lit still, modelled on Gemini's band."""
import cv2, numpy as np, sys
img = cv2.imread(sys.argv[1]).astype(np.float32)
g = cv2.cvtColor(img.astype(np.uint8), cv2.COLOR_BGR2GRAY)
roi = (slice(850, 1300), slice(1650, 2200))
m = np.zeros(g.shape, np.uint8); m[roi] = (g[roi] > 215) * 255
m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((15, 15), np.uint8))
n, lab, st, _ = cv2.connectedComponentsWithStats(m)
j = 1 + np.argmax(st[1:, 4]); x, y, w, h, a = st[j]
screen = cv2.GaussianBlur((lab == j).astype(np.float32), (5, 5), 0)[..., None]

H, W = g.shape
ys = np.arange(H, dtype=np.float32)[:, None]
xs = np.arange(W, dtype=np.float32)[None, :]
bh = 0.24 * h; yc = y + 0.42 * h

def band(soft, height):
    d = np.abs(ys - yc) / (height / 2)
    p = np.clip((1 - d) / soft, 0, 1)
    return p * p * (3 - 2 * p)

# on the glass: a grey band with fine dotted static, fairly crisp edges
p = band(0.40, bh)[..., None]
rng = np.random.default_rng(3)
noise = cv2.GaussianBlur(rng.normal(0, 1, g.shape).astype(np.float32), (3, 3), 0.8)
noise = (noise / noise.std() * 17)[..., None]
glass = img * (1 - 0.13 * p) + noise * p

# on the bezel: the glow from the screen is dimmer at the band's height
dx = np.maximum(0, np.maximum(x - xs, xs - (x + w))) / (0.10 * w)   # 0 at the glass edge
near = np.clip(1 - dx, 0, 1) * ((ys > y - 0.15 * h) & (ys < y + 1.15 * h))
pb = (band(0.6, bh * 1.6) * near)[..., None]
bezel = img * (1 - 0.3 * pb)

out = bezel * (1 - screen) + glass * screen
cv2.imwrite(sys.argv[2], np.clip(out, 0, 255).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 95])
