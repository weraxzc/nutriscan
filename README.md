# NutriScan

A tiny offline web app for logging calories and nutrients. You describe a meal to Claude,
Claude estimates the nutrition and gives you a QR code, and NutriScan scans it into your daily log.

- No backend and no account. Data is stored on the device (localStorage).
- Works offline after the first load. Installable to the home screen (PWA).
- Add meals with one-tap **Paste meal** (from the clipboard), by scanning with the camera, or from a screenshot.
- Daily totals vs. goals, day-by-day history, edit/delete, JSON backup, CSV export.
- Goals are dated: a change applies from that day on, and past days keep the goals they had.
- Goal calculator (Settings → Daily goals → "Calculate from my body stats"): BMR (Mifflin-St Jeor) × activity level = TDEE, adjusted for your
  weight goal (−1,000 to +500 kcal/day), split into protein/carbs/fat by a chosen macro split.
  Fiber is set at 14 g per 1,000 kcal. Warns if the target drops below 1,500 (male) / 1,200 (female) kcal.

## Workflow

1. In NutriScan, open **Settings → Prompt for Claude → Copy prompt**, and paste it into a Claude chat.
2. Tell Claude what you ate ("two eggs, toast with butter, black coffee").
3. Claude replies with a QR code + the same data as text.
4. Same phone: tap **copy** on Claude's code block, then **Paste meal** on the Log screen.
   Other screen (e.g. laptop): tap **Scan** and point the camera at the QR code.
5. Check the numbers and tap **Save**.

## QR payload format (v1)

One line of minified JSON:

```json
{"v":1,"name":"Chicken burrito bowl","meal":"Lunch","at":"2026-12-08T13:15",
 "kcal":720,"p":42,"c":78,"f":24,"fib":11,"sug":6,"sf":8,"na":1350,
 "items":[{"n":"Rice","q":"1 cup","kcal":205}]}
```

| key | meaning | unit | required |
|---|---|---|---|
| `v` | format version (`1`) | | recommended |
| `name` | short meal name | | recommended |
| `meal` | `Breakfast`, `Lunch`, `Dinner`, `Snack`, or `Drink` | | no (guessed from time) |
| `at` | when eaten, local `YYYY-MM-DDTHH:MM` | | no (defaults to now) |
| `kcal` | energy | kcal | at least one nutrient |
| `p` / `c` / `f` | protein / carbs / fat | g | |
| `fib` / `sug` / `sf` | fiber / sugar / saturated fat | g | |
| `na` | sodium | mg | |
| `items` | `[{"n":name,"q":amount,"kcal":n}]` | | no |

The parser is lenient: long names (`calories`, `protein`, `carbs`, `fat`, `sodium`, …), numbers as strings,
a top-level array or `{"meals":[...]}` (logs several meals at once), and stray code fences are all accepted.
Scanning the same code twice asks before logging a duplicate.

## Running it

Any static file host works. Camera access needs HTTPS (or `localhost`).

```bash
python3 -m http.server 8000   # then open http://localhost:8000
```

For your phone, host it on HTTPS, e.g. GitHub Pages: push this folder to a repo and enable Pages.
When you change app files, bump `VERSION` in `sw.js` so phones pick up the update.

## iPhone app

A native SwiftUI version lives in [`ios/`](ios/README.md), with setup steps for Xcode and AltStore.

## Files

- `index.html`, `style.css`, `app.js`: the app
- `calculator.js`: the goal calculator
- `sw.js`, `manifest.webmanifest`, `icon.svg`: offline + install support
- `vendor/jsQR.js`: QR decoder ([jsQR](https://github.com/cozmo/jsQR) 1.4.0, Apache-2.0), used when the browser has no built-in `BarcodeDetector` (e.g. iPhone)
