# Collage Arranger

**Drop in your photos. Print the collage.**

A small Mac app and web app that lays out photos on pages, for printing or for editing further.

- Columns (masonry), rows (justified), a grid, whole uncropped photos, or 12 set arrangements. One layout for all pages, others that alternate with it, or a different one on a single page. As many photos per page as you like, on as many pages as it takes.
- Drag the borders, swap photos, crop in place.
- Text blocks and captions, SVG pictures, and animated images that print as the still you choose.
- Prints at the exact sheet size. Exports PDF, JPEG, PNG and HTML.
- For Illustrator and Affinity: a PDF in which every photo is a separate, whole image inside its own crop. Only those apps can write real `.ai` and `.af` files, so you save it as one there.
- Projects (`.collage`) open in both apps.
- Free, no account. Photos never leave your device.

## What's here

The Mac app, the specification both apps follow, and the website. The web app's code is in its own, private repository, as with [Repeat & Crop](https://github.com/Craft-and-3D/RepeatAndCrop).

| Folder | What |
|---|---|
| [`SPEC.md`](SPEC.md), `layouts.json`, `fixtures/` | How collages are laid out and stored. Both apps must pass the fixtures. |
| `fonts/` | The fonts both apps carry. |
| `mac/` | The Mac app: SwiftUI, built with `swiftc`, no Xcode project. macOS 14 or later. |
| `site/` | The homepage and docs. |
| `packaging/` | The Homebrew cask, filled in by `mac/release.sh`. |

## Build and test

```bash
mac/Tests/run.sh               # Mac tests
mac/build.sh                   # build and install to ~/Applications
python3 tools/make-fixtures.py # fixtures, from the spec
python3 tools/make-sheets.py   # fixtures for layouts, text and projects (needs fonttools)
```

## Release

`mac/release.sh X.Y.Z --dry-run` does everything up to a signed, notarized, checked zip. Without `--dry-run` it publishes: a GitHub release and the cask in Craft-and-3D/homebrew-tap. The website is published by running the `pages` workflow by hand.

## Acknowledgements

Collage Arranger ships three fonts under the [SIL Open Font License](https://openfontlicense.org): [Heebo](https://github.com/OdedEzer/heebo), [Frank Ruhl Libre](https://github.com/fontef/frankruhllibre) and [Amatic SC](https://github.com/googlefonts/AmaticSC). Their licenses are beside them in `fonts/`, and in the app. It ships no third-party code or images. The Mac app uses Apple's frameworks and SF Symbols. The logo and the sample pictures are the project's own.

MIT License.
