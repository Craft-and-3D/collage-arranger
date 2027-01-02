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
| `captions` | how captions look: `font`, `size` (5 to 36), `align`, `dir`, `color` (§5), and `fill`, the color behind them (`#rrggbb`, or empty for none) | `noto-sans`, 9, `center`, `auto`, `#333333`, none |

A **layout** is one of:

| `mode` | What it does | Other settings |
|---|---|---|
| `masonry` | columns that fill the sheet | `perPage` 1 to 100 (9), `strips` = columns, 1 to 10, 0 = automatic (0) |
| `justified` | rows that fill the sheet | `perPage`, `strips` = rows |
| `grid` | equal cells in rows | `perPage`, `strips` = columns |
| `lanes` | columns of whole photos, nothing cropped | `perPage`, `strips` = columns |
| `places` | a set arrangement from `layouts.json` | `places` = its `id` |

An **item** is a photo or a text block.

- A photo has its shape `r` (width ÷ height as shown, after its EXIF orientation), its crop `zoom` (1 to 4, default 1), `x` and `y` (0 to 1, default 0.5), a `caption` (up to 1,000 characters, default none), which looks as `captions` says or has a look of its own, and `frame` (§6).
- A text block has 1 to 50 `blocks` of text (§5, up to 5,000 characters together), `fit` (`shrink` or `cut`), `fill` (`#rrggbb`, or empty for none, the default) and `border` (§5, default none). For layout its shape is `r` = 1.5. A text block with no text keeps its place empty.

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

1. Break the caption (§5) to width `w` at its own size. It needs 1.5 mm + 1.3 × size for each line.
2. Captioned photos on the sheet whose boxes have the same top and height (within 0.01 mm) all take the largest need among them, so their captions line up, as with CSS `subgrid`.
3. The caption takes that, but never more than 0.4 × `h`. The photo's box is what is left above it. In `lanes` the photo's box also narrows to `its new height × r`, centered, so the photo stays whole.
4. The caption's own box is the bottom part less 1.5 mm at its top. Its text is fitted to that box (§5) with `shrink`, and starts at the top.

A caption with a `fill` has 1.5 mm around its text on every side: in step 1 it is broken to `w` − 3 mm and needs 1.5 mm more, and in step 4 its text goes in the bottom part less 1.5 mm on each side. The color covers the whole bottom part, so it touches the photo. Where `w` is under 15 mm, `w / 10` takes the place of the 1.5 mm at the left and right.

## 4. Crop

A photo covers its box. Its full drawn size is `W = max(w, h × r) × zoom`, `H = W / r`, placed at `((w − W) × x, (h − H) × y)` inside the box, and clipped to it.

## 5. Text

**A block** of text has

- `kind`: `h1`, `h2`, `h3` or `p`. It says what the block is (the HTML export uses those elements); it doesn't change how it looks.
- `font`, `size` (6 to 200 points), `align` (`left`, `center`, `right`), `dir` (`auto`, `ltr`, `rtl`), `color`: one of each for the whole block.
- `runs`, up to 200: pieces of `text`, each `bold` or not, `italic` or not, and with a `color` of its own or the block's. A line end in the text starts a new line in the same block.

A caption is one block without a `kind`.

**Fonts.** `fonts.json` lists them. Those under `fonts` are open Google fonts whose files are in `fonts/` (`file` + `-Regular`, `-Bold` and, with `italics`, `-Italic` and `-BoldItalic`). Both apps carry them, so lines break the same everywhere. Those under `mac` come with macOS, and only the Mac app uses them; everywhere else the font named by `like` takes their place, the project keeps the choice, and the app says so. They are never put in the HTML export, which names the Mac font and carries the one `like` it. Italic in a font without italics is the upright slanted by 0.25.

**Where a character comes from**: the first of these that has it, in the same style.

1. The font.
2. The `fallback` font of its `group`.
3. The `scripts` whose `covers` has it. They are more files of Noto Sans, one for each script, with regular and bold. Those with a `region` are for Chinese, Japanese and Korean, and the text says which goes first: `JP` when it has kana (U+3040 to U+30FF), else `KR` when it has Hangul (U+AC00 to U+D7A3), else `TC` when it has one of the characters in `traditional`, else `SC`. The others follow in the order `SC`, `TC`, `JP`, `KR`. The text is the whole block, or the whole caption.

One that isn't there either counts as 1 em, and is drawn with a system font. A zero width joiner or non-joiner (U+200C, U+200D) after a character from a script with `shaping` comes from that script's file too. An app loads a script's file only for text that needs it.

