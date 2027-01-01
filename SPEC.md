# Collage Arranger: how a collage is laid out and stored

The Mac app (`mac/`, in this repository) and the web app (its own repository) share no code. Both follow this page, and both must pass the files in `fixtures/`. Change this page and the fixtures first, then both apps.

Lengths are millimeters, measured from the top left of the sheet. Font sizes are points (25.4 / 72 mm). Fixtures compare within 0.01 mm. A sheet is one page of the collage. The apps say *page* for it, and *sheet* only for the paper and its size.

## 1. Settings

| Setting | Values | Default |
|---|---|---|
| `layout` | the layout of every sheet that has no other (§2) | `masonry` |
| `alternating` | up to 8 of `every` (2 to 100) and `layout` (§2) | none |
| `sheets` | a sheet's own layout, by its number from 0 | none |
| `paper.width`, `paper.height` | 50 to 1,000 | 210 × 297 (US Letter in the US and Canada) |
| `paper.landscape` | swaps width and height | false |
| `paper.gap` | 0 to 10 | 2 |
| `paper.margin` | 0 to 20 | 6 |
| `paper.color` | `#rrggbb` | `#ffffff` |
| `captions.font` | `sans`, `serif`, `hand` (§5) | `sans` |
| `captions.size` | 5 to 36 | 9 |
| `captions.color` | `#rrggbb` | `#333333` |

A **layout** is one of:

| `mode` | What it does | Other settings |
|---|---|---|
| `masonry` | columns that fill the sheet | `perPage` 1 to 100 (9), `strips` = columns, 1 to 10, 0 = automatic (0) |
| `justified` | rows that fill the sheet | `perPage`, `strips` = rows |
| `grid` | equal cells in rows | `perPage`, `strips` = columns |
| `lanes` | columns of whole photos, nothing cropped | `perPage`, `strips` = columns |
| `places` | a set arrangement from `layouts.json` | `places` = its `id` |

An **item** is a photo or a text block.

- A photo has its shape `r` (width ÷ height as shown, after its EXIF orientation), its crop `zoom` (1 to 4, default 1), `x` and `y` (0 to 1, default 0.5), a `caption` (up to 300 characters, default none), and `frame` (§6).
- A text block has `text` (up to 5,000 characters), `font` (`sans`), `bold` (false), `size` (6 to 200, default 18), `align` (`left`, `center` or `right`, default `center`), `color` (`#333333`) and `fill` (`#rrggbb`, or empty for none, the default). For layout its shape is `r` = 1.5. A text block with no text keeps its place empty.

## 2. Sheets

Sheet `n` (from 0) uses the first of these that is there:

1. its own layout, `sheets[n]`;
2. an alternating layout: one whose `every` divides `n + 1`, so `every` 3 is the 3rd, 6th, 9th… sheet. When there are several, the one with the largest `every` wins (the rarer one), and of equal ones the last in the list;
3. `layout`.

A sheet holds `perPage` items, or as many as its `places` arrangement has. Items fill the sheets in order. There is always at least one sheet.

## 3. Layout of one sheet

### Masonry and justified

Work in *layout space*: for `masonry` it is the sheet; for `justified` swap the axes, so rows become columns, and swap back at the end.

1. `W`, `H` = the sheet's width and height in layout space, each less twice the margin.
2. Each item's length `a` is `1/r` for masonry, `r` for justified.
3. Strips `k` = `strips`, or when 0, `max(1, floor(sqrt(W / H × Σa) + 0.5))`; never more than the number of items.
4. `gap` = the smallest of the setting, `W / 2k`, and `H × k / (2 × number of items)`.
5. Deal the items in order: each goes to the strip with the smallest total `a` (the first one on a tie).
6. `gap` = the smaller of `gap` and `H / (2 × items in the fullest strip)`.
7. Strips share the width: each is `(W − (k − 1) × gap) / k` wide.
8. In a strip of `n` items, the items share the height by `a`: `(H − (n − 1) × gap) × a / Σa of the strip`.
9. Everything starts at the margin, with `gap` between neighbors.

### Grid

With `n` items, columns `c` = `strips`, or when 0, `max(1, floor(sqrt(n × w / h) + 0.5))` where `w` and `h` are the sheet's sides less twice the margin; never more than `n`. Rows `k` = `ceil(n / c)`.

Then the same steps as `justified`, except that every `a` is 1, `k` is known, and step 5 deals the items in order, `floor(n / k)` to each row and one more to each of the first `n mod k` rows.

