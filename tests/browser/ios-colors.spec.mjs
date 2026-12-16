import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("SwiftUI draws nested foregrounds and backgrounds and preserves button input", async ({ page }) => {
  const button = page.getByRole("button", { name: "Change color" });
  await openPreview(page, button);

  const before = await colors(page);
  expect(before.inset).toEqual([31, 10, 64]);
  expect(before.red).toBeGreaterThan(6);
  expect(before.blue).toBeGreaterThan(100);
  expect(before.white).toBeGreaterThan(6);
  expect(before.yellow).toBe(0);

  // The button must respond near its edge, outside the label's glyphs.
  await button.click({ position: { x: 2, y: 2 } });
  await expect(page.getByRole("button", { name: "Active" })).toBeVisible();
  await expect.poll(async () => (await colors(page)).yellow).toBeGreaterThan(6);

  const field = page.getByRole("textbox", { name: "Name" });
  await field.fill("PilotClaw");
  await expect(field).toHaveCSS("color", "rgb(255, 45, 85)");
});

async function colors(page) {
  const screenshot = await page.locator("#preview").screenshot();
  return page.evaluate(async (base64) => {
    const bytes = Uint8Array.from(atob(base64), (value) => value.charCodeAt(0));
    const image = await createImageBitmap(new Blob([bytes], { type: "image/png" }));
    const canvas = new OffscreenCanvas(image.width, image.height);
    const context = canvas.getContext("2d");
    context.drawImage(image, 0, 0);
    const data = context.getImageData(0, 0, image.width, image.height).data;
    const result = { inset: Array.from(context.getImageData(12, 12, 1, 1).data.slice(0, 3)), red: 0, blue: 0, white: 0, yellow: 0 };
    for (let i = 0; i < data.length; i += 4) {
      const r = data[i], g = data[i + 1], b = data[i + 2];
      if (r > 210 && g < 50 && b < 50) result.red++;
      if (r < 40 && g < 30 && b > 145 && b < 185) result.blue++;
      if (r > 220 && g > 220 && b > 220) result.white++;
      if (r > 225 && g > 170 && b < 75) result.yellow++;
    }
    return result;
  }, screenshot.toString("base64"));
}
