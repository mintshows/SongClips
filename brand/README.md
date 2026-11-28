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
- **Accent color:** `app/SongClips/Assets.xcassets/AccentColor.colorset` is the one place for the app's accent color. The app uses it for the main buttons, selections, checkboxes, switches and links. It is violet `#6A3DE8` in light mode and `#8A5CFF` in dark mode; white text on it has a contrast of 6.1:1 and 4.2:1. To change it, open `Assets.xcassets › AccentColor` in Xcode and pick new colors for the two appearances, or edit the `Contents.json` of the color set. No Swift code has the color in it. macOS shows the accent color only when System Settings › Appearance › Theme Color is Multicolor (the default); a person who picks another color there sees that color.
- **Brand fill:** `app/SongClips/Assets.xcassets/BrandFill.colorset` is the fill of the Create New Clip button. It is `#6A3DE8` in light mode and `#7444EE` in dark mode, so white text on it has a contrast of 6.1:1 and 5.5:1. Unlike the accent color, it does not follow the Theme Color setting. Change it together with the accent color.
- The dark look of the icon uses violet `#9973FF` for the frame and the clip bars.
- `icon-default-small.svg` is not used by the app: Xcode makes all sizes from the one icon file.
