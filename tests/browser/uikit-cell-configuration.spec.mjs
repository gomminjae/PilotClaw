import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("shows list and SwiftUI hosting configurations and reconfigures recycled cells", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const list = button("List title, List subtitle");
  const hosted = button("Hosted taps 0");
  await openPreview(page, hosted);
  await expect(list).toBeInViewport();
  await expect(button("Legacy title")).toHaveCount(0);
  await expect(button("Grid item 1, Registered")).toBeInViewport();

  await hosted.click();
  await button("Hosted taps 1").focus();
  await page.keyboard.press("Enter");
  await expect(button("Hosted taps 2")).toBeVisible();

  await button("Clear content").click();
  await expect(button("Legacy title")).toBeInViewport();
  await expect(list).toHaveCount(0);
  await expect(button("Hosted taps 2")).toBeVisible();

  await button("Jump in grid").click();
  await expect(button("Grid item 27, Registered")).toBeInViewport();
  await expect(button("Grid item 1, Registered")).toHaveCount(0);
});
