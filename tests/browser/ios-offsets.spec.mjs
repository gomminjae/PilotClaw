import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("circle geometry matches SwiftUI and offsets move pixels and input without reflow", async ({ page }) => {
  const shift = page.getByRole("button", { name: "Shift", exact: true });
  await openPreview(page, shift);

  const points = [
    [115, 162], [170, 170], [100, 162], [200, 162],
    [112, 210], [134, 210], [144, 210], [208, 210], [178, 210],
  ];
  const red = [255, 0, 0];
  const blue = [0, 0, 255];
  const green = [0, 255, 0];
  const yellow = [255, 255, 0];
  const staticPixels = [blue, green, blue, yellow, blue, red, blue];
  await expect.poll(() => canvasPixels(page, points)).toEqual([red, blue, ...staticPixels]);

  const original = await shift.boundingBox();
  const canvas = await page.locator("#preview").boundingBox();
  await shift.click();
  const moveBack = page.getByRole("button", { name: "Return", exact: true });
  await expect(moveBack).toBeVisible();
  await expect.poll(() => canvasPixels(page, points)).toEqual([blue, red, ...staticPixels]);

  const moved = await moveBack.boundingBox();
  expect(moved.x - original.x).toBeCloseTo(28 * canvas.width / 320);
  expect(moved.y).toBe(original.y);
  expect(moved.width).toBe(original.width);
  await page.mouse.click(original.x + 4, original.y + original.height / 2);
  await expect(moveBack).toBeVisible();
  await page.mouse.click(moved.x + moved.width - 4, moved.y + moved.height / 2);
  await expect(shift).toBeVisible();
});
