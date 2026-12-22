import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("UIKit tab controllers keep each screen and accept programmatic selection", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const status = (name) => page.getByText(name, { exact: true });
  await openPreview(page, button("Library"));
  await expect(status("Library items 0, appearances 1")).toBeVisible();
  await button("Add item").click();
  await expect(status("Library items 1, appearances 1")).toBeVisible();
  await button("Select queue").click();
  await expect(status("Queue items 0, appearances 1")).toBeVisible();
  await button("Add item").click();
  await button("Library").click();
  await expect(status("Library items 1, appearances 2")).toBeVisible();
  await button("Queue").focus();
  await page.keyboard.press("Enter");
  await expect(status("Queue items 1, appearances 2")).toBeVisible();
});
