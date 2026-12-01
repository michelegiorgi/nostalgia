"""Add Kling's own rolling band to frames 19-30 of the v2 video.

The camera is still in these frames, so the band is lifted from frames where
Kling drew it (as a brightness ratio against a band-free frame) and moved up.
"""
import cv2, numpy as np, sys

src, out = sys.argv[1], sys.argv[2]
rd = lambda i: cv2.imread(f"{src}/f{i:03d}.png").astype(np.float32)
CLEAN = 61                      # band-free frame, same camera position
X0, X1 = 881, 881 + 155         # screen box columns
GLASS_TOP, GLASS_BOT = 478, 592
START_C, SPEED = 522.0, 5.2     # band centre in frame 49, pixels per frame upward
DARKER = 1.5                    # the early band is a little darker

clean = rd(CLEAN)
g = cv2.cvtColor(clean.astype(np.uint8), cv2.COLOR_BGR2GRAY)
glass = np.zeros(g.shape, np.uint8)
glass[GLASS_TOP - 6:GLASS_BOT + 6, X0 - 10:X1 + 10] = (g[GLASS_TOP - 6:GLASS_BOT + 6, X0 - 10:X1 + 10] > 200) * 255
glass = cv2.morphologyEx(glass, cv2.MORPH_CLOSE, np.ones((9, 9), np.uint8))
# the band also dims the bezel beside the glass: widen the area sideways only
area = cv2.dilate(glass, np.ones((1, 11), np.uint8)).astype(np.float32) / 255
area = np.maximum(area, np.roll(area, -1, axis=0))      # top edge one pixel higher
area = cv2.GaussianBlur(area, (5, 5), 0)[..., None]

def span(img):
    top = GLASS_TOP + 8
    p = cv2.cvtColor(img.astype(np.uint8), cv2.COLOR_BGR2GRAY)[top:GLASS_BOT - 8, X0 + 30:X1 - 30].mean(1)
    p = p / np.percentile(p, 90)
    rows = np.where(p < 0.95)[0]
    return top + rows.min(), top + rows.max()

# band textures: ratio maps from frames 45-53, where the band is fully on the glass
tex = []
for k in (45, 47, 49, 51, 53):
    f = rd(k)
    r = (f + 1) / (clean + 1)
    r /= np.median(r[GLASS_TOP + 5:GLASS_BOT - 5, X0 + 20:X1 - 20], axis=(0, 1))
    a, b = span(f)
    keep = np.zeros(r.shape[:2], np.float32)
    keep[int(a) - 4:int(b) + 5, X0 - 10:X1 + 10] = 1     # only the band's rows, next to the screen
    keep = cv2.GaussianBlur(keep, (5, 5), 0)[..., None]
    r = 1 - (1 - np.clip(r, 0, 1)) * keep
    tex.append((r, (a + b) / 2))

H = clean.shape[0]
for i in range(19, 31):
    f = rd(i)
    r, c = tex[(i - 19) % len(tex)]
    target = START_C - SPEED * (i - 19)
    M = np.float32([[1, 0, 0], [0, 1, target - c]])
    r = cv2.warpAffine(r, M, (r.shape[1], H), borderValue=(1, 1, 1))
    r = 1 - (1 - r) * DARKER
    # keep the band only between the top and bottom of the glass
    rows = np.zeros((H, 1, 1), np.float32); rows[GLASS_TOP - 1:GLASS_BOT] = 1
    rows = cv2.GaussianBlur(rows, (1, 5), 0).reshape(H, 1, 1)
    a = area * rows
    f = f * (1 - a) + f * r * a
    cv2.imwrite(f"{out}/f{i:03d}.png", np.clip(f, 0, 255).astype(np.uint8))
    print(i, "band centre", round(target, 1))
