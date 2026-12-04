# TooWatchFace

An analog-digital watch face for the **Garmin Forerunner 970** (454 × 454 px, AMOLED). Three large data rings sit on the axes, two compact fields on the left, and a digital time under the hands. Nearly everything can be changed, and the face keeps power use as low as possible.

It is designed and tuned on the Forerunner 970, and it also runs unchanged on the other round 454 × 454 px watches: Forerunner 965 and 570 (47 mm), fēnix 8 and fēnix 8 Pro (47/51 mm, also tactix 8 and quatix 8), fēnix 9 (47/51 mm) and fēnix 9 Pro (47 mm), Approach S72 (47 mm), Descent Mk3i (51 mm), Venu 3 and Venu 4 (45 mm, also D2 Air X15). Each was checked in the simulator. The Venu 3 has no condensed font, so the text there is a little thinner and wider.

[Deutsche Version](README.de.md)

![Five colour themes](docs/hero.jpg)

| ![](docs/screen-1.png) | ![](docs/screen-2.png) | ![](docs/screen-3.png) |
| --- | --- | --- |
| ![](docs/screen-4.png) | ![](docs/screen-5.png) | ![](docs/screen-6.png) |

## Features

- **Three main fields** on the axes (top, left, bottom), each with its own value, colour and ring. The ring can be off, a goal ring or a full ring. A goal ring fills with a colour gradient and round ends only as far as you have come; the rest shows as a thin dark track. An optional tinted background sits behind each field.
- **Two small fields** above and below the left ring.
- **35 values** for any field, or leave it empty: steps, total calories, active calories, heart rate, resting heart rate, Body Battery, sleep score, stress, altitude, ascent today, floors, intensity minutes, distance today, watch battery, battery days left, notifications, sunrise, sunset, next sun event, temperature, pressure, Pulse Ox, respiration, recovery time, VO2 max running and cycling, training status, race predictions (5K, 10K, half marathon, marathon), weekly running and cycling distance, week number and next calendar event.
- **Beyond the goal** (optional): the ring can keep running past 100 %, restart at 12 o'clock or turn with its head, and show a check mark, the percentage or the factor (2×, 3×, …).
- **Eight colour themes**: Standard, Summit, Polar, Ember, Forest, Lavender, Neon and Mono. A theme sets all 16 colours at once; afterwards every colour can still be changed on its own. The 20-colour palette is tuned for black AMOLED backgrounds.
- **Digital time** right-aligned under the hands: two lines, one line or off, bold or slim, separate colours for hours and minutes. 12/24 h follows the watch.
- **Date** in six formats (for example "Nov 29" or "Sat 29.11.") with the day number in its own colour.
- **Battery** below the date when it drops under a threshold you choose (10–50 %), or always. It turns red from 15 %.
- **Status icons** above the time: alarm set, do not disturb, phone disconnected, notifications.
- **Font sizes** from 70 % to 130 % for each field, the time and the date. Text that would touch a ring or the hub shrinks automatically.
- **Dial and hands**: hour markers right at the edge (bars, long bars, dots, bars with numerals or off), minute markers (lines, dots or off), four hand styles, second hand in any colour or off.
- **Night mode**: dimmed or red during the sleep times set on the watch (per weekday where the watch supports it) or in your own time window.
- **Always-on**: 12 markers and slim grey hands, under 2 % of the pixels lit, shifting a few pixels every minute against burn-in.
- **Touch and hold a field** to open the matching Garmin view (heart rate, Body Battery, steps, weather, …).
- **English and German** settings; other watch languages use English.

## Battery friendly

- The dial, fields, digital time and hands are drawn into an image buffer **once per minute** (and on wake-up). The other seconds only copy that buffer and add the second hand, so gradients, shadows and round shapes cost almost nothing.
- Values are read only for the fields on screen, once per minute and only while the watch is awake. Most come from Garmin's complications, where they are already available, so no sensor is polled.
- Heart rate is checked every 5 s while awake. When the number changes, only the heart rate value and the hands above it are redrawn.
- The always-on mode reads no data and draws only a few lines.
- No background service, no web requests, no partial updates.

## Settings

There are three ways to change the settings:

- **Garmin Connect app**: Device → Watch faces → TooWatchFace → Settings (once the face is installed from the Connect IQ Store).
- **On the watch**: touch and hold the watch face → Watch Face → TooWatchFace → Customize. The settings are grouped into colour theme, data fields, time & date, status icons, dial, hands, night mode, font sizes and beyond the goal.
- **Garmin's watch face editor** (touch and hold → Watch Face → TooWatchFace → Edit): tap a field to pick a Garmin value, and choose a style (= colour theme), data colour (= value colour) and accent colour (= hour and date) with a live preview.

