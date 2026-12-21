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

test("destination links restore their source page and its scroll position", async ({ page }) => {
  const name = page.getByRole("textbox", { name: "Collection name" });
  await openPreview(page, name);
  await name.fill("Reading list");
  const link = page.getByRole("button", { name: "Open library help", exact: true });
  await link.scrollIntoViewIfNeeded();
  const viewport = page.locator("#scroll-viewport");
  const scrollBefore = await viewport.evaluate((element) => element.scrollTop);
  expect(scrollBefore).toBeGreaterThan(0);
  await link.click();
  await expect(page.getByText("Browse your collection")).toBeVisible();
  await page.getByRole("button", { name: "Back", exact: true }).click();
  await expect(link).toBeFocused();
  await expect(name).toHaveValue("Reading list");
  await expect.poll(() => viewport.evaluate((element) => element.scrollTop)).toBe(scrollBefore);
});

test("bound destinations support Back, binding changes, dismiss, and a return to value navigation", async ({ page }) => {
  const item = page.getByRole("button", { name: "Open item 1", exact: true });
  const button = (name) => page.getByRole("button", { name, exact: true });
  const back = button("Back");
  const showHelp = button("Show tool help");
  const hideHelp = button("Hide tool help");
  const select = button("Select item");
  const checks = button("Checks: 0");

  await openPreview(page, item);
  await item.click();
  await button("Marks: 0").click();
  await button("Open item tools").click();
  await button("Tool uses: 0").click();
  await showHelp.click();
  await expect(hideHelp).toBeVisible();
  await back.click();

  await showHelp.click();
  await button("Select item from help").click();
  await expect(page.getByText("Selected item 1", { exact: true })).toBeVisible();
  await checks.click();
  await button("Select next item").click();
  await expect(page.getByText("Selected item 2", { exact: true })).toBeVisible();
  await expect(checks).toBeVisible();
  await button("Clear selection").click();
  await expect(hideHelp).toBeVisible();
  await hideHelp.click();
  await expect(button("Tool uses: 1")).toBeVisible();

  await showHelp.click();
  await button("Select item from help").click();
  await button("Hide help behind selection").click();
  await expect(button("Tool uses: 1")).toBeVisible();

  await select.click();
  await expect(checks).toBeVisible();
  await back.click();
  await select.click();
  await button("Close selection").click();
  await button("Close tools").click();
  await expect(button("Marks: 1")).toBeVisible();

  await button("Open item tools").click();
  await expect(button("Tool uses: 0")).toBeVisible();
  await showHelp.click();
  await button("Select item from help").click();
  await button("Open notes from selection").click();
  await expect(page.getByText("Notes for item 1", { exact: true })).toBeVisible();
  await button("Close notes").click();
  await expect(button("Marks: 1")).toBeVisible();
  await back.click();
  await expect(item).toBeVisible();
});
