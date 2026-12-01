# Nostalgia website (out of scope)

> **This is not part of Nostalgia.** These are working notes for the Nostalgia landing page: the intro video, how it was made, and how to change it. The app's README and ADRs do not describe the site.

The landing page opens with a short intro video. A dark late-80s bedroom; a small CRT in the center powers on, a single refresh band rolls on its screen, then the camera dollies in until the screen's light fills the frame and turns pure white. The page starts from that white. The page itself is still to be designed.

## The intro

Two cuts, both 1920×1080, 60 fps, no audio, ending on exactly `#FFFFFF`, so a page with a `#FFFFFF` background takes over without a step:

- `media/intro-60fps-5s.mp4`, **the one for the web**: 300 frames, 5 s. The full cut made 1.3× faster, uniformly, so the band keeps one speed throughout (`DURATION=5` in `build-intro.sh`).
- `media/intro-60fps.mp4`, the full-length cut: 390 frames, 6.5 s, at Kling's own pace. The times below are for this cut; divide them by 1.3 for the 5 s one.

| Time | What happens |
|---|---|
| 0–0.1 s | Dark room, TV off |
| 0.1–0.7 s | The screen fades up from black to full brightness; a band rolls up and leaves the top of the glass |
| 0.7 s on | Kling's band: five passes, each rolling up, about 0.8 s each, with short gaps |
| 1.4 s | The camera starts moving: a straight dolly-in at floor height, accelerating |
| 6.1 s | The screen fills the frame; two added frames go from Kling's near white to `#FFFFFF` |

## Files

| File | What it is |
|---|---|
| `media/kling-v2-raw.mp4` | Kling's output, untouched (7 s, 24 fps, 169 frames, with a generated audio track). The source of everything else; Kling can't regenerate it identically |
| `media/1-start-dark.jpg` | Keyframe 1: the room in the dark, TV off. Made by hand from the still |
| `media/2-middle-lit.jpg` | The final still at 3840×2160: the room lit by the TV, no band. The base of keyframes 2b and 3b |
| `media/2b-middle-lit-band.jpg` | Keyframe 2: the still with one band drawn on the screen |
| `media/3b-end-screen.jpg` | Keyframe 3: the glowing screen filling the frame, near white |
| `media/intro-60fps-5s.mp4` | The intro for the web, 5 s |
| `media/intro-60fps.mp4` | The full-length intro, 6.5 s |
| `build-intro.sh` | Rebuilds the intro from `kling-v2-raw.mp4`: 24 fps, and 60 fps when given a RIFE folder; `DURATION` sets the 60 fps length |
| `early-band.py` | Adds Kling's own band to frames 19–30, where Kling drew none |
| `rife-mix.py` | Builds the 60 fps frames: plain blending while the camera is still, RIFE once it moves |
| `make-keyframes.sh`, `band-still.py` | Rebuild keyframes 2b and 3b from `2-middle-lit.jpg` |

## Rebuild

```sh
python3 -m venv /tmp/site-venv && /tmp/site-venv/bin/pip install numpy opencv-python-headless
# RIFE: https://github.com/nihui/rife-ncnn-vulkan/releases (rife-ncnn-vulkan-*-macos.zip), unzipped to <rife dir>
PY=/tmp/site-venv/bin/python extra/site/build-intro.sh <work dir> <rife dir>
```

It writes `<work dir>/intro-24fps.mp4` and `<work dir>/intro-60fps.mp4`; with `DURATION=5` in front, `<work dir>/intro-60fps-5s.mp4`. Without the RIFE folder it stops after the 24 fps file. The 24 fps frames it builds are identical, pixel for pixel, to the approved cut. Copy the 60 fps file to `media/intro-60fps.mp4` when it becomes the new final.

The edits, in order, all on lossless PNG frames, encoded once at the end (x264 CRF 14):

