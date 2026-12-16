import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("typed navigation dispatches to the active page and restores state, focus, and scroll", async ({ page }) => {
  const item = page.getByRole("button", { name: "Open item 10", exact: true });
  await openPreview(page, item);

  const name = page.getByRole("textbox", { name: "Collection name" });
  await name.fill("Study shelf");
  await item.scrollIntoViewIfNeeded();
  const viewport = page.locator("#scroll-viewport");
  const scrollBefore = await viewport.evaluate((element) => element.scrollTop);
  expect(scrollBefore).toBeGreaterThan(0);
  await item.evaluate((button) => {
    button.focus({ preventScroll: true });
    button.click();
    button.click();
  });
  await expect(page.getByText("Item 10", { exact: true })).toBeAttached();
  await expect(name).toHaveCount(0);

  const back = page.getByRole("button", { name: "Back", exact: true });
  await expect(back).toBeFocused();
  await expect(page.getByText(/^Preview failed:/)).toHaveCount(0);
  await page.getByRole("button", { name: "Marks: 0", exact: true }).click();
  await page.getByRole("button", { name: "Open notes", exact: true }).click();
  await expect(page.getByText("Notes for item 10", { exact: true })).toBeAttached();
  await expect(back).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Marks: 1", exact: true })).toHaveCount(0);
  await page.getByRole("button", { name: "Close notes", exact: true }).click();
  await expect(page.getByRole("button", { name: "Marks: 1", exact: true })).toBeVisible();
  await back.focus();
  await page.keyboard.press("Enter");
  await expect(item).toBeFocused();
  await expect(name).toHaveValue("Study shelf");
  await expect.poll(() => viewport.evaluate((element) => element.scrollTop)).toBe(scrollBefore);

  await item.click();
  await expect(page.getByRole("button", { name: "Marks: 0", exact: true })).toBeVisible();
});

test("NavigationPath resolves destinations registered on intermediate pages", async ({ page }) => {
  const labels = page.getByRole("button", { name: "Label navigation" });
  await openPreview(page, labels);
  await labels.click();
  await page.getByRole("button", { name: "Open label path" }).click();
  const back = page.getByRole("button", { name: "Back", exact: true });
  await expect(page.getByText("Label count", { exact: true })).toBeAttached();
  await expect(page.getByText("Count: 42", { exact: true })).toBeAttached();
  await expect(page.getByText("Label: Featured", { exact: true })).toHaveCount(0);
  await back.click();
  await expect(page.getByText("Label: Featured", { exact: true })).toBeAttached();
  await back.click();
  await expect(page.getByRole("button", { name: "Open label path" })).toBeVisible();
  await expect(back).toHaveCount(0);

  await page.getByRole("button", { name: "Show local links" }).click();
  const flag = page.getByRole("button", { name: "Open a flag" });
  await flag.click();
  await expect(page.getByText("Flag on", { exact: true })).toBeAttached();
  await back.click();
  await expect(flag).toBeVisible();
});