The menu holds the full settings and wins. From the editor, only what was changed there is taken over; everything only the menu can do (active calories, the 16 single colours, markers, hands, …) stays as it is. Menu changes are written back into the editor as far as it can show them.

Known limits of Garmin's editor:
- It only knows values that Garmin supplies directly. If a field shows a value the editor does not offer (active calories, distance, ascent, next sun event, battery days, week number), the editor keeps showing the last value it knew for that field. Picking that same value in the editor again changes nothing; pick it in the menu instead.
- After you change a single colour, the theme reads "Custom". The editor cannot show "Custom" and keeps its last style.

About the values:
- Values come 1:1 from Garmin (complications, activity data, system status). Only units are converted (m/ft, °C/°F, km/mi, Pa/hPa, minutes/hours) and numbers are rounded. The week number is calculated from the date (ISO 8601). "Next sun event" switches between sunrise and sunset; after sunset it shows tomorrow's sunrise where the watch knows its location.
- **Active calories are an estimate**: total calories minus your resting calories since midnight. Resting calories follow the Mifflin-St Jeor formula with the weight, height, age and gender in your user profile; missing profile values are replaced by typical ones. Garmin Connect may differ slightly.
- **Goals**: steps and floors use your Garmin daily goals, intensity minutes your weekly goal. Total and active calories have their own goal settings, because Garmin does not share a calorie goal with watch faces. Body Battery, sleep score, stress, battery and Pulse Ox fill from 0 to 100. Values without a goal show a full ring; heart rate never shows a ring.
- A missing value shows **--**; a goal ring then shows only its empty track.
- The four race predictions share one icon with a tag next to it: 5K, 10K, HM or M.

## Build from source

You need:
- the [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/) (tested with 9.3.0) and the **Forerunner 970** device profile, both installed with the SDK Manager;
- Visual Studio Code with Garmin's **Monkey C** extension (optional, but it makes building and the simulator easy);
- Python 3 (standard library only) if you change any setting;
- a developer key. The Monkey C extension can create one, or use OpenSSL:

  ```sh
  openssl genrsa -out developer_key.pem 4096
  openssl pkcs8 -topk8 -inform PEM -outform DER -in developer_key.pem -out developer_key.der -nocrypt
  ```

Build and run on the command line:

```sh
monkeyc -d fr970 -f monkey.jungle -o bin/TooWatchFace.prg -y developer_key.der
connectiq                                  # starts the simulator
monkeydo bin/TooWatchFace.prg fr970
```

In VS Code, **Monkey C: Build for Device** builds the `.prg`, and **F5** starts the face in the simulator. To put a build on your own watch, connect it by USB and copy the `.prg` into **GARMIN/APPS**.

If you publish a fork, give it its own application id (`id` in `manifest.xml`), so it does not collide with this face in the store.

### How the project is organised

| File | Purpose |
| --- | --- |
| `tools/gen_options.py` | **Every setting, list, colour, theme, default and menu text** (German labels with English translations). It generates the string resources, properties, Connect app settings, drawables, the editor configuration and `source/Options.mc`. Run `python tools/gen_options.py` after every change. |
| `tools/lists.lock.json` | Saved settings are stored as list positions, so lists may only grow at the end. The generator checks this file and stops if a list changed order; after a deliberate change run it once with `--relock`. |
| `source/Face.mc` | Drawing: layout on a 454 px reference grid, image buffer, fields, rings, time column, hands, always-on, night mode, editor sync |
| `source/Metrics.mc` | Reads and formats the values (metric ids as in `METRICS` in the generator) |
| `source/Theme.mc` | Applies colour themes; shared by the face and the watch menu |
| `source/SettingsMenu.mc` | Settings menu on the watch |
| `source/App.mc` | App entry, touch handling and the editor callbacks |
| `resources/strings`, `resources-deu/strings` | Generated texts: English (default for every language) and German |
| `resources/configs/watchface.xml` | Generated configuration for Garmin's watch face editor |
| `resources/drawables/icons/*.svg` | Icons in a 24 × 24 viewBox. **White** is tinted at runtime, **black** stays as a cut-out. Bitmaps need `automaticPalette="false"` for tinting; the generator sets it. |

Generated files are committed so the project builds without Python. Edit the tables in the generator, not the generated files.

To add a language, add a dictionary like `EN` in the generator, write the strings into `resources-<lang>/strings/strings.xml` the same way `gen_strings()` does for German, and add the language to `manifest.xml`.

All icons are original drawings in Garmin's visual style. Garmin does not offer its own symbols to developers, and its brand guidelines do not allow copying them.

## License

[MIT](LICENSE) © 2026 Tobias Scheipel. The source files carry SPDX licence headers.

Development supported by Claude Code.