1. Drop Kling's frames 1–15 (a long dark hold).
2. Frames 19–30: Kling only shows its band from frame 33, when the screen is fully bright. `early-band.py` lifts Kling's band from frames 45–53 (as a brightness ratio against the band-free frame 61), 1.5× darker, and moves it up 5.2 px a frame from the frame-49 height until it leaves the glass at frame 30. It also dims the bezel 5 px beside the glass at the band's height. The camera is still there, so the band doesn't need tracking.
3. Two frames after frame 169: 50% toward white, then `#FFFFFF`. Kling's last frame is 249–254 with faint CRT lines.
4. 60 fps, with two extra white frames at the end so the interpolation keeps the ending. RIFE spreads its frames evenly over the input; the script keeps `DURATION` × 60 of them (390 for the full 6.5 s, 2.5 per input frame; 300 for 5 s):
   - Up to input frame 32 (Kling frames 16–48, camera still): plain blending of neighbouring frames. Motion interpolation reads the power-on's brightness change as motion and makes the TV buttons wobble and double.
   - From input frame 36.8: RIFE (`rife-v4.6`). ffmpeg's `minterpolate` doubled the TV buttons during the dolly-in as well.
   - In between: a cross-fade between the two. Frames that fall between two pure white inputs are blended, not RIFE'd (RIFE rounds white to 254).
   - Keyframes forced on the last two frames: otherwise compression leaves a few 254 pixels in the final white.

The numbers in `early-band.py` (screen box, glass top and bottom, band speed) and in `rife-mix.py` (`A`, `B`: input frame times around where the camera starts moving) are measured on `kling-v2-raw.mp4`. A new Kling video needs them measured again.

## Changing the video

Small changes (timing, the band, the ending, the frame rate) are edits on the frames: change the scripts and rebuild. Kling is only needed to change the room, the camera move, or the light.

### Generating with Kling

Use the official Kling plugin for Claude Code: it shows the real task status and uses the same credits as the web app.

```sh
claude plugin marketplace add klingai-tech/claude-plugin
claude plugin install kling-ai@klingai
```

Then restart Claude Code, run `/mcp`, select `kling-ai`, and choose **Authenticate** with the Kling account. Images go up with `file_upload` (a multipart POST of the file and the ticket), generation with `image_to_video`, results with `query_tasks`. Result URLs expire after 24 hours: download `urlWithoutWatermark` right away.

The settings of `kling-v2-raw.mp4` (105 credits; the account is Kling VIP Standard):

| Setting | Value |
|---|---|
| Tool, model | `image_to_video`, `kling-video-v4_0` (only Kling 4.0, not Flash, takes middle keyframes) |
| Inputs | `first_image` = `1-start-dark.jpg`, `keyframe_1` = `2b-middle-lit-band.jpg`, `tail_image` = `3b-end-screen.jpg` |
| Arguments | `duration` 7, `resolution` 1080p, `hdr` none, `imageCount` 1 |

The prompt:

```
Three keyframes: the first is the dark room with the TV switched off, the middle one is
the same room lit by the TV with a single rolling band on the screen, the last one is
the glowing white CRT screen seen from very close, filling the entire frame.

First half, from the first keyframe to the middle one (power-on, camera completely
still): the shot opens on the dark bedroom, the CRT switched off, for just a brief
moment. Then the screen fades up smoothly from black to full brightness over a few
frames, and its light spreads across the room until it matches the middle keyframe.
From the very first frame in which the screen starts to glow, a single wide horizontal
band is visible on it, exactly like the band in the middle keyframe: one light grey band
of fine static, about a quarter of the screen height, with softly blurred top and bottom
edges. The band rolls slowly down the screen from top to bottom, then reappears from the
top and rolls down again, in a steady continuous vertical roll. Apart from the band, the
screen is a clean, even white. The camera does not move at all in the first half.

Second half, from the middle keyframe to the last one (dolly-in): right after the middle
keyframe the camera begins a cinematic dolly-in, moving physically forward at floor
height from the doorway toward the TV, slow at first and then accelerating. The band
keeps rolling down the screen, four or five passes in total since the power-on, and
gradually fades away during the approach, leaving a steady clean glowing white screen.
True parallax: the edge of the open door on the right slides out of the frame first,
then the bed on the left and the desk with the red chair on the right pass by the edges
of the frame, the plaid cushion slides past the lower left. The camera glides low over
the rug, between the two gamepads, toward the TV cabinet. The posters and the back wall
stay in dim shadow. In the final moments the camera reaches the TV and moves into the
screen until its white light fills the entire frame, reaching the last keyframe.

One continuous shot with no cuts: the camera is perfectly steady and moves only straight
forward, with no zoom, no shake and no rotation. Every object keeps its exact shape,
position and color from the keyframes; nothing appears, disappears or changes. No people,
no text or logos anywhere. The CRT is the only light source in the room.
```

