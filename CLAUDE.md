# Collage Arranger: notes for Claude Code

- `SPEC.md` is the source of truth. Change it and `tools/make-fixtures.py` or `tools/make-sheets.py` first, then both apps. Never generate fixtures from an app, never copy code between the apps.
- This repository is public. The web app's code is private: never commit it here.
- Collage Arranger is small on purpose: drop photos, adjust, print or export. Question every new setting.
- The look follows Repeat & Crop (same author): the web app's toolbar, grouped left panel and floating pill; the Mac app's floating bar with panels.
- The colors are its own, never Repeat & Crop's green and coral (Tom): berry #8c2a63, a yellow tile in the logo, faintly pink grays. Web: the variables at the top of `style.css`; site: `site.css`; Mac: `mac/Resources/Assets.xcassets` (accent) and `Color.canvas`.
- Text is measured with the fonts in `fonts/` and no kerning, so lines break the same in both apps. Don't update a font without running `tools/make-sheets.py`.
- CI prints the Mac app's pictures and an album's exports to its log when a commit message has `[pictures]`.
- Photos never leave the device. The web app's CSP has `connect-src 'none'`; keep it. Its only outside request is the visit counter's image, as in Repeat & Crop.
- Exported PDFs keep photos uncropped, as separate objects, not resampled, without their EXIF data.
- Never call a file `.ai` or `.af` that Illustrator or Affinity didn't write.
- Text is US English.
- The website is live from `site/` on `main`: a merge publishes it. Ask Tom before a release or the Homebrew cask. Until the first release, `data-mac="soon"` in `site/*.html` hides the Mac downloads; `mac/release.sh` takes it out.
- The docs (`site/docs.html`) follow Repeat & Crop's: parts, short sections, steps, tables, and a picture where it shows what the words say. Their pictures are in `site/assets/docs`, light and dark, of the sample collages in `tools/docs` (drawings, English text, never anyone's photos). After a change to an app's look, remake them under the same names: `tools/docs/web-pictures.cjs URL` and `web-pictures.py` for the web app; `[docs pictures]` in a commit message, then `tools/docs/mac-pictures.py RUN`, for the Mac app.
