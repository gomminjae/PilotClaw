import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("UIKit navigation pushes and pops retained controllers and updates its bar", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const text = (value) => page.getByText(value, { exact: true });
  const push = button("Push detail");
  await openPreview(page, push);
  await expect(text("Screen 0 appeared 1 time(s)")).toBeVisible();

  await push.click();
  await expect(text("Detail 1")).toBeVisible();
  await expect(text("Screen 1 appeared 1 time(s)")).toBeVisible();
  await button("Rename page").click();
  await expect(text("Renamed detail")).toBeVisible();
  await push.click();
  await expect(text("Detail 2")).toBeVisible();

  await button("Renamed detail").click();
  await expect(text("Screen 1 appeared 2 time(s)")).toBeVisible();
  await push.click();
  await button("Hide navigation bar").click();
  await expect(text("Detail 2")).toHaveCount(0);
  await button("Back to library").click();
  await expect(text("Screen 0 appeared 2 time(s)")).toBeVisible();
  await expect(button("Library")).toHaveCount(0);
});
