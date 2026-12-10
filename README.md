<p align="center">
  <img src="ZineMaker/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="ZineMaker icon">
</p>

# ZineMaker

A macOS app for making photo zines from a single sheet of printer paper.

![The print sheet for an 8-page zine, with fold and cut lines, next to the inspector](docs/screenshot.png)

You lay out your pages on a template of the sheet. ZineMaker puts every page in the right panel, the right way up, so that after you print, cut and fold, the booklet reads in order.

## Features

- **Two formats**
  - 8 pages: front cover, 6 inside pages, back cover. Prints landscape.
  - 16 pages: front cover, 14 inside pages, back cover. Prints portrait.
- **Two views of the same zine**
  - *Print Sheet* shows the sheet as it prints, with fold lines, cut lines and upside-down panels. *Flip Sheet* turns it 180° so you can read the other row.
  - *Reading Order* shows the pages as facing spreads.
- **Preview** flips through the finished booklet page by page, at any stage of the layout.
- **Photos**
  - Drop photos in from Finder or pick them from your Photos library.
  - Dropping a photo on a page that already has photos adds it. The grid grows to fit, up to 16 photos a page, with optional square cells. Use Replace in the inspector to swap one out.
  - Each photo scales and rotates on its own: drag to pan, pinch to zoom, twist to rotate. Fill, fit, straighten and 90° buttons.
  - Rotation catches at 0°, 90°, 180° and 270°, so it is easy to get a photo square.
  - Drag a photo to another page to move or swap it.
  - Border or borderless, set per page, with adjustable border width, gap and background colour.
- **Two-page spreads**: merge a pair of facing pages into one wide landscape panel.
- **Text and QR codes**: add text in any font installed on your Mac, and QR codes for links. Both can be moved, resized and rotated.
- **Tone for all photos at once**
  - *Balance* pulls every photo toward the same overall brightness so they match.
  - *Brightness* lightens or darkens them all together.
- **Printing**
  - Paper Size lists the standard sizes plus whatever your current printer supports, including borderless sizes.
  - Optional fold and cut marks.
  - If your printer leaves a white border that you trim off, an option shifts the fold lines to suit the trimmed sheet and prints a trim line.
  - Print directly or export a PDF.

## Requirements

- macOS 14 (Sonoma) or later
- Xcode 16 or later to build

## Building

1. Clone the repository.
2. Open `ZineMaker.xcodeproj` in Xcode.
3. Press Run.

Or from the command line:

```sh
xcodebuild -project ZineMaker.xcodeproj -scheme ZineMaker -configuration Release -derivedDataPath build build
open build/Build/Products/Release/ZineMaker.app
```

The project has no dependencies. It is signed ad hoc ("Sign to Run Locally") and is not sandboxed.

## Making a zine

1. Choose the format and paper size under **Sheet** in the inspector.
2. Click a page and add photos, text or a QR code.
3. Use **Preview** to flip through it.
4. Print at 100%. Turn off any "scale to fit" option in the print dialog.
5. Cut and fold. The inspector's **How to fold** section has the steps for the chosen format.

### Folding the 8-page zine

The sheet prints like this. The top row is upside down.

```
┌───────┬───────┬───────┬───────┐
│   6   │   5   │   4   │   3   │   (upside down)
├───────┼━━━━━━━┷━━━━━━━┼───────┤   ━ cut
│ BACK  │ FRONT │   1   │   2   │
└───────┴───────┴───────┴───────┘
```

1. Fold in half the long way, then unfold. Fold in half the short way, then fold each end back to that fold so you have 8 panels. Unfold.
2. Fold in half the short way again and cut from the folded edge along the centre crease to the next fold.
3. Unfold, fold the long way with the printing outside, and push the two ends together so the cut opens into a diamond.
4. Keep pushing until it makes a plus shape, then wrap the pages around so the front cover is on top.

### Folding the 16-page zine

The sheet prints portrait, as a 4 × 4 grid. Rows one and three are upside down.

```
┌───────┬───────┬───────┬───────┐
│   4   │   3   │   2   │   1   │   (upside down)
├───────┼━━━━━━━┷━━━━━━━┼───────┤
│   5   │   6   ┃ BACK  │ FRONT │
├━━━━━━━┼───────╂───────┼━━━━━━━┤   ━ ┃ cut
│   8   │   7   ┃  14   │  13   │   (upside down)
├───────┼━━━━━━━┯━━━━━━━┼───────┤
│   9   │  10   │  11   │  12   │
└───────┴───────┴───────┴───────┘
```

1. Crease a 4 × 4 grid: fold in half and in half again, in both directions. Unfold flat.
2. Cut the red lines: an I shape in the middle, plus one panel in from each side along the centre line.
3. Fold the top row back behind the second row, and the third row back behind the bottom row, printing outside. You now have two strips joined in the middle.
4. Fold each strip like an 8-page zine. The top one runs front cover to page 6, the bottom one pages 7 to 14.
5. Fold the bottom booklet up behind the top one so it tucks in front of the back cover.

The 16-page layout was worked out for this app and is less common than the 8-page fold. Try it on a blank sheet with the page labels printed before committing photos and ink.

## Documents

Zines are saved as `.zine` packages: a `zine.json` file describing the layout and an `images` folder holding the photos. Photos are copied into the document when you add them, so a `.zine` file is self-contained.

Opening a document is bounded: layout values are clamped to sane ranges, and images that are oversized, unreadable or not used by the layout are skipped. A damaged or hand-edited `.zine` should open with gaps, not hang the app.

## Project layout

| File | What it holds |
| --- | --- |
| `ZineMaker/Model.swift` | Data model, formats, imposition (which page goes in which panel), tone maths |
| `ZineMaker/SheetView.swift` | The print sheet, reading-order view, fold and cut guides |
| `ZineMaker/PanelView.swift` | One page: photo cells, text and QR overlays, gestures, drag and drop |
| `ZineMaker/InspectorView.swift` | The inspector sidebar |
| `ZineMaker/ContentView.swift` | Main window and toolbar |
| `ZineMaker/PreviewView.swift` | The flip-through preview |
| `ZineMaker/Printing.swift` | PDF rendering, printing, printer paper sizes |
| `ZineMaker/ImageStore.swift` | Photo import, storage and tone-adjusted copies |
| `ZineMaker/QRCode.swift` | QR code generation as vector shapes |
| `ZineMaker/ZineDocument.swift` | Reading and writing `.zine` packages |
| `ZineMaker/Limits.swift` | Limits applied to a document and its images as it is opened |

## License

MIT. See [LICENSE](LICENSE).