**Width** of a run = the sum of its characters' advances in the font (`hmtx`), with no kerning and no ligatures. A character is a Unicode code point. In a script with `shaping`, letters change with their neighbors, so neighboring letters from the same file and in the same weight and slant are shaped together with OpenType (the features that are on by default, without `kern`, `liga` and `clig`), and the advances of what comes out count. Digits are not letters here. `word`: as many as stand together, `cluster`: one cluster. A cluster is a character with those after it, up to the next one that is not a combining mark (category M), not U+200C or U+200D, not Thai or Lao *am* (U+0E33, U+0EB3), not right before a Burmese *asat* (U+103A), and that doesn't follow a joiner (U+094D, 09CD, 0A4D, 0ACD, 0B4D, 0BCD, 0C4D, 0CCD, 0D4D, 0DCA, 1039, 17D2) or a Thai or Lao vowel written first (U+0E40 to 0E44, 0EC0 to 0EC4).

**Breaking** to a width: turn `\r\n` and `\r` into `\n` and tabs into spaces. Each `\n` ends a paragraph; an empty paragraph is an empty line. In a paragraph, words are what stands between spaces; runs of spaces count as one (the first), and spaces at the ends are dropped. A word also ends, with no space, next to a wide character (U+2E80 to 2FDF, 3000 to 30FF, 3105 to 312F, 31A0 to 9FFF, F900 to FAFF, FE30 to FE4F, FF00 to FFEF) and between two clusters of a script whose `shaping` is `cluster`. It doesn't end before a combining mark or one of ``` 、。，．・：；？！）］｝〕〉》」』】〙〗〟ー々ゝゞヽヾぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮヵヶ…‥,.:;!?)]}”’%ๆฯໆຯ၊။។៕ ```, or after one of ``` （［｛〔〈《「『【〘〖〝([{“‘ ```. A style can change inside a word without ending it. Put words on a line while it fits (within 0.001 mm), then start the next. A word wider than a whole line starts on a line of its own, is broken before the first character that doesn't fit (a line has at least one character), and what is left goes on as a word. Shaped letters are broken only between clusters, and both parts are shaped again.

**Placing**: in each block lines are 1.3 × its size apart, and the baseline is 0.35 × size below the middle of its line. Before every block but the first there is a space of 0.5 × its size. Lines are aligned left, center or right whatever their direction. With `dir` `auto` every line of a paragraph runs in the direction of the paragraph's first letter.

