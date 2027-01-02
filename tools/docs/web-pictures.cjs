// The web app's pictures for the docs, light and dark, and the example pages: node tools/docs/web-pictures.cjs URL [NAME…]
// URL is the web app, live or a local build. Writes PNG files to $OUT (default /tmp/docs-web); then run web-pictures.py.
const { chromium } = require("playwright");
const fs = require("node:fs"), path = require("node:path");
const url = process.argv[2] ?? "https://web.collage.tombigel.com/", only = process.argv.slice(3), out = process.env.OUT ?? "/tmp/docs-web";
const SUMMER = path.join(__dirname, "Summer.collage"), ALBUM = path.join(__dirname, "Album.collage");
(async () => {
  fs.mkdirSync(out, { recursive: true });
  const browser = await chromium.launch();
  const open = async (look, file, size = { width: 1280, height: 820 }) => {
    const context = await browser.newContext({ viewport: size, deviceScaleFactor: 2, locale: "en-GB", colorScheme: look });
    context.setDefaultTimeout(8000);
    const p = await context.newPage();
    await p.route(/goatcounter/, (r) => r.abort());
    await p.goto(url); await p.check("#about-hide"); await p.click("#about-start");
    if (file) {
      await p.setInputFiles("#open", file); await p.waitForFunction(() => document.querySelectorAll("#tray li").length > 5);
      await p.fill("#doc-title", path.basename(file, ".collage")); await p.keyboard.press("Enter"); await p.evaluate(() => document.activeElement.blur());
    }
    await p.mouse.move(2, size.height - 2); await p.waitForTimeout(500);
    return p;
  };
  const mid = async (l) => { const b = await l.boundingBox(); return [b.x + b.width / 2, b.y + b.height / 2]; };
  const go = async (p, n) => { for (let i = 1; i < n; i++) await p.click('[data-key="pill:next"]'); await p.mouse.move(2, 400); await p.waitForTimeout(300); };
  // The element with some room around it, without the scrolling edge of the panel.
  const around = async (p, q, name, pad = 10) => {
    await p.locator(q).scrollIntoViewIfNeeded(); await p.waitForTimeout(150);
    const b = await p.locator(q).boundingBox();
    await p.screenshot({ path: `${out}/${name}.png`, clip: { x: Math.max(0, b.x - pad), y: b.y - pad, width: b.width + 2 * pad, height: b.height + 2 * pad } });
  };
  const set = (p, name, value) => p.locator(`[name=${name}]`).evaluate((e, v) => { e.value = v; e.dispatchEvent(new Event("input", { bubbles: true })); e.dispatchEvent(new Event("change", { bubbles: true })); }, value);
  const tall = { width: 1280, height: 1900 };
  const jobs = {
    // Example pages: paper is white in both appearances.
    async pages() {
      const p = await open("light", SUMMER), page = async (n) => { await p.mouse.move(2, 400); await p.waitForTimeout(350); await p.locator("#paper-view").screenshot({ path: `${out}/page-${n}.png` }); };
      for (const m of ["masonry", "justified", "grid", "lanes"]) { await p.check(`[name=layout][value=${m}]`, { force: true }); await page(m); }
      await p.check("[name=layout][value=masonry]", { force: true });
      await set(p, "gap", "0"); await set(p, "margin", "0"); await page("edge");
      await set(p, "gap", "6"); await set(p, "margin", "16"); await page("roomy");
      await set(p, "gap", "4"); await set(p, "margin", "10"); await set(p, "color", "#3c2233"); await page("colored");
      const q = await open("light", ALBUM);
      for (let n = 1; n <= 6; n++) { if (n > 1) await q.click('[data-key="pill:next"]'); await q.mouse.move(2, 400); await q.waitForTimeout(350); await q.locator("#paper-view").screenshot({ path: `${out}/page-album-${n}.png` }); }
    },
    async fit() {
      const p = await open("light", SUMMER); await p.locator(".tile.words").click(); await p.focus("#words"); await p.keyboard.press("Control+End");
      await p.keyboard.type(" We came home with forty-one shells, sand in everything and a boat we can’t park. Next year we go back for the lighthouse.");
      for (const f of ["shrink", "cut"]) { await p.check(`[name=fit][value=${f}]`, { force: true }); await p.focus(".tile.words"); await p.keyboard.press("Escape"); await p.evaluate(() => document.activeElement.blur()); await p.mouse.move(2, 400); await p.waitForTimeout(400); const b = await p.locator(".tile.words").boundingBox(); await p.screenshot({ path: `${out}/fit-${f}.png`, clip: { x: b.x, y: b.y, width: b.width, height: b.height - 1 } }); await p.locator(".tile.words").click(); }
    },
  };
  for (const look of ["light", "dark"]) Object.assign(jobs, {
    async [`window-${look}`]() { const p = await open(look, SUMMER); await p.screenshot({ path: `${out}/web-window-${look}.png` }); },
    async [`empty-${look}`]() { const p = await open(look); await p.screenshot({ path: `${out}/web-empty-${look}.png` }); },
    async [`export-${look}`]() { const p = await open(look, SUMMER); await p.click("#export"); await p.waitForTimeout(300); await around(p, "#export-menu", `web-export-${look}`, 24); },
    async [`moves-${look}`]() {
      const p = await open(look, SUMMER), view = async (n) => { const b = await p.locator("#paper-view").boundingBox(); await p.screenshot({ path: `${out}/web-${n}-${look}.png`, clip: { x: b.x - 60, y: b.y - 16, width: b.width + 120, height: 410 } }); };
      const e = await mid(p.locator('[data-key^="edge:"], .divider:not(.full)').nth(2)); await p.mouse.move(...e); await p.mouse.down(); await p.mouse.move(e[0], e[1] + 34, { steps: 6 }); await p.waitForTimeout(200); await view("border"); await p.mouse.up(); await p.click("#undo");
      const a = await mid(p.locator(".tile").nth(0)), b = await mid(p.locator(".tile").nth(4)); await p.mouse.move(...a); await p.mouse.down(); await p.mouse.move(b[0] - 20, b[1] - 20, { steps: 8 }); await p.waitForTimeout(250); await view("swap"); await p.keyboard.press("Escape"); await p.mouse.up();
      const q = await open(look, SUMMER); await q.locator('.tile[aria-label*="tulips"]').dblclick(); await q.locator("#crop-zoom").fill("1.6"); await q.waitForTimeout(250); const c = await q.locator("#paper-view").boundingBox(); await q.screenshot({ path: `${out}/web-crop-${look}.png`, clip: { x: c.x - 60, y: 410, width: c.width + 120, height: 410 } });
    },
    async [`layout-${look}`]() {
      const p = await open(look, ALBUM, tall); await go(p, 2);
      await p.locator("#pick-all .more").click(); await around(p, ".group:has(> #pick-all)", `web-layouts-${look}`, 8);
      await p.locator("#pick-all .more").click(); await around(p, ".group:has(> #alternating-on)", `web-alternating-${look}`, 8);
      const q = await open(look, ALBUM); await go(q, 4); await q.click("#page-button"); await q.waitForTimeout(300); await q.screenshot({ path: `${out}/web-page-${look}.png`, clip: { x: 420, y: 330, width: 740, height: 490 } });
    },
    async [`text-${look}`]() {
      const p = await open(look, ALBUM); await p.locator(".tile.words").click(); await p.waitForTimeout(300); await p.screenshot({ path: `${out}/web-text-${look}.png` });
      const q = await open(look, ALBUM, tall); await q.locator(".tile.words").click(); await q.locator("#words > *").first().click(); await q.waitForTimeout(300); await around(q, "#text-section", `web-text-panel-${look}`, 8);
      const r = await open(look, ALBUM); await go(r, 4); await r.locator(".tile").first().click(); await r.waitForTimeout(300); await r.screenshot({ path: `${out}/web-caption-${look}.png` });
    },
  });
  try { for (const [name, run] of Object.entries(jobs)) if (!only.length || only.some((o) => name.startsWith(o))) { console.log(name); await run(); for (const c of browser.contexts()) await c.close(); } }
  finally { await browser.close(); }
})().catch((e) => { console.error(e); process.exit(1); });
