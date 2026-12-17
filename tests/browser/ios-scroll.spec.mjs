import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("nested carousels scroll independently and preserve offsets on navigation", async ({ page }) => {
  const first = page.getByRole("button", { name: "Featured 1", exact: true });
  const seventh = page.getByRole("button", { name: "Featured 7", exact: true });
  const detail = page.getByRole("button", { name: "Open details", exact: true });
  const feed = page.locator("#scroll-viewport");
  const carousels = feed.locator('.scroll-viewport[data-axis="horizontal"]');
  const featured = carousels.nth(0);
  const recent = carousels.nth(1);
  await openPreview(page, first);
  await expect(carousels).toHaveCount(2);
  await expect(seventh).not.toBeInViewport();

  await featured.hover();
  await page.mouse.wheel(620, 0);
  await expect(seventh).toBeInViewport();
  await expect(first).not.toBeInViewport();
  expect(await recent.evaluate((element) => element.scrollLeft)).toBe(0);
  expect(await feed.evaluate((element) => element.scrollTop)).toBe(0);
  await seventh.click();
  await expect(page.getByText("Selected Featured 7", { exact: true })).toBeVisible();

  await featured.hover();
  await page.mouse.wheel(0, 145);
  await expect.poll(() => feed.evaluate((element) => element.scrollTop)).toBeGreaterThan(0);
  await recent.hover();
  await page.mouse.wheel(390, 0);
  const recentFive = page.getByRole("button", { name: "Recent 5", exact: true });
  await expect(recentFive).toBeInViewport();
  await recentFive.click();
  await expect(page.getByText("Selected Recent 5", { exact: true })).toBeVisible();

  const offsets = await page.locator(".scroll-viewport").evaluateAll((elements) =>
    elements.map(({ scrollLeft, scrollTop }) => [scrollLeft, scrollTop]));
  await detail.click();
  await expect(page.getByText("Collection details", { exact: true })).toBeVisible();
  await expect(carousels).toHaveCount(0);
  const details = page.locator('.scroll-viewport[data-axis="both"]');
  await details.hover();
  await page.mouse.wheel(420, 460);
  const corner = page.getByRole("button", { name: "Far corner", exact: true });
  await expect(corner).toBeInViewport();
  await corner.click();
  await expect(page.getByText("Found the corner", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Back", exact: true }).click();
  await expect.poll(() => page.locator(".scroll-viewport").evaluateAll((elements) =>
    elements.map(({ scrollLeft, scrollTop }) => [scrollLeft, scrollTop]))).toEqual(offsets);
  await expect(page.getByText("Selected Recent 5", { exact: true })).toBeVisible();
});

test("touch can swipe a carousel without scrolling its vertical parent", async ({ page }) => {
  const first = page.getByRole("button", { name: "Featured 1", exact: true });
  const feed = page.locator("#scroll-viewport");
  const featured = feed.locator('.scroll-viewport[data-axis="horizontal"]').first();
  await openPreview(page, first);
  const box = await featured.boundingBox();
  const x = box.x + box.width - 30;
  const y = box.y + box.height / 2;
  const touch = await page.context().newCDPSession(page);
  await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x, y }] });
  for (const distance of [15, 43, 75, 130]) {
    await touch.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [{ x: x - distance, y }] });
  }
  await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await expect.poll(() => featured.evaluate((element) => element.scrollLeft)).toBeGreaterThan(50);
  expect(await feed.evaluate((element) => element.scrollTop)).toBe(0);
  await expect(page.getByText("Select a card", { exact: true })).toBeVisible();
});