What Kling did with it: a clean power-on and one clean band, but the band rolls **up**, starts only at full brightness, and doesn't fade during the approach. The post edits above fix the start; the direction was accepted.

Kling lessons:

- A **uniform pure white** keyframe makes the job fail after about 2 minutes with only "Generation failed. Please try again later." (refunded), in the app and through the plugin. Use a near-white image with some texture, such as `3b-end-screen.jpg`.
- Images must be below 4K: 3840×2160 at most.
- The middle keyframe's time can't be set; it seems to sit near the middle. Describe the action by halves ("first half", "second half"), not by seconds.
- The keyframe mode has no negative prompt: write exclusions as positive sentences at the end. Don't name what you don't want ("interference", "stripes"): it tends to bring it in.
- Show, don't tell: drawing the band on the middle keyframe got one clean band. The text alone got many thin interference stripes (`kling-v1`).
- Kling adds an audio track unasked: drop it.
- Don't paint effects over the moving screen in post: a band drawn and tracked in post (v1) looked pasted on.

### Making a new still

The still was made with ChatGPT Plus (image editing, two reference images in one request), then upscaled to 5016×2823 and scaled to 3840×2160 for Kling. What it shows, after several rounds:

- A wide view from low eye level, from the doorway (the open door's edge in the right foreground).
- A small 14-inch professional CRT (PVM style, case about 35 cm wide), centered on a low wooden TV cabinet. Glowing plain screen, no picture.
- The CRT is the only light source. Neutral light with the faintest warmth, no blue or orange cast; it falls forward on the cabinet, the rug and the pads, and the back wall stays in shadow.
- On the cabinet: a stack of grey game cartridges with colored labels on the left, two hardcover books on the right. Inside it: a VCR and a grey 16-bit console, with two wired pads plugged in, lying on a Persian rug, a tennis ball nearby, a plaid floor cushion.
- A bed with a plaid blanket on the left, a bookcase with VHS tapes, a boombox and a plant; on the right a skateboard, a shelf of toy robots, a desk with a beige computer and its monitor (off) and a red chair. A plain, clean ceiling.
- Two posters behind the TV, matte paper, same 2:3 portrait ratio, different sizes, no lettering: OutRun (a red convertible on a palm-lined coastal road toward a striped sunset), smaller; Jurassic Park (a T-rex roaring at night in a rainy jungle behind a wooden gate with torches), larger.

No logos, titles, brand names or characters: the posters cite the films without copying them (no Jurassic Park logo, no Ghostbusters sign or characters, no brand marks on the devices). A clear homage is lower risk, not zero risk.

Prompt lessons:

- Edit a good still instead of regenerating: a full regeneration changes the framing, the proportions and the furniture. To merge two takes, attach both and name their roles ("image 1: framing and lighting, image 2: objects and detail").
- Explain the light physically ("the screen faces the camera, so the wall behind it gets almost no light"), not just "dark".
- Give sizes relative to nearby objects, and ratios twice ("2:3, taller than wide").
- Gemini refuses anything that reads as logo or watermark removal, and keeps refusing in that chat. Name no brands in prompts; start a new chat after a refusal.
- "No text" alone is not enough: describe labels and posters as blank or "pure illustration without typography".

## Tools tried

| Tool | Result |
|---|---|
| ChatGPT Plus (image) | Made the final still; holds the source framing |
| Gemini (image, video) | Good mood, but loses the framing across edits and starts refusing. Video: 2 tries a day, 720p; corrections make it worse |
| Kling 4.0 (video) | Made the final video, through the Claude Code plugin |
| RIFE (`rife-ncnn-vulkan`) | Clean 60 fps frames during the dolly-in, a few minutes on an M1 Pro |
| ffmpeg `minterpolate` | Doubles and wobbles fine details (the TV buttons), both in the dolly-in and during the power-on |
| Real-ESRGAN (`realesrgan-ncnn-vulkan`) | Upscaled the 720p Gemini video: sharper edges, but smoothed grain and a painted look, about 20 s a frame |
| Draw Things + Qwen Image Edit | Crashed in its Metal kernels on this Mac (M1 Pro, 16 GB, macOS 27.2) |

Film grain baked into the video made it six times larger (it barely compresses): add grain as an overlay in the page instead.

## Next

The landing page: the 5 s intro plays once, then the page takes over from the white.
