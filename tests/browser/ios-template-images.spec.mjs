import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("template images share an alpha mask and keep original image pixels", async ({ page }) => {
  await page.emulateMedia({ colorScheme: "light" });
  await page.addInitScript(() => {
    const createTexture = GPUDevice.prototype.createTexture;
    window.createdTextures = [];
    GPUDevice.prototype.createTexture = function (descriptor) {
      window.createdTextures.push(descriptor.label);
      return createTexture.call(this, descriptor);
    };
  });
  const changeTint = page.getByRole("button", { name: "Change tint" });
  await openPreview(page, changeTint, "/");
  await expect(page.getByRole("button", { name: "Hidden image button" })).toHaveCount(0);

  const background = [40, 80, 120];
  const original = [240, 24, 40];
  const blue = [0, 0, 255];
  const green = [0, 255, 0];
  const firstRow = [64, 128, 192, 256].flatMap((x) => [-16, 0, 16].map((dx) => [x + dx, 164]));
  const check = async (points, expected) => {
    await expect.poll(async () => {
      const pixels = await canvasPixels(page, points);
      return pixels.map((rgb, i) => rgb.every((channel, j) => Math.abs(channel - expected[i][j]) <= 3));
    }).toEqual(expected.map(() => true));
  };
  const halfOriginal = [140, 52, 80];
  await check(firstRow, [
    background, blue, [20, 40, 188],
    background, [20, 168, 60], [30, 124, 90],
    background, original, halfOriginal,
    background, original, halfOriginal,
  ]);
  const secondRow = [56, 64, 72, 80, 128, 192, 208].map((x) => [x, 200]);
  await check(secondRow, [background, [0, 0, 0], [20, 40, 60], background, background, original, halfOriginal]);
  await page.emulateMedia({ colorScheme: "dark" });
  await check([[64, 200], [72, 200]], [[255, 255, 255], [148, 168, 188]]);

  const textureCount = () => page.evaluate(() => window.createdTextures.length);
  const textureCountBeforeChanges = await textureCount();
  for (let frame = 0; frame < 6; frame++) {
    await changeTint.click();
    await check([[64, 164], [128, 164]], frame % 2 === 0 ? [green, blue] : [blue, [20, 168, 60]]);
  }
  expect(await textureCount()).toBe(textureCountBeforeChanges);
  expect(await page.evaluate(() => window.createdTextures.filter((label) => label === "Resources/template-mask.png")))
    .toEqual(["Resources/template-mask.png"]);
});
