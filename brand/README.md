# Song Clips brand files

The source files of the Song Clips icon and wordmark.

| File | Use |
| --- | --- |
| `icon-composer-layers/` | The four layers of the app icon (1024 × 1024, full bleed). `app/SongClips/AppIcon.icon` uses layers 2–4; its fill is the background gradient. |
| `icon-default.svg`, `icon-dark.svg`, `icon-tinted.svg` | The flat icon in the light, dark and tinted looks. |
| `icon-default-small.svg` | The icon with fewer bars, for 16 pt and 32 pt. |
| `wordmark-light.svg`, `wordmark-dark.svg` | The icon and the name, for light and dark backgrounds. |
| `png/` | PNG exports of the files above. |

Colors:

- Background gradient: `#3B2FBF` (top left) to `#8A4DFF` (bottom right).
- Marks: white. The waveform outside the clip is white at 38 % opacity.
- Wordmark: SF Pro Rounded, "Song" at weight 500 and "Clips" at weight 800.

In the app:

- `app/SongClips/AppIcon.icon` is the app icon (Icon Composer). macOS 26 and later show its layers with the system glass look, in the light, dark and tinted modes. For macOS 15, Xcode makes flat images (`AppIcon.icns`) from the same file.
- The dark look uses violet `#9973FF` for the frame and the clip bars.
- `icon-default-small.svg` is not used by the app: Xcode makes all sizes from the one icon file.
