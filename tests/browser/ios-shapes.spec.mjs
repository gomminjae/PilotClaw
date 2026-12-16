import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("SwiftUI draws rounded fills and strokes, and clips the composed image", async ({ page }) => {
  await openPreview(page, page.getByText("Shape samples", { exact: true }));

  const points = [
    [105, 131], [160, 131], [160, 147],
    [113, 199], [206, 199], [160, 222], [206, 244],
    [160, 259], [160, 270],
  ];
  const navy = [0, 0, 128];
  const yellow = [255, 255, 0];
  const red = [255, 0, 0];
  const expected = [navy, yellow, red, navy, navy, null, red, yellow, red];
  await expect.poll(async () => {
    const pixels = await canvasPixels(page, points);

    // Compare solid-color samples directly. JPEG decoding can round individual channels.
    return pixels.map((pixel, index) => {
      const color = expected[index];
      if (color === null) {
        const [r, g, b] = pixel;
        return r < 55 && g > 170 && b < 75 ? "matches" : pixel;
      }
      return pixel.every((channel, i) => Math.abs(channel - color[i]) < 3) ? "matches" : pixel;
    });
  }).toEqual(points.map(() => "matches"));
});

test.describe("Retina display", () => {
  test.use({ deviceScaleFactor: 2 });

  test("rasterizes the edge of a 2.5-point border at half-point intervals", async ({ page }) => {
    await openPreview(page, page.getByText("Shape samples", { exact: true }));

    const canvas = page.locator("#preview");
    await expect(canvas).toHaveAttribute("width", "640");
    await expect(canvas).toHaveAttribute("height", "840");
    expect(await canvas.boundingBox()).toMatchObject({ width: 320, height: 420 });
    const points = Array.from({ length: 16 }, (_, pixel) => [160, 256.25 + pixel / 2]);
    const pixels = await canvasPixels(page, points);
    const yellow = pixels.filter(([r, g, b]) => r === 255 && g === 255 && b === 0);
    expect(yellow).toHaveLength(5);
  });
});
