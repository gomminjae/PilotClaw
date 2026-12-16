import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("UIKit fits, fills, clips, and updates bundled images in Auto Layout", async ({ page }) => {
  const button = page.getByRole("button", { name: "Switch image" });
  await openPreview(page, button);

  const black = [0, 0, 0], red = [255, 0, 0], green = [0, 255, 0], blue = [0, 0, 255];
  const background = [26, 26, 26];
  expect(await pixels(page, [[38, 52], [38, 76], [138, 52], [120, 52], [100, 145], [113, 145]]))
    .toEqual([black, red, green, background, blue, background]);

  await button.click();
  const purple = [200, 35, 165], cyan = [0, 220, 235];
  await expect.poll(() => pixels(page, [[38, 76], [68, 60], [68, 100], [138, 52], [138, 36], [100, 145], [45, 185]]))
    .toEqual([black, purple, cyan, purple, background, background, cyan]);
});

async function pixels(page, points) {
  const capture = await page.locator("#preview").screenshot();
  return page.evaluate(async ({ base64, points }) => {
    const bytes = Uint8Array.from(atob(base64), (value) => value.charCodeAt(0));
    const bitmap = await createImageBitmap(new Blob([bytes], { type: "image/png" }));
    const canvas = new OffscreenCanvas(bitmap.width, bitmap.height);
    const context = canvas.getContext("2d");
    context.drawImage(bitmap, 0, 0);
    return points.map(([x, y]) => Array.from(context.getImageData(
      Math.floor(x * bitmap.width / 320), Math.floor(y * bitmap.height / 420), 1, 1,
    ).data.slice(0, 3)));
  }, { base64: capture.toString("base64"), points });
}
