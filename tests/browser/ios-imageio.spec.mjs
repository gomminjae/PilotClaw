import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("renders an ImageIO thumbnail and an oriented UIImage created from bytes", async ({ page }) => {
  const thumbnail = page.getByText("18 × 12 points", { exact: true });
  const jpeg = page.getByText("12 × 24 points", { exact: true });
  await openPreview(page, thumbnail, "/?app=ios&width=320&height=420");
  const red = ([r, g, b]) => r > 210 && g < 60 && b < 60;
  const blue = ([r, g, b]) => r < 75 && g < 130 && b > 180;
  const green = ([r, g, b]) => r < 65 && g > 180 && b < 80;

  async function expectThumbnailPixels() {
    const [left, right] = await canvasPixels(page, [[133, 54], [183, 54]]);
    expect(blue(left)).toBe(true);
    expect(red(right)).toBe(true);
  }

  await expectThumbnailPixels();
  await page.getByRole("button", { name: "Show rotated JPEG" }).click();
  await expect(jpeg).toBeVisible();
  const [top, bottom] = await canvasPixels(page, [[160, 36], [160, 82]]);
  expect(red(top)).toBe(true);
  expect(green(bottom)).toBe(true);

  await page.getByRole("button", { name: "Show invalid image" }).click();
  await expect(page.getByText("Image unavailable", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Show thumbnail" }).click();
  await expect(thumbnail).toBeVisible();
  await expectThumbnailPixels();
});
