import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

async function clickAt(page, x, y) {
  const bounds = await page.locator("#preview").boundingBox();
  await page.mouse.click(bounds.x + x * bounds.width / 320, bounds.y + y * bounds.height / 420);
}

test("SwiftUI content shapes use the measured modifier bounds for pointer input", async ({ page }) => {
  const ready = page.getByText("Ready", { exact: true });
  await openPreview(page, ready);

  await clickAt(page, 180, 40);
  await expect(ready).toBeVisible();
  await clickAt(page, 44, 40);
  await expect(page.getByText("Padded rectangle 1")).toBeVisible();
  await clickAt(page, 228, 58);
  await expect(page.getByText("Inner rectangle 2")).toBeVisible();
  await clickAt(page, 44, 100);
  await expect(page.getByText("Inner rectangle 2")).toBeVisible();
  await clickAt(page, 92, 118);
  await expect(page.getByText("Outer rectangle 3")).toBeVisible();

  // The corner still paints blue, and the point midway down the long edge
  // distinguishes a circle from an ellipse fitted to the entire rectangle.
  expect(await canvasPixels(page, [[180, 100]])).toEqual([[0, 0, 255]]);
  await clickAt(page, 180, 100);
  await clickAt(page, 190, 118);
  await expect(page.getByText("Outer rectangle 3")).toBeVisible();
  await clickAt(page, 228, 118);
  await expect(page.getByText("Circle gesture 4")).toBeVisible();
});

test("shaped controls route pointers, retain keyboard activation, and follow clipped scrolling", async ({ page }) => {
  const ready = page.getByText("Ready", { exact: true });
  await openPreview(page, ready);

  await clickAt(page, 44, 160);
  await expect(ready).toBeVisible();
  await clickAt(page, 92, 178);
  await expect(page.getByText("Label circle 1")).toBeVisible();
  await page.getByRole("button", { name: "Label circle" }).press("Enter");
  await expect(page.getByText("Label circle 2")).toBeVisible();
  await clickAt(page, 180, 160);
  await expect(page.getByText("Ordinary button 3")).toBeVisible();
  await clickAt(page, 44, 220);
  await expect(page.getByText("Underlying button 4")).toBeVisible();
  await clickAt(page, 92, 238);
  await expect(page.getByText("Overlay circle 5")).toBeVisible();
  await clickAt(page, 228, 238);
  await clickAt(page, 44, 280);
  await clickAt(page, 180, 280);
  await expect(page.getByText("Overlay circle 5")).toBeVisible();
  await clickAt(page, 92, 298);
  await expect(page.getByText("Clipped button 6")).toBeVisible();
  await clickAt(page, 228, 298);
  await expect(page.getByText("Priority gesture 7")).toBeVisible();

  const viewport = page.locator("#scroll-viewport");
  await viewport.evaluate((element) => { element.scrollTop = 100; });
  await expect.poll(() => viewport.evaluate((element) => element.scrollTop)).toBe(100);
  await clickAt(page, 160, 330);
  await clickAt(page, 120, 338);
  await expect(page.getByText("Priority gesture 7")).toBeVisible();
  await clickAt(page, 160, 338);
  await expect(page.getByText("Scrolled circle 8")).toBeVisible();
});
