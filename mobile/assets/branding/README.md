# Coach Ring

The approved mark uses an orange tile (`#FF5A36`), an open white ring and central sparkle (`#FFFFFF`), and a near-black coach dot (`#0F100D`). The original concept sheet's captions and drop shadow are not part of the app artwork.

`coach_ring.svg` is the editable vector master. Open it directly in Affinity to edit its shapes; it does not require retracing.

The Flutter `FcBrandMark` widget uses `coach_ring.png`, with 2x, 3x and 4x density variants. The PNGs retain the selected rounded corners and transparency. This shared widget supplies the welcome/sign-in, registration, application header, account menu and AI Coach welcome mark.

Android assets include legacy launcher PNGs, mask-safe adaptive foreground artwork on orange, an Android 13 monochrome layer with a small gap around the coach dot, and startup artwork for older Android and Android 12+. The launcher artwork is optically sized for the platform's icon masks. The native startup background matches the Flutter charcoal background (`#111419`).

`lib/widgets/fc_animated_brand_mark.dart` paints the same 528 × 528 SVG geometry for startup. The orange tile stays still, the white ring and dark coach dot rotate together, and the centre sparkle pulses gently. Keep its geometry in sync if the master artwork changes. The animated mark uses dedicated `logoOrange` and `logoInk` colours, independent of UI accents. It respects reduced motion, ticker visibility and app lifecycle; the shared static `FcBrandMark` is unchanged.

## Regenerate

Install Python 3 and Inkscape (development tools only), then run from `mobile`:

```sh
python tool/generate_brand_assets.py
```

On Windows, if Inkscape is not on PATH:

```powershell
python tool/generate_brand_assets.py --inkscape "C:\Program Files\Inkscape\bin\inkscape.exe"
```

The script reads the SVG and regenerates the committed raster assets and native Android vectors. It adds no app runtime dependency. `values/colors.xml` contains the adaptive background color, which should match the SVG if the palette is changed.

Native icon changes require a full rebuild and relaunch, not hot reload. Updating the installed app normally preserves sign-in and locally stored workouts; do not uninstall it merely to refresh the icon.
