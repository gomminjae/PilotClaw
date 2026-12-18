import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("SwiftUI List scrolls to interactive rows and retains row state", async ({ page }) => {
  const width = 350;
  const row = (number, taps) => page.getByRole("button", { name: `Row ${number}: ${taps}`, exact: true });
  const first = row(1, 0);
  const viewport = page.locator('#scroll-viewport[data-axis="vertical"]');
  const scrollTop = () => viewport.evaluate((element) => element.scrollTop);

  await openPreview(page, first, `/?app=ios&width=${width}&height=240`);
  await expect(viewport.getByText("Row counters", { exact: true })).toBeVisible();
  await expect(first).toBeInViewport({ ratio: 1 });
  const [listBounds, rowBounds] = await Promise.all([viewport.boundingBox(), first.boundingBox()]);
  const leadingInset = (rowBounds.x - listBounds.x) * width / listBounds.width;
  expect(leadingInset).toBeCloseTo(16, 0);
  await expect(row(30, 0)).not.toBeInViewport();
  await first.click();
  await expect(row(1, 1)).toBeInViewport({ ratio: 1 });

  await viewport.hover();
  await page.mouse.wheel(0, 2000);
  await expect.poll(scrollTop).toBeGreaterThan(0);
  await expect(row(30, 0)).toBeInViewport({ ratio: 1 });
  await row(30, 0).click();
  await expect(row(30, 1)).toBeInViewport({ ratio: 1 });
  await expect(row(1, 1)).not.toBeInViewport();

  await viewport.hover();
  await page.mouse.wheel(0, -2000);
  await expect.poll(scrollTop).toBe(0);
  await expect(row(1, 1)).toBeInViewport({ ratio: 1 });
});
