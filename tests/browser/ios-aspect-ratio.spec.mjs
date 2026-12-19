import { expect, test } from "@playwright/test";
import { fileURLToPath } from "node:url";
import { canvasPixels, openPreview } from "./preview.mjs";

const red = ([r, g, b]) => r > 210 && g < 85 && b < 85;
const green = ([r, g, b]) => r < 85 && g > 165 && b < 85;
const blue = ([r, g, b]) => r < 85 && g < 150 && b > 210;
const white = (rgb) => rgb.every((channel) => channel > 245);

test("proposes aspect sizes to composite, stateful, and loaded image content", async ({ page }) => {
  await page.route("https://covers.pilotclaw.test/aspect-ratio", (route) => route.fulfill({
    headers: { "access-control-allow-origin": "*" },
    path: fileURLToPath(new URL("../../examples/ios-images/Resources/opaque.jpg", import.meta.url)),
  }));

  await openPreview(page, page.getByText("Aspect ratio", { exact: true }), "/?width=320&height=360");
  const checkPixels = async (...samples) => {
    await expect.poll(async () => {
      const pixels = await canvasPixels(page, samples.map(([point]) => point));
      return pixels.map((pixel, i) => samples[i][1](pixel));
    }).toEqual(samples.map(() => true));
  };
  const canvas = page.locator("#preview");
  const tap = async (x, y) => {
    const box = await canvas.boundingBox();
    await page.mouse.click(box.x + x * box.width / 320, box.y + y * box.height / 360);
  };

  // The composite fits in the center. Its red rectangle keeps the fixed blue corner.
  await checkPixels([[115, 20], blue], [[160, 40], red], [[160, 8], white]);
  // The ideal aspect ratio and the hit bounds change together while state persists.
  await checkPixels([[160, 120], green], [[107, 120], white]);
  await tap(107, 120);
  await checkPixels([[160, 120], green]);
  await tap(160, 120);
  await checkPixels([[107, 120], blue], [[160, 84], white]);
  await tap(107, 120);
  await checkPixels([[107, 120], white], [[160, 120], green]);

  // A 96-point fill exceeds each 64-point frame. Clipping only changes paint.
  await checkPixels([[54, 183], red], [[182, 183], white], [[208, 183], red]);
  await tap(54, 183);
  await tap(182, 183);
  await checkPixels([[54, 183], blue], [[182, 183], white], [[208, 183], blue]);
  // The fetched image's ideal ratio expands it beyond both sides of the square frame.
  await checkPixels([[123, 238], green], [[197, 238], green], [[110, 238], white]);
  // The flexible stack proposes a width to the fit child. Its cross-axis caps the width at 80.
  await checkPixels([[107, 288], white], [[109, 288], green], [[187, 288], green], [[189, 288], blue]);
});
