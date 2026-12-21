import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("clips vector paint and redraws transformed fills and strokes when state changes", async ({ page }, info) => {
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  const change = page.getByRole("button", { name: "Change drawing" });
  await openPreview(page, change, path);
  const first = await drawingPixels(page);

  expect(first.red.count).toBeGreaterThan(1000);
  expect(first.green.count).toBeGreaterThan(300);
  expect(first.yellow.count).toBeGreaterThan(150);
  expect(first.magenta.count).toBe(0);
  expect(first.green.center).toBeGreaterThan(first.red.center + 35);

  await change.click();
  const next = await drawingPixels(page);
  expect(next.red.count).toBe(0);
  expect(next.blue.count).toBeGreaterThan(1000);
  expect(next.blue.center).toBeCloseTo(first.red.center);
  expect(next.green.count).toBe(first.green.count);
  expect(next.yellow.count).toBe(first.yellow.count);
  expect(next.magenta.count).toBe(0);
});

async function drawingPixels(page) {
  const screenshot = await page.locator("#preview").screenshot();
  return page.evaluate(async (base64) => {
    const bytes = Uint8Array.from(atob(base64), (value) => value.charCodeAt(0));
    const image = await createImageBitmap(new Blob([bytes], { type: "image/png" }));
    const canvas = new OffscreenCanvas(image.width, image.height);
    const context = canvas.getContext("2d");
    context.drawImage(image, 0, 0);
    const { data } = context.getImageData(0, 0, image.width, image.height);
    const colors = {
      red: (r, g, b) => r > 150 && r - Math.max(g, b) > 80,
      green: (r, g, b) => g > 150 && g - Math.max(r, b) > 80,
      blue: (r, g, b) => b > 150 && b - Math.max(r, g) > 80,
      yellow: (r, g, b) => Math.min(r, g) > 170 && b < 90,
      magenta: (r, g, b) => Math.min(r, b) > 170 && g < 90,
    };
    return Object.fromEntries(Object.entries(colors).map(([color, matches]) => {
      let count = 0;
      let x = 0;
      for (let offset = 0; offset < data.length; offset += 4) {
        if (!matches(data[offset], data[offset + 1], data[offset + 2])) continue;
        count++;
        x += (offset / 4) % image.width;
      }
      return [color, { count, center: count ? x / count : 0 }];
    }));
  }, screenshot.toString("base64"));
}
