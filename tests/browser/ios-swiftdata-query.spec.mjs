import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("updates a filtered and sorted SwiftData query as views change its model context", async ({ page }, info) => {
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  const empty = page.getByText("No items", { exact: true });
  await openPreview(page, empty, path);
  await page.getByRole("button", { name: "Add Grapes" }).click();
  await expect(page.getByText("Grapes", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Add Apple" }).click();
  await expect(page.getByText("Apple · Grapes", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Archive first" }).click();
  await expect(page.getByText("Grapes", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Delete first" }).click();
  await expect(empty).toBeVisible();
});
