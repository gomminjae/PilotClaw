import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("an App with SwiftUI preview declarations mounts and updates its WindowGroup", async ({ page }) => {
  const counter = page.getByRole("button", { name: "App counter: 0", exact: true });
  await openPreview(page, counter);
  await counter.click();
  await expect(page.getByRole("button", { name: "App counter: 1", exact: true })).toBeVisible();
  await expect(page.getByText("Preview caption", { exact: true })).toHaveCount(0);
});
