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

## Limits

- Equirectangular input only. Raw camera files, such as GoPro `.360`, need converting first.
- 10-bit 4:2:0 only. ffmpeg converts other formats on the way in, as in the example.
- No roll control.

## Licence

MIT. See [LICENSE](LICENSE).
