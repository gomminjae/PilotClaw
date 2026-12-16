import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("routes publisher values to the mounted view and switches sources", async ({ page }) => {
  const send = page.getByRole("button", { name: "Send from both" });
  const events = (values) => page.getByText("Events: " + values, { exact: true });
  await openPreview(page, send);
  await expect(page.getByText("Ready", { exact: true })).toBeVisible();
  await expect(events("0")).toBeVisible();

  await send.click();
  await expect(events("0, 2")).toBeVisible();
  await page.getByRole("button", { name: "Use second source" }).click();
  await send.click();
  await expect(events("0, 2, 4")).toBeVisible();

  await page.getByRole("button", { name: "Send and remove listener" }).click();
  await expect(events("0, 2, 4, 6")).toBeVisible();
  await expect(page.getByText("Listening", { exact: true })).toHaveCount(0);
  await send.click();

  await page.getByRole("button", { name: "Mount listener" }).click();
  await expect(events("0, 2, 4, 6, 0")).toBeVisible();
  await send.click();
  await expect(events("0, 2, 4, 6, 0, 4")).toBeVisible();
});

test("keeps a covered navigation page subscribed", async ({ page }) => {
  const cover = page.getByRole("button", { name: "Open cover" });
  await openPreview(page, cover);
  await expect(page.getByText("Events: 0", { exact: true })).toBeVisible();
  await cover.click();
  await page.getByRole("button", { name: "Send while covered" }).click();
  await page.getByRole("button", { name: "Back", exact: true }).click();
  await expect(page.getByText("Events: 0, 8, 0", { exact: true })).toBeVisible();
});
