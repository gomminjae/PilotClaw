import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("readers receive their laid-out size and position and keep child state until unmounted", async ({ page }) => {
  const resize = page.getByRole("button", { name: "Resize", exact: true });
  const text = (value) => page.getByText(value, { exact: true });
  await openPreview(page, resize, "/?app=ios&width=320&height=420");
  await expect(text("Outer 140x80 @106,58")).toBeVisible();
  await expect(text("Inner 52x16 @113,111")).toBeVisible();
  await expect(text("Ideal 10x10 @16,170")).toBeVisible();
  await expect(text("Background 154x22")).toBeVisible();
  await expect(text("Horizontal 10x24 @16,260 inset 6")).toBeAttached();
  await expect(text("Invalid local frame")).toHaveCount(0);

  await page.getByRole("button", { name: "Child count 0", exact: true }).click();
  await resize.click();
  await expect(text("Outer 180x80 @66,58")).toBeVisible();
  await expect(text("Inner 52x16 @73,111")).toBeVisible();
  await expect(page.getByRole("button", { name: "Child count 1", exact: true })).toBeVisible();

  const scroll = page.locator('.scroll-viewport[data-axis="vertical"]');
  await expect(text("Scroll 240x10 @16,192")).toBeAttached();
  await scroll.evaluate((element) => { element.scrollTop = 30; });
  await expect(text("Scroll 240x10 @16,162")).toBeAttached();

  await page.getByRole("button", { name: "Unmount", exact: true }).click();
  await expect(page.getByText(/^Outer /)).toHaveCount(0);
  await expect(page.getByText(/^Inner /)).toHaveCount(0);
  await page.getByRole("button", { name: "Remount", exact: true }).click();
  await expect(text("Outer 180x80 @66,58")).toBeVisible();
  await expect(page.getByRole("button", { name: "Child count 0", exact: true })).toBeVisible();
  await expect(text("Scroll 240x10 @16,162")).toBeAttached();
  await expect(page.getByText(/^Preview failed:/)).toHaveCount(0);
});