**Order**: each line is drawn in the order of the Unicode Bidirectional Algorithm (UAX #9), on its own, with the paragraph's direction as its base: times, phone numbers and amounts keep their order in a right-to-left line. Styles don't change the order. `fixtures/text-order.json` has lines to check with.

**Fitting** to a box `w` × `h`. Text never leaves its box. Let `S` be the largest size among the blocks.

- `shrink`: use the largest `s` of `S`, `S − 0.5`, `S − 1`, … that is at least 4 and whose lines fit in `h` (within 0.001 mm), with every block's size times `s / S`. When none fits, use the smallest and cut.
- `cut`: use the sizes as they are and cut.

To cut, leave out the first line that ends below the box and all after it, but never the first line.

**A text block** is fitted to its place less padding on each side: the smallest of 3 mm, `w / 10` and `h / 10`. The lines together are centered in the height. `fill` colors the whole box, to the outer edge of the border. Nothing is drawn outside the box.

**A border** belongs to a text block only. It has

- `width`: 0 to 10 mm. 0 draws no line, and the corners still shape the `fill`.
- `style`: `solid`, `dashed`, `dotted` or `double`.
- `color`: `#rrggbb`.
- `corner`: `square`, `round`, `squircle`, `bevel`, `scoop` or `notch`, the keywords of CSS `corner-shape`, the same at all four corners.
- `radius`: 0 to 100 mm, the size of the corners, as CSS `border-radius`. It has no effect with `square`.

In a box whose shorter side is `s`, the line is `b` = the smaller of `width` and `s / 10`. The corners are `R` = the smaller of `radius` and `s` × the corner's *most* below.

| `corner` | Most | `c` | Outline in the corner, an `R` × `R` square |
|---|---|---|---|
| `square` | 0 | 0 | none |
| `round` | 0.5 | 1 − 2^(−1/2) | a quarter circle |
| `squircle` | 0.5 | 1 − 2^(−1/4) | a quarter of `x⁴ + y⁴ = R⁴` |
| `bevel` | 0.4 | 1/2 | a straight line |
| `scoop` | 0.25 | 2^(−1/2) | a quarter circle around the box's corner, curving in |
| `notch` | 0.25 | 1 | the square is left out |

The line lies inside the outline and is `b` thick everywhere. The outline `d` inside the box's has its sides moved in by `d`, and its corners are

- `round`, `squircle`, `bevel`: the same shape, of size `R − d × (1 − 2^(−1/2)) / c`, or square when that is not above 0;
- `scoop`, `notch`: the same shape around the box's own corner, of size `R + d`.

With `R` = 0 every corner is square.

- `solid` fills between the outlines at 0 and `b`.
- `double` fills between those at 0 and `b / 3`, and between those at `2b / 3` and `b`.
- `dashed` has dashes `2b` long, about `b` apart. `dotted` has round dots `b` wide, about `b` apart. Both follow the outline at `b / 2`, `b` wide. With square corners each side is on its own: `n = floor((L + b) / 3b + 0.5)` dashes on a side `L` long, the first and last touching the ends of the box, or `floor((L − b) / 2b + 0.5)` equal steps from the dot in one corner to the dot in the next. Else the whole outline, `L` long, has `floor(L / 3b + 0.5)` dashes or `floor(L / 2b + 0.5)` dots, evenly, from the start of the top side and clockwise.

The text's padding with a border is `b` + the larger of `R × c` and the padding above, so that no corner cuts into the text.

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
  "captions": { "font": "noto-sans", "size": 9, "align": "center", "dir": "auto", "color": "#333333" },
  "items": [
    { "type": "photo", "file": "photos/0001.jpg", "name": "Beach.jpg", "zoom": 1, "x": 0.5, "y": 0.5, "frame": 0,
      "caption": { "runs": [ { "text": "The " }, { "text": "beach", "bold": true } ], "style": { "font": "rubik", "size": 11, "align": "left", "dir": "auto", "color": "#333333" } } },
    { "type": "text", "fit": "shrink", "fill": "", "border": { "width": 1, "style": "solid", "color": "#333333", "corner": "round", "radius": 4 }, "blocks": [
      { "kind": "h1", "font": "amatic-sc", "size": 48, "align": "center", "dir": "auto", "color": "#333333", "runs": [ { "text": "Summer", "bold": true } ] } ] }
  ],
  "dividers": { "1|masonry|9|0|21000|29700|200|600|15000": { "band1": 4.5 } }
}
```

`caption` and `frame` may be left out. A caption without styles can be just its text, `"caption": "The beach"`; `style` is there when it has a look of its own. In a run `bold`, `italic` and `color` may be left out. `border` is there only when the text has one, with all five of its settings. `fill` in `captions` or in a caption's `style` is there only when there is a color. Everything else above is required, except `alternating`, `sheets` and `dividers`.

**Version 1** files have only a `layout`, `masonry` or `justified`, and `photos` (version 2's photos without `type`) in place of `items`. They always open. A writer uses version 1 when the collage needs nothing newer: one `masonry` or `justified` layout, nothing in `alternating` or `sheets`, only photos, no captions or stills other than 0, no SVG, and the default caption style. So older copies of the app open what they can show.

**Files from before 1.1 was finished** have version 2 and, instead of `layout`, a list `layouts` of 1 to 12 that took turns: sheet `n` used `sheets[n]`, else `layouts[n mod k]`, with `k` layouts. Readers turn that into the settings above so that every sheet keeps its layout:

1. `layout` = the first. With `k` of 2 or more, `alternating` = the last one, with `every` = `k`.
2. Work out the sheets as they were, with the file's items. Each sheet without its own layout whose `n mod k` is from 1 to `k − 2` gets `layouts[n mod k]` as its own (`n` up to 499).

They also have text with one style: `text`, `font`, `bold`, `size`, `align` and `color` in place of `blocks` and `fit`. That is one `p` block with one run, and `shrink`. Their fonts are `sans` (`heebo`), `serif` (`frank-ruhl-libre`) and `hand` (`amatic-sc`), and their `captions` have only `font`, `size` and `color`, with `center` and `auto`.

Readers treat the file as untrusted: at most 500 items, 1 GB in all, 100 MB and 100 megapixels a photo, 5 MB of JSON, `sheets` only for 0 to 499. Photo paths must match `photos/` + letters, digits, `.`, `-`, `_`. Checksums must match. Values outside §1, an unknown `mode`, `type`, `font` or `places`, and text that is too long are refused. Offsets must be finite, within ±1,000. Unknown keys are ignored; another `version` is refused.

## 8. Output

- **PDF**: one page per sheet at the exact paper size. Every photo is its own image object inside its own clipping path, uncropped, so design apps can edit the crop. A JPEG is embedded as is, without its metadata (camera, place), with its color profile. Nothing is resampled unless a dpi is chosen. Text is real text with its font embedded, colors and styles included. A font file over 1 MB (the Chinese, Japanese and Korean ones) is cut down to the characters used, here and in HTML. An SVG is drawn as vectors where the app can, else as a picture at 600 dpi.
- **Image**: one PNG or JPEG per sheet at the chosen dpi.
- **HTML**: one file that needs no other file or network, and prints at the paper size, with its background colors also when the browser's own setting for printing backgrounds is off (`print-color-adjust: exact`). Borders are CSS borders with `border-radius` and `corner-shape`; the browser spaces their dashes and dots, and one without `corner-shape` shows round corners for every corner but `square`. Sheets are laid out with CSS grid (`lanes` with `display: grid-lanes` where the browser has it), text is real text in `h1`, `h2`, `h3`, `p` and `figcaption`, SVGs stay SVG and animations play, except for readers who ask for less motion.
- **AF and AI**: only Affinity and Illustrator write these. Collage Arranger gives them the PDF above and never names another format `.af` or `.ai`.
