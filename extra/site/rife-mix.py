"""Build the 60 fps intro from lossless frames.

Frame blending while the camera is still, RIFE frames once it moves,
a short cross-fade between them. Uses RIFE's own timing (i * N_in / N_out)
so both sources line up frame for frame.
mix.py <24 fps frames dir> <rife out dir> <out dir> <frames to keep>
"""
import cv2, numpy as np, os, sys

src, rife, out, keep = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
ins = sorted(os.listdir(src))
outs = sorted(os.listdir(rife))
n_in, n_out = len(ins), len(outs)
A, B = 32.0, 36.8      # input frame times: blending before A, RIFE from B (the camera starts moving)
os.makedirs(out, exist_ok=True)
rd = lambda p: cv2.imread(p).astype(np.float32)
for i in range(keep):
    fx = i * n_in / n_out
    x0 = int(fx); t = fx - x0
    x1 = min(x0 + 1, n_in - 1)
    blend = rd(f"{src}/{ins[x0]}") * (1 - t) + rd(f"{src}/{ins[x1]}") * t
    white = rd(f"{src}/{ins[x0]}").min() == 255 and rd(f"{src}/{ins[x1]}").min() == 255
    if fx < A or white:     # still camera, or the final white: exact frames, no RIFE rounding
        img = blend
    else:
        r = rd(f"{rife}/{outs[i]}")
        img = r if fx >= B else blend * (1 - (fx - A) / (B - A)) + r * ((fx - A) / (B - A))
    cv2.imwrite(f"{out}/g{i + 1:03d}.png", np.clip(img + 0.5, 0, 255).astype(np.uint8))
print("wrote", keep, "frames from", n_in, "inputs and", n_out, "RIFE frames")
