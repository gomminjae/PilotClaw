import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("SwiftUI uses font metrics, weight, and bundled glyphs on the canvas", async ({ page }) => {
  const button = page.getByRole("button", { name: "Resize" });
  const fontResponse = page.waitForResponse((response) =>
    response.url().endsWith("/pkg/ios/fonts/0.font") && response.ok());
  await openPreview(page, button);
  const fontBytes = await (await fontResponse).body();
  const referenceWidths = await page.evaluate(async (base64) => {
    const data = Uint8Array.from(atob(base64), (byte) => byte.charCodeAt(0));
    const face = await new FontFace("PreviewReference", data).load();
    document.fonts.add(face);
    const context = new OffscreenCanvas(1, 1).getContext("2d");
    return [17, 35].map((size) => {
      context.font = `${size}px PreviewReference`;
      return context.measureText("Resize").width;
    });
  }, fontBytes.toString("base64"));

  const { red, green, gold, purple, blue, bundled, cascade, missing } = await inkBounds(page);
  expect(green.height).toBeGreaterThan(red.height * 1.8);
  expect(green.width).toBeGreaterThan(red.width * 1.8);
  expect(purple.count).toBeGreaterThan(gold.count * 1.4);
  expect(blue.width).toBeGreaterThan(100);
  expect(blue.longestGap).toBeLessThan(20);

  expect(bundled.count).toBeGreaterThan(20);
  expect(Math.abs(cascade.width - bundled.width)).toBeLessThanOrEqual(2);
  expect(Math.abs(cascade.height - bundled.height)).toBeLessThanOrEqual(2);
  expect(Math.abs(cascade.count - bundled.count)).toBeLessThan(bundled.count * 0.2);
  expect(missing.height).toBeGreaterThan(cascade.height + 4);

  const before = await button.boundingBox();
  expect(Math.abs(before.width - (referenceWidths[0] + 24))).toBeLessThan(1);
  await button.click();
  await expect.poll(async () => (await button.boundingBox()).width).toBeGreaterThan(before.width * 1.5);
  expect(Math.abs((await button.boundingBox()).width - (referenceWidths[1] + 24))).toBeLessThan(1);
});

async function inkBounds(page) {
  const screenshot = await page.locator("#preview").screenshot();
  return page.evaluate(async (base64) => {
    const image = await createImageBitmap(new Blob([
      Uint8Array.from(atob(base64), (value) => value.charCodeAt(0)),
    ], { type: "image/png" }));
    const canvas = new OffscreenCanvas(image.width, image.height);
    const ctx = canvas.getContext("2d");
    ctx.drawImage(image, 0, 0);
    const { data } = ctx.getImageData(0, 0, image.width, image.height);
    const colors = {
      red: (r, g, b) => r > 195 && g < 70 && b < 70,
      green: (r, g, b) => r < 85 && g > 215 && b < 95,
      gold: (r, g, b) => r > 195 && g > 140 && b < 80,
      purple: (r, g, b) => r > 135 && g < 90 && b > 205,
      blue: (r, g, b) => r < 74 && g > 120 && b > 235,
      bundled: (r, g, b) => r < 74 && g > 180 && b > 170 && b < 235,
      cascade: (r, g, b) => r > 200 && g < 75 && b > 140 && b < 205,
      missing: (r, g, b) => r > 200 && g > 70 && g < 130 && b < 65,
    };
    const result = {};
    for (const [name, matches] of Object.entries(colors)) {
      let left = image.width;
      let top = image.height;
      let right = -1;
      let bottom = -1;
      let count = 0;
      const columns = new Set();
      for (let i = 0; i < data.length; i += 4) {
        if (!matches(data[i], data[i + 1], data[i + 2])) continue;
        const x = (i / 4) % image.width;
        const y = Math.floor(i / 4 / image.width);
        left = Math.min(left, x);
        top = Math.min(top, y);
        right = Math.max(right, x);
        bottom = Math.max(bottom, y);
        columns.add(x);
        count++;
      }
      let gap = 0;
      let longestGap = 0;
      for (let x = left; x <= right; x++) {
        gap = columns.has(x) ? 0 : gap + 1;
        longestGap = Math.max(longestGap, gap);
      }
      result[name] = { width: right - left + 1, height: bottom - top + 1, count, longestGap };
    }
    return result;
  }, screenshot.toString("base64"));
}
