import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("bordered buttons draw distinct surfaces and preserve single and composite label frames", async ({ page }) => {
  const save = page.getByRole("button", { name: "Save item", exact: true });
  const reset = page.getByRole("button", { name: "Reset changes", exact: true });
  await openPreview(page, save);

  const canvas = await page.locator("#preview").boundingBox();
  for (const button of [save, reset]) {
    const bounds = await button.boundingBox();
    expect(bounds.width * 320 / canvas.width).toBeCloseTo(160, 1);
    expect(bounds.height * 420 / canvas.height).toBeCloseTo(48, 1);
  }

  const points = [[30, 44], [30, 160], [100, 137], [30, 102]];
  const [prominent, bordered, border, disabled, ...titles] = await canvasPixels(page, [
    ...points, ...titlePoints(32), ...titlePoints(148),
  ]);
  expect(prominent).toEqual([24, 83, 181]);
  expect(bordered).toEqual([228, 238, 255]);
  expect(border).toEqual([73, 117, 183]);
  expect(disabled).toEqual([78, 90, 111]);

  const titleSize = titles.length / 2;
  expect(countMatchingPixels(titles.slice(0, titleSize), [255, 255, 255])).toBeGreaterThan(3);
  expect(countMatchingPixels(titles.slice(titleSize), [22, 65, 133])).toBeGreaterThan(3);
});

test("bordered button actions work by pointer and keyboard and skip disabled buttons", async ({ page }) => {
  const save = page.getByRole("button", { name: "Save item", exact: true });
  const reset = page.getByRole("button", { name: "Reset changes", exact: true });
  const disabled = page.getByRole("button", { name: "Unavailable", exact: true });
  const saves = (count) => page.getByText(`Saves: ${count}`, { exact: true });
  await openPreview(page, save);
  await expect(saves(0)).toBeVisible();
  await expect(disabled).toBeDisabled();

  await clickCenter(page, save);
  await expect(saves(1)).toBeVisible();
  await save.press("Enter");
  await expect(saves(2)).toBeVisible();
  await page.keyboard.press("Space");
  await expect(saves(3)).toBeVisible();

  await clickCenter(page, disabled);
  await expect(saves(3)).toBeVisible();
  await save.focus();
  await page.keyboard.press("Tab");
  await expect(reset).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(saves(0)).toBeVisible();

  await save.press("Enter");
  await expect(saves(1)).toBeVisible();
  await clickCenter(page, reset);
  await expect(saves(0)).toBeVisible();
});

function titlePoints(top) {
  return Array.from({ length: 60 }, (_, column) =>
    Array.from({ length: 12 }, (_, row) => [40 + column * 2, top + row * 2])).flat();
}

function countMatchingPixels(pixels, color) {
  return pixels.filter((pixel) => pixel.every((value, index) => Math.abs(value - color[index]) <= 8)).length;
}

async function clickCenter(page, button) {
  const { x, y, width, height } = await button.boundingBox();
  await page.mouse.click(x + width / 2, y + height / 2);
}
