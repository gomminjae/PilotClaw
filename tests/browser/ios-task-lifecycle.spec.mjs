import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("reconciles SwiftUI tasks with their keys and the visible page", async ({ page }) => {
  await openPreview(page, page.getByText("Started: [1]", { exact: true }));
  await expect(page.getByText("Visibility: 1, 0")).toBeVisible();
  await expect(page.getByText("Unkeyed: 1, 0")).toBeVisible();

  await page.getByRole("button", { name: "Refresh label 0" }).click();
  await expect(page.getByRole("button", { name: "Refresh label 1" })).toBeVisible();
  await expect(page.getByText("Started: [1]", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "Change request" }).click();
  await expect(page.getByText("Started: [1, 2]")).toBeVisible();
  await expect(page.getByText("Cancelled: [1]", { exact: true })).toBeVisible();
  await expect(page.getByText("Visibility: 1, 0")).toBeVisible();
  await expect(page.getByText("Unkeyed: 1, 0")).toBeVisible();

  await page.getByRole("button", { name: "Cover" }).click();
  await expect(page.getByRole("button", { name: "Back" })).toBeVisible();
  await expect(page.getByText("Cancelled: [1, 2]")).toBeVisible();
  await expect(page.getByText("Visibility: 1, 1")).toBeVisible();
  await expect(page.getByText("Unkeyed: 1, 1")).toBeVisible();
  await expect(page.getByText("Completed: []")).toBeVisible();

  await page.getByRole("button", { name: "Back" }).click();
  await expect(page.getByText("Started: [1, 2, 2]")).toBeVisible();
  await expect(page.getByText("Visibility: 2, 1")).toBeVisible();
  await expect(page.getByText("Unkeyed: 2, 1")).toBeVisible();
  await expect(page.getByText("Completed: [2]")).toBeVisible();

  await page.getByRole("button", { name: "Refresh label 1" }).click();
  await expect(page.getByRole("button", { name: "Refresh label 2" })).toBeVisible();
  await expect(page.getByText("Started: [1, 2, 2]")).toBeVisible();
});
