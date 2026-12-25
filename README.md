# view360

Turns 360 video into a normal flat view on a Mac's graphics chip. You give it a camera direction for every frame, so the view can pan, tilt and zoom through the shot.

It does the same job as ffmpeg's `v360` filter for equirectangular footage, using Metal instead of the processor. ffmpeg still does the decoding and encoding. view360 sits between the two in a pipe.

It is one Swift file with no dependencies beyond macOS.

Used to process GoPro Max 2 footage. Untested with other cameras.

## Build

You need a Mac with Metal and Apple's command line tools (`xcode-select --install`).

```sh
swiftc -O view360.swift -o view360
```

## Use

```
view360 IN_WIDTH IN_HEIGHT OUT_WIDTH OUT_HEIGHT PATH_FILE < in.yuv > out.yuv
```

- **Input:** raw equirectangular frames on stdin, `yuv420p10le`.
- **Output:** raw frames on stdout, `yuv420p10le`.
- **Sizes:** all four must be even numbers.

It writes one output frame per line in the path file, then stops. If the input runs out first, it says so and exits with code 5.

### Path file

One line per frame, five numbers separated by spaces, angles in degrees:

```
projection yaw pitch h_fov v_fov
```

| Field | Meaning |
| --- | --- |
| `projection` | `0` is flat, like a normal lens. `1` is stereographic, for very wide views. |
| `yaw` | 0 is the centre of the 360 frame. Positive turns right. |
| `pitch` | 0 is the horizon. Negative looks down. |
| `h_fov`, `v_fov` | Width and height of the view. Flat views must stay below 180. |

For square pixels, work out `v_fov` from `h_fov`:

- Flat: `v_fov = 2 * atan(tan(h_fov / 2) * height / width)`
- Stereographic: `v_fov = 4 * atan(tan(h_fov / 4) * height / width)`

## Example

This takes the first 100 frames of a 3840x1920 equirectangular video, pans 60 degrees to the right while looking slightly down, and saves a 1920x1080 view.

```sh
# one line per frame: flat, yaw 0 to 60, pitch -10, 90 degrees wide
awk 'BEGIN { for (i = 0; i < 100; i++) printf "0 %.3f -10 90 58.716\n", 60 * i / 99 }' > pan.txt

ffmpeg -v error -i input.mp4 -an -frames:v 100 -f rawvideo -pix_fmt yuv420p10le - \
  | ./view360 3840 1920 1920 1080 pan.txt \
  | ffmpeg -v error -y -f rawvideo -pix_fmt yuv420p10le -s 1920x1080 -r 30 -i - \
      -c:v hevc_videotoolbox -profile:v main10 -q:v 80 -tag:v hvc1 output.mp4
```

Set `-r` to your video's frame rate. Raw video carries no colour information or sound, so add colour tags and audio in the last ffmpeg step if you need them.

## Process files

Save this as `reframe.sh` next to `view360`. It turns one 360 video into a 1920x1080 clip, keeping the frame rate and sound.

```bash
#!/bin/bash
# reframe.sh INPUT OUTPUT [YAW] [PITCH] [H_FOV]
set -eo pipefail
here=$(cd "$(dirname "$0")" && pwd)
in=$1; out=$2; yaw=${3:-0}; pitch=${4:-0}; fov=${5:-90}

{ read -r w; read -r h; read -r fps; read -r n; } < <(ffprobe -v error -count_frames \
  -select_streams v:0 -show_entries stream=width,height,r_frame_rate,nb_read_frames \
  -of default=nw=1:nk=1 "$in")

path=$(mktemp)
trap 'rm -f "$path"' EXIT
awk -v n="$n" -v y="$yaw" -v p="$pitch" -v f="$fov" 'BEGIN {
  r = atan2(0, -1) / 180; t = sin(f * r / 2) / cos(f * r / 2)
  v = 2 * atan2(t * 1080 / 1920, 1) / r
  for (i = 0; i < n; i++) print 0, y, p, f, v }' > "$path"

ffmpeg -nostdin -v error -i "$in" -map 0:v:0 -vf scale=out_range=tv \
    -fps_mode passthrough -f rawvideo -pix_fmt yuv420p10le - \
  | "$here/view360" "$w" "$h" 1920 1080 "$path" \
  | ffmpeg -v error -y -f rawvideo -pix_fmt yuv420p10le -s 1920x1080 -r "$fps" \
      -color_range tv -colorspace bt709 -color_primaries bt709 -color_trc bt709 -i - \
      -i "$in" -map 0:v -map '1:a:0?' -c:v hevc_videotoolbox -profile:v main10 -q:v 80 \
      -tag:v hvc1 -c:a copy -movflags +faststart "$out"
```

One file, looking 30 degrees right and 10 down:

```sh
chmod +x reframe.sh
./reframe.sh input.mp4 output.mp4 30 -10
```

A folder, with the same view for every file:

```sh
mkdir -p clips
for f in footage/*.mp4; do
  ./reframe.sh "$f" "clips/$(basename "$f" .mp4)-view.mp4" 0 -10
done
```

The script holds the view still. To make it move, change the `awk` part so the numbers vary from line to line, as in the example above. It expects standard (BT.709) colour and a constant frame rate.

GoPro Max 2 `.360` files need converting first. Open them in GoPro Player and export a 360 (equirectangular) MP4, then use that as the input.

## Use it with an agent

The path file is plain text, so a coding agent such as Claude Code can aim the camera for you. Open the agent in this folder, put your 360 video in it, and paste this:

```text
Build view360 from view360.swift and read README.md for the path file format.

My 360 video is input.mp4. Make a 1920x1080 clip from it, about 15 seconds
long, that follows [the skier in the blue jacket]. Keep the frame rate and
the sound.

1. Extract a few still frames and look at them. Tell me what is in the video
   and which part you would use.
2. Work out the yaw and pitch of the subject about twice a second. In a 360
   frame, yaw = (x / width - 0.5) * 360 and pitch = (0.5 - y / height) * 180.
3. Write a path file with one line per frame. Smooth it so the camera moves
   gently, and watch for the jump where yaw goes from 180 to -180.
4. Render the clip, then look at stills from the result. If the subject is
   cut off or off centre, fix the path and render again.

Do not change input.mp4.
```

Change the part in brackets to name who or what to follow, and the length or size to suit.

## Limits

- Equirectangular input only. Raw camera files, such as GoPro `.360`, need converting first.
- 10-bit 4:2:0 only. ffmpeg converts other formats on the way in, as in the example.
- No roll control.

## Licence

MIT. See [LICENSE](LICENSE).
