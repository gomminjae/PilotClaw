import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("nested UIKit scroll views publish offsets and follow programmatic scrolling", async ({ page }) => {
  const feed = page.locator("#scroll-viewport");
  const cards = feed.locator('.scroll-viewport[data-axis="horizontal"]');
  const reset = page.getByRole("button", { name: "Go to first card", exact: true });
  const card = (index) => page.getByRole("button", { name: `Card ${index}`, exact: true });
  await openPreview(page, reset);
  await expect.poll(() => feed.evaluate((element) => element.scrollTop)).toBe(120);
  await expect.poll(() => cards.evaluate((element) => element.scrollLeft)).toBe(100);

  await cards.hover();
  await page.mouse.wheel(480, 0);
  await expect(card(7)).toBeInViewport();
  const horizontal = await cards.evaluate((element) => element.scrollLeft);
  expect(horizontal).toBeGreaterThan(100);
  expect(await feed.evaluate((element) => element.scrollTop)).toBe(120);
  await page.mouse.wheel(0, 48);
  await expect.poll(() => feed.evaluate((element) => element.scrollTop)).toBeGreaterThan(120);
  const vertical = await feed.evaluate((element) => element.scrollTop);
  await expect(page.getByText(`Scroll offset ${horizontal}, ${vertical}`, { exact: true })).toBeVisible();
  await card(7).click();
  await expect(page.getByText(`Card 7 at ${horizontal}, ${vertical}`, { exact: true })).toBeVisible();

  await reset.click();
  await expect.poll(() => feed.evaluate((element) => element.scrollTop)).toBe(140);
  await expect.poll(() => cards.evaluate((element) => element.scrollLeft)).toBe(0);
  await expect(page.getByText("Scroll offset 0, 140", { exact: true })).toBeVisible();
  await card(1).click();
  await expect(page.getByText("Card 1 at 0, 140", { exact: true })).toBeVisible();
});
