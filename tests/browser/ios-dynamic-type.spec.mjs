import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("scales semantic fonts and metrics while respecting view size constraints", async ({ page }, info) => {
  const path = info.project.name.endsWith("-export") ? "/?" : "/?app=ios&";
  const scalable = page.getByText("Scalable body", { exact: true });

  await openPreview(page, scalable, path);
  await expect(page.getByText("Standard caption: 12", { exact: true })).toBeVisible();
  await expect(page.getByText("Accessibility caption: 22", { exact: true })).toBeVisible();
  const original = await glyphWidths(page);

  await openPreview(page, scalable, path + "dynamicTypeSize=accessibility2");
  await expect(page.getByText("Accessibility caption: 26", { exact: true })).toBeVisible();
  await expect(page.getByText("Accessibility caption: 22", { exact: true })).toBeVisible();
  const larger = await glyphWidths(page);
  expect(original[0]).toBeGreaterThan(20);
  expect(larger[0]).toBeGreaterThan(original[0] * 1.5);
  for (const index of [1, 2]) {
    expect(original[index]).toBeGreaterThan(20);
    expect(Math.abs(larger[index] - original[index])).toBeLessThanOrEqual(2);
  }
});

async function glyphWidths(page) {
  const screenshot = await page.locator("#preview").screenshot();
  return page.evaluate(async (base64) => {
    const bytes = Uint8Array.from(atob(base64), (value) => value.charCodeAt(0));
    const image = await createImageBitmap(new Blob([bytes], { type: "image/png" }));
    const canvas = new OffscreenCanvas(image.width, image.height);
    const context = canvas.getContext("2d");
    context.drawImage(image, 0, 0);
    const { data } = context.getImageData(0, 0, image.width, image.height);
    const bounds = Array.from({ length: 3 }, () => ({ left: image.width, right: -1 }));
    for (let offset = 0; offset < data.length; offset += 4) {
      for (let channel = 0; channel < 3; channel++) {
        const other1 = data[offset + (channel + 1) % 3];
        const other2 = data[offset + (channel + 2) % 3];
        if (data[offset + channel] - Math.max(other1, other2) < 100) continue;
        const x = (offset / 4) % image.width;
        const row = bounds[channel];
        row.left = Math.min(row.left, x);
        row.right = Math.max(row.right, x);
      }
    }
    return bounds.map(({ left, right }) => Math.max(0, right - left + 1));
  }, screenshot.toString("base64"));
}