### Lanes

`W`, `H` and `a = 1/r` are as for masonry. Try each number of lanes `k`: `strips` (never more than the number of items), or when 0, every `k` from 1 to the smaller of 10 and the number of items.

1. `gap` = the smaller of the setting and `W / 2k`.
2. Deal as in step 5 of masonry, then `gap` = the smaller of `gap` and `H / (2 × items in the fullest lane)`.
3. Lane width = the smallest of `(W − (k − 1) × gap) / k` and, for every lane of `n` items, `(H − (n − 1) × gap) / Σa of the lane`.

Use the `k` with the widest lanes (the smallest `k` within 0.000001 mm). Every item is the lane's width and `a` times that high, so photos are whole. Lanes start at the same height. The lanes together are centered on the sheet across, and by the tallest lane down. There are no dividers.

### Places

`layouts.json` draws each arrangement the way CSS `grid-template-areas` does: each string is a row, each letter a cell, and a letter that repeats is one place covering a rectangle. Items take the places in the order `a`, `b`, `c`, …

With `C` columns and `R` rows, `gap` = the smallest of the setting, `W / 2C` and `H / 2R` (`W`, `H` = the sheet less twice the margin). Columns are all `(W − (C − 1) × gap) / C` wide and rows `(H − (R − 1) × gap) / R` high. A place spans from the start of its first column and row to the end of its last. Places without an item stay empty.

### Dividers

Each boundary between two neighbors can be moved. An offset moves the end of what is before and the start of what is after by the same amount; the gap stays.

- Masonry, justified and grid: strip boundaries are `band1`, `band2`, …; boundaries inside strip `j` (from 0) are `cellj-1`, `cellj-2`, …
- Places: the boundary before column `i` (from 1) is `coli`, before row `i` is `rowi`. Moving one moves every place that starts or ends there.

