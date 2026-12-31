# Collage Arranger: how a collage is laid out and stored

The Mac app (`mac/`) and the web app (in its own repository) share no code. Both follow this page, and both must pass `fixtures/layout.json`. Change this page and the fixtures first, then both apps.

Lengths are millimeters, measured from the top left of the page. Fixtures compare within 0.01 mm.

## 1. Settings

| Setting | Values | Default |
|---|---|---|
| `layout.mode` | `masonry` (columns) or `justified` (rows) | `masonry` |
| `layout.perPage` | whole number 1 to 100 | 9 |
| `layout.strips` | columns or rows, 1 to 10; 0 = automatic | 0 |
| `paper.width`, `paper.height` | 50 to 1,000 | 210 × 297 (US Letter in the US and Canada) |
| `paper.landscape` | swaps width and height | false |
| `paper.gap` | 0 to 10 | 2 |
| `paper.margin` | 0 to 20 | 6 |
| `paper.color` | `#rrggbb` | `#ffffff` |

Each photo has its shape `r` (width ÷ height as shown, after its EXIF orientation) and its crop: `zoom` (1 to 4, default 1), `x` and `y` (0 to 1, default 0.5).

## 2. Pages

Photos fill pages in order, `perPage` on each. There is always at least one page.

## 3. Layout of one page

Work in *layout space*: for `masonry` it is the page; for `justified` swap the axes, so rows become columns, and swap back at the end.

1. `W`, `H` = the page's width and height in layout space, each less twice the margin.
2. Each photo's length `a` is `1/r` for masonry, `r` for justified.
3. Strips `k` = `strips`, or when 0, `max(1, floor(sqrt(W / H × Σa) + 0.5))`; never more than the number of photos.
4. `gap` = the smallest of the setting, `W / 2k`, and `H × k / (2 × number of photos)`.
5. Deal the photos in order: each goes to the strip with the smallest total `a` (the first one on a tie).
6. `gap` = the smaller of `gap` and `H / (2 × photos in the fullest strip)`.
7. Strips share the width: each is `(W − (k − 1) × gap) / k` wide.
8. In a strip of `n` photos, the photos share the height by `a`: `(H − (n − 1) × gap) × a / Σa of the strip`.
9. Everything starts at the margin, with `gap` between neighbors.

### Dividers

Each boundary between two neighbors can be moved. Strip boundaries are `band1`, `band2`, …; boundaries inside strip `j` (from 0) are `cellj-1`, `cellj-2`, …. An offset moves the end of the item before and the start of the item after it by the same amount; the gap stays.

If the offsets of one set of boundaries (the strips, or one strip's photos) would leave any item without a positive size, ignore that whole set.

Offsets belong to one arrangement, named by this key, so they come back when the arrangement does:

`page|mode|perPage|strips|w|h|gap|margin|r1|r2|…`

where `page` counts from 0, lengths are `floor(mm × 100 + 0.5)` with the orientation applied, and each `r` on the page is `floor(r × 10000 + 0.5)`.

## 4. Crop

A photo covers its box. Its full drawn size is `W = max(w, h × r) × zoom`, `H = W / r`, placed at `((w − W) × x, (h − H) × y)` inside the box, and clipped to it.

## 5. Project file

A `.collage` file is a ZIP with `project.json` and the original photos in `photos/`. Writers store entries uncompressed. Readers also accept deflate.

```json
{
  "format": "collage", "version": 1,
  "layout": { "mode": "masonry", "perPage": 9, "strips": 0 },
  "paper": { "width": 210, "height": 297, "landscape": false, "gap": 2, "margin": 6, "color": "#ffffff" },
  "photos": [ { "file": "photos/0001.jpg", "name": "Beach.jpg", "zoom": 1, "x": 0.5, "y": 0.5 } ],
  "dividers": { "0|masonry|9|0|21000|29700|200|600|15000": { "band1": 4.5 } }
}
```

Readers treat the file as untrusted: at most 500 photos, 1 GB in all, 100 MB and 100 megapixels a photo, 5 MB of JSON. Photo paths must match `photos/` + letters, digits, `.`, `-`, `_`. Checksums must match. Numbers outside §1 are refused. Offsets must be finite, within ±1,000. Unknown keys are ignored; another `version` is refused.

## 6. Output

- **PDF**: one page per collage page at the exact paper size. Every photo is its own image object inside its own clipping path, uncropped, so design apps can edit the crop. A JPEG is embedded as is, without its metadata (camera, place), with its color profile. Nothing is resampled unless a dpi is chosen.
- **Image**: one PNG or JPEG per page at the chosen dpi.
- **HTML**: one file that needs no other file or network, and prints at the paper size.
- **AF and AI**: only Affinity and Illustrator write these. Collage Arranger gives them the PDF above and never names another format `.af` or `.ai`.
