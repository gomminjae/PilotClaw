import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("exports an unannotated SwiftUI app backed by a main-actor model", async ({ page }) => {
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  const increment = page.getByRole("button", { name: "Increment", exact: true });
  await openPreview(page, increment, "/");
  await expect(page.getByText("Count: 0", { exact: true })).toBeVisible();
  await increment.click();
  await expect(page.getByText("Count: 1", { exact: true })).toBeVisible();
  await increment.click();
  await expect(page.getByText("Count: 2", { exact: true })).toBeVisible();
  expect(errors).toEqual([]);
});
