# Collage Arranger

**Drop in your photos. Print the collage.**

A small Mac app and web app that lays out photos on pages, for printing or for editing further.

- Columns (masonry), rows (justified), a grid, whole uncropped photos, or 12 set arrangements. One layout for all pages, others that alternate with it, or a different one on a single page. As many photos per page as you like, on as many pages as it takes.
- Drag the borders, swap photos, crop in place.
- Text blocks with headings and paragraphs, captions, 18 fonts, SVG pictures, and animated images that print as the still you choose.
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

`mac/release.sh X.Y.Z --dry-run` does everything up to a signed, notarized, checked zip. Without `--dry-run` it publishes: a GitHub release and the cask in Craft-and-3D/homebrew-tap. The website, [collage.tombigel.com](https://collage.tombigel.com), is published from `site/` on every push to `main` that changes it.

## Acknowledgements

Collage Arranger ships 18 font families under the [SIL Open Font License](https://openfontlicense.org): [Noto Sans](https://github.com/notofonts) with its files for other scripts (the Chinese, Japanese and Korean ones are by Adobe), [Open Sans](https://github.com/googlefonts/opensans), [Rubik](https://github.com/googlefonts/rubik), [Heebo](https://github.com/OdedEzer/heebo), [Roboto](https://github.com/googlefonts/roboto-classic), [Inter](https://github.com/rsms/inter), [Montserrat](https://github.com/JulietaUla/Montserrat), [Poppins](https://github.com/itfoundry/Poppins), [Nunito](https://github.com/googlefonts/nunito), [Arimo](https://github.com/googlefonts/arimo), [Oswald](https://github.com/googlefonts/OswaldFont), [Frank Ruhl Libre](https://github.com/fontef/frankruhllibre), [Tinos](https://github.com/googlefonts/tinos), [EB Garamond](https://github.com/octaviopardo/EBGaramond12), [Playfair](https://github.com/clauseggers/Playfair), [Cousine](https://github.com/googlefonts/cousine), [Amatic SC](https://github.com/googlefonts/AmaticSC) and [Caveat](https://github.com/googlefonts/caveat). The files hold part of each font; their licenses are beside them in `fonts/`, and in the app. The website uses two of them, Amatic SC and EB Garamond, with their licenses in `site/assets/fonts/`. It ships no third-party code or images. The Mac app uses Apple's frameworks and SF Symbols, and can use the fonts that come with macOS. The logo and the sample pictures are the project's own.

MIT License.
