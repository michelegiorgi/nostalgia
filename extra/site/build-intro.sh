#!/bin/zsh
# Rebuild the landing intro from Kling's raw video.
#
#   build-intro.sh <work dir> [rife dir]
#
# 1. Extract media/kling-v2-raw.mp4 into lossless PNG frames (1-169).
# 2. Add the early band to frames 19-30 (early-band.py).
# 3. Keep frames 16-169, then add two frames: frame 169 50% toward white, then #FFFFFF.
# 4. Encode the 24 fps intro once: <work dir>/intro-24fps.mp4.
# 5. With a rife dir (rife-ncnn-vulkan and its rife-v4.6 model), make the 60 fps intro:
#    RIFE frames while the camera moves, plain blending while it is still (rife-mix.py),
#    encoded once to <work dir>/intro-60fps.mp4. Copy it to media/ when it is the new final.
#
# Needs ffmpeg, ImageMagick, and a Python with numpy and opencv-python-headless
# (set PY, default python3).
set -e
HERE=${0:A:h}
W=${1:?work dir}
RIFE=$2
PY=${PY:-python3}

rm -rf $W/raw $W/edit $W/in && mkdir -p $W/raw $W/in
ffmpeg -v error -i $HERE/media/kling-v2-raw.mp4 $W/raw/f%03d.png
cp -R $W/raw $W/edit
$PY $HERE/early-band.py $W/raw $W/edit > /dev/null

# frames 16-169, then 50% toward white, then pure white, numbered from 0001
n=1
for i in $(seq 16 169); do cp $W/edit/f$(printf %03d $i).png $W/in/$(printf %04d $n).png; n=$((n+1)); done
magick $W/edit/f169.png -fill white -colorize 50% $W/in/$(printf %04d $n).png; n=$((n+1))
magick -size 1920x1080 xc:white $W/in/$(printf %04d $n).png
LAST=$n

ffmpeg -v error -y -framerate 24 -i $W/in/%04d.png -an -c:v libx264 -crf 14 -preset slow \
  -pix_fmt yuv420p -force_key_frames "expr:gte(n,$((LAST - 2)))" -movflags +faststart $W/intro-24fps.mp4
echo "24 fps: $W/intro-24fps.mp4 ($LAST frames)"

[[ -z $RIFE ]] && exit 0

# Two more white frames so the interpolation keeps the ending, then 60 fps = 2.5 x the input count.
cp $W/in/$(printf %04d $LAST).png $W/in/$(printf %04d $((LAST + 1))).png
cp $W/in/$(printf %04d $LAST).png $W/in/$(printf %04d $((LAST + 2))).png
N_IN=$((LAST + 2)); N_OUT=$((N_IN * 5 / 2)); KEEP=$((LAST * 5 / 2))
rm -rf $W/rife $W/mix && mkdir -p $W/rife
chmod +x $RIFE/rife-ncnn-vulkan
$RIFE/rife-ncnn-vulkan -i $W/in -o $W/rife -m $RIFE/rife-v4.6 -n $N_OUT
$PY $HERE/rife-mix.py $W/in $W/rife $W/mix $KEEP
ffmpeg -v error -y -framerate 60 -i $W/mix/g%03d.png -an -c:v libx264 -crf 14 -preset slow \
  -pix_fmt yuv420p -force_key_frames "expr:gte(n,$((KEEP - 2)))" -movflags +faststart $W/intro-60fps.mp4
echo "60 fps: $W/intro-60fps.mp4 ($KEEP frames)"
