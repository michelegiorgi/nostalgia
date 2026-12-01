#!/bin/zsh
# Rebuild the derived Kling keyframes from media/2-middle-lit.jpg (3840x2160).
#   make-keyframes.sh   (PY: a Python with numpy and opencv-python-headless)
# 2b-middle-lit-band.jpg: one rolling band drawn on the screen (band-still.py).
# 3b-end-screen.jpg: the glowing screen, cropped to fill the frame and lifted to near white.
# 1-start-dark.jpg was made by hand (the room darkened, the TV off): keep it.
set -e
M=${0:A:h}/media
PY=${PY:-python3}
$PY ${0:A:h}/band-still.py $M/2-middle-lit.jpg $M/2b-middle-lit-band.jpg
magick $M/2-middle-lit.jpg -crop 300x169+1767+984 +repage -resize 3840x2160! -level 0%,92% \
  -attenuate 0.4 +noise Gaussian -quality 92 $M/3b-end-screen.jpg