If the offsets of one set of boundaries (the strips, one strip's items, the columns, the rows) would leave anything in that set without a positive size, ignore that whole set.

Offsets belong to one arrangement, named by this key, so they come back when the arrangement does:

`page|mode|perPage|strips|w|h|gap|margin|r1|r2|…`

where `page` counts from 0, lengths are `floor(mm × 100 + 0.5)` with the orientation applied, and each `r` on the sheet is `floor(r × 10000 + 0.5)`. For `places`, `mode` is `places:` + the id, `perPage` is the number of places and `strips` is 0.

### Captions

A photo with a caption gives up the bottom of its box. In a box `w` wide and `h` high:

1. Break the caption (§5) to width `w`, in the caption font, regular, at the caption size. It needs 1.5 mm + 1.3 × size for each line.
2. Captioned photos on the sheet whose boxes have the same top and height (within 0.01 mm) all take the largest need among them, so their captions line up, as with CSS `subgrid`.
3. The caption takes that, but never more than 0.4 × `h`. The photo's box is what is left above it. In `lanes` the photo's box also narrows to `its new height × r`, centered, so the photo stays whole.
4. The caption's own box is the bottom part less 1.5 mm at its top. Its text is fitted to that box (§5), centered across, and starts at the top.

## 4. Crop

A photo covers its box. Its full drawn size is `W = max(w, h × r) × zoom`, `H = W / r`, placed at `((w − W) × x, (h − H) × y)` inside the box, and clipped to it.

## 5. Text

The fonts are the files in `fonts/`: `sans` = Heebo, `serif` = Frank Ruhl Libre, `hand` = Amatic SC, each in Regular and Bold. Both apps carry them, so lines break the same everywhere.

**Width** of a run = the sum of its characters' advances in the font (`hmtx`), with no kerning and no ligatures. A character is a Unicode code point. One that the font doesn't have counts as 1 em, and is drawn with a system font.

**Breaking** to a width: turn `\r\n` and `\r` into `\n` and tabs into spaces. Each `\n` ends a paragraph; an empty paragraph is an empty line. In a paragraph, words are what stands between spaces; runs of spaces count as one, and spaces at the ends are dropped. Put words on a line while it fits (within 0.001 mm), then start the next. A word wider than a whole line starts on a line of its own, is broken before the first character that doesn't fit (a line has at least one character), and what is left goes on as a word.

**Fitting** to a box `w` × `h`: use the largest of `size`, `size − 0.5`, `size − 1`, … that is at least 4 and whose lines, at 1.3 × size each, are no higher than `h`; when none is, use 4 and leave out the lines that don't fit, but not the first.

**Drawing**: lines are 1.3 × size apart. The baseline is 0.35 × size below the middle of its line. Each line runs in the direction of its first strong character, and is aligned left, center or right whatever its direction.

A text block's text is fitted to its box less padding on each side: the smallest of 3 mm, `w / 10` and `h / 10`. The lines together are centered in the box's height. `fill` colors the whole box. Nothing is drawn outside the box.

## 6. SVG and animated images

**SVG.** Its shape comes from `width` and `height` on the root when both are absolute lengths (no unit, `px`, `pt`, `pc`, `mm`, `cm`, `in`), else from `viewBox`. Without either it is refused, as is one over 20 MB or with a `<!DOCTYPE` that declares entities. Scripts never run and nothing outside the file is loaded.

**Animated GIF, PNG and WebP.** Print, PDF and images show one still: `frame`, counted from 0, default 0 (the last one when there are fewer). The HTML export keeps the animation. The sheet shows the still, because that is what prints.

## 7. Project file

A `.collage` file is a ZIP with `project.json` and the original photos in `photos/`. Writers store entries uncompressed. Readers also accept deflate.

```json
{
  "format": "collage", "version": 2,
  "layout": { "mode": "masonry", "perPage": 9, "strips": 0 },
  "alternating": [ { "every": 2, "layout": { "mode": "places", "places": "one" } } ],
  "sheets": { "3": { "mode": "grid", "perPage": 4, "strips": 2 } },
  "paper": { "width": 210, "height": 297, "landscape": false, "gap": 2, "margin": 6, "color": "#ffffff" },
  "captions": { "font": "sans", "size": 9, "color": "#333333" },
  "items": [
    { "type": "photo", "file": "photos/0001.jpg", "name": "Beach.jpg", "zoom": 1, "x": 0.5, "y": 0.5, "caption": "The beach", "frame": 0 },
    { "type": "text", "text": "Summer", "font": "hand", "bold": true, "size": 48, "align": "center", "color": "#333333", "fill": "" }
  ],
  "dividers": { "1|masonry|9|0|21000|29700|200|600|15000": { "band1": 4.5 } }
}
```

`caption` and `frame` may be left out. Everything else above is required, except `alternating`, `sheets` and `dividers`.

**Version 1** files have only a `layout`, `masonry` or `justified`, and `photos` (version 2's photos without `type`) in place of `items`. They always open. A writer uses version 1 when the collage needs nothing newer: one `masonry` or `justified` layout, nothing in `alternating` or `sheets`, only photos, no captions or stills other than 0, no SVG, and the default caption style. So older copies of the app open what they can show.

**Files from before 1.1 was finished** have version 2 and, instead of `layout`, a list `layouts` of 1 to 12 that took turns: sheet `n` used `sheets[n]`, else `layouts[n mod k]`, with `k` layouts. Readers turn that into the settings above so that every sheet keeps its layout:

1. `layout` = the first. With `k` of 2 or more, `alternating` = the last one, with `every` = `k`.
2. Work out the sheets as they were, with the file's items. Each sheet without its own layout whose `n mod k` is from 1 to `k − 2` gets `layouts[n mod k]` as its own (`n` up to 499).

Readers treat the file as untrusted: at most 500 items, 1 GB in all, 100 MB and 100 megapixels a photo, 5 MB of JSON, `sheets` only for 0 to 499. Photo paths must match `photos/` + letters, digits, `.`, `-`, `_`. Checksums must match. Values outside §1, an unknown `mode`, `type`, `font` or `places`, and text that is too long are refused. Offsets must be finite, within ±1,000. Unknown keys are ignored; another `version` is refused.

## 8. Output

- **PDF**: one page per sheet at the exact paper size. Every photo is its own image object inside its own clipping path, uncropped, so design apps can edit the crop. A JPEG is embedded as is, without its metadata (camera, place), with its color profile. Nothing is resampled unless a dpi is chosen. Text is real text with its font embedded. An SVG is drawn as vectors where the app can, else as a picture at 600 dpi.
- **Image**: one PNG or JPEG per sheet at the chosen dpi.
- **HTML**: one file that needs no other file or network, and prints at the paper size. Sheets are laid out with CSS grid (`lanes` with `display: grid-lanes` where the browser has it), text is real text, SVGs stay SVG and animations play, except for readers who ask for less motion.
- **AF and AI**: only Affinity and Illustrator write these. Collage Arranger gives them the PDF above and never names another format `.af` or `.ai`.
