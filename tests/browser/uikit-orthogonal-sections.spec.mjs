import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("scrolls orthogonal sections independently, snaps groups, and restores a remounted lane", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const feed = page.locator("#scroll-viewport[data-axis=vertical]");
  const lanes = feed.locator(".scroll-viewport[data-axis=horizontal]");
  const continuous = lanes.nth(0);
  const centered = lanes.nth(1);
  const x = (lane) => lane.evaluate((element) => element.scrollLeft);
  const y = () => feed.evaluate((element) => element.scrollTop);
  await openPreview(page, button("Item 1.1"));

  await expect(lanes).toHaveCount(2);
  await expect(centered.getByRole("button", { name: "Item 2.1", exact: true })).toBeInViewport();
  const laneBounds = await centered.boundingBox();
  const itemBounds = await button("Item 2.1").boundingBox();
  expect(Math.abs(laneBounds.x + laneBounds.width / 2 - itemBounds.x - itemBounds.width / 2)).toBeLessThan(2);

  await continuous.hover();
  await page.mouse.wheel(163, 0);
  await expect.poll(() => x(continuous)).toBe(163);
  await expect.poll(() => x(centered)).toBe(0);
  await expect.poll(y).toBe(0);
  await expect(continuous.getByRole("button", { name: "Item 1.3", exact: true })).toBeInViewport();
  await continuous.getByRole("button", { name: "Item 1.3", exact: true }).click();
  await expect(page.getByText("Selected Item 1.3", { exact: true })).toBeVisible();
  await expect(continuous.getByText("Lane badge").first()).toBeVisible();

  await centered.hover();
  await page.mouse.wheel(132, 0);
  await expect.poll(() => x(centered)).toBe(156);
  await expect.poll(() => x(continuous)).toBe(163);
  await expect.poll(y).toBe(0);

  await continuous.hover();
  await page.mouse.wheel(0, 400);
  await expect.poll(y).toBeGreaterThan(300);
  await expect(lanes).toHaveCount(0);

  await button("Back to lanes").click();
  await expect(lanes).toHaveCount(2);
  await expect.poll(() => x(continuous)).toBe(163);
  await expect.poll(() => x(centered)).toBe(156);

  await button("Jump to lane item").click();
  await expect.poll(() => x(continuous)).toBe(24 * 120);
  await expect(continuous.getByRole("button", { name: "Item 1.25", exact: true })).toBeInViewport();
  await expect(continuous.getByRole("button", { name: "Item 1.1", exact: true })).toHaveCount(0);
  await expect.poll(() => x(centered)).toBe(156);
});
