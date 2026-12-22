import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("UIKit collection views recycle grid items and support both flow directions", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const item = (section, number) => button("Item " + section + "." + number);
  const status = (value) => page.getByText(value, { exact: true });
  await openPreview(page, item(1, 1));
  await expect(status("Items requested 9")).toBeVisible();

  await item(1, 1).click();
  await expect(status("Selected 1.1")).toBeVisible();
  const vertical = page.locator('.scroll-viewport[data-axis="vertical"]');
  await vertical.hover();
  await page.mouse.wheel(0, 400);
  await expect(item(2, 10)).toBeInViewport();
  await expect(page.getByText(/Items requested \d+ · Reused cell/)).toBeVisible();

  await button("Switch scroll axis").click();
  await expect(page.locator('.scroll-viewport[data-axis="horizontal"]')).toBeVisible();
  await button("Jump to item 37").click();
  await expect(item(2, 37)).toBeInViewport();
  await item(2, 37).focus();
  await page.keyboard.press("Enter");
  await expect(status("Selected 2.37")).toBeVisible();

  await button("Reload short grid").click();
  await expect(status("Reloaded grid")).toBeVisible();
  await expect(item(2, 37)).toHaveCount(0);
  await item(1, 2).click();
  await expect(status("Selected 1.2")).toBeVisible();
});
