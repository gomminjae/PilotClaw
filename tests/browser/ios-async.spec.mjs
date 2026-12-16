import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("Swift tasks refresh the browser after launch and navigate after a suspended check", async ({ page }) => {
  const openItem = page.getByRole("button", { name: "Open item", exact: true });
  await openPreview(page, openItem);
  await expect(page.getByText("Ready", { exact: true })).toBeAttached();

  await page.getByRole("button", { name: "Delayed count: 0", exact: true }).click();
  await expect(page.getByRole("button", { name: "Delayed count: 1", exact: true })).toBeVisible();

  await openItem.click();
  await expect(page.getByText("Checking", { exact: true })).toBeAttached();
  await expect(page.getByText("Item 27", { exact: true })).toBeAttached();
  await expect(openItem).toHaveCount(0);
  await page.getByRole("button", { name: "Back", exact: true }).press("Enter");
  await expect(openItem).toBeFocused();
  await expect(page.getByText("Ready", { exact: true })).toBeAttached();
});

test("cancelling a suspended task leaves the original page available", async ({ page }) => {
  const openItem = page.getByRole("button", { name: "Open item", exact: true });
  await openPreview(page, openItem);
  await expect(page.getByText("Ready", { exact: true })).toBeAttached();
  await openItem.click();
  await expect(page.getByText("Checking", { exact: true })).toBeAttached();
  await page.getByRole("button", { name: "Cancel check", exact: true }).click();
  await expect(page.getByText("Cancelled", { exact: true })).toBeAttached();

  // Let the original sleep's host timer expire before starting the next request.
  await page.waitForTimeout(950);
  await expect(page.getByText("Item 27", { exact: true })).toHaveCount(0);
  await expect(page.getByText("Cancelled", { exact: true })).toBeAttached();
  await openItem.click();
  await expect(page.getByText("Item 27", { exact: true })).toBeAttached();
});
