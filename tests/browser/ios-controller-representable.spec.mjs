import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("SwiftUI mounts a UIKit controller, exchanges state, and tears it down once", async ({ page }) => {
  const nativeButton = page.getByRole("button", { name: /^Controller \d+$/ });
  const readLifecycle = page.getByRole("button", { name: "Read controller lifecycle", exact: true });
  await openPreview(page, nativeButton);
  await expect(nativeButton).toHaveText("Controller 0");
  expect(await nativeButton.boundingBox()).toMatchObject({ width: 116, height: 32 });
  await readLifecycle.click();
  await expect(page.getByText("Controller mounts 1, teardowns 0")).toBeVisible();

  await nativeButton.click({ position: { x: 2, y: 2 } });
  await expect(page.getByText("Controller count 1", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Increment parent", exact: true }).click();
  await expect(nativeButton).toHaveText("Controller 2");
  await page.getByRole("button", { name: "Widen", exact: true }).click();
  await expect.poll(async () => (await nativeButton.boundingBox())?.width).toBe(216);

  await page.getByRole("button", { name: "Remove controller", exact: true }).click();
  await expect(nativeButton).toHaveCount(0);
  await readLifecycle.click();
  await expect(page.getByText("Controller mounts 1, teardowns 1")).toBeVisible();
  await page.getByRole("button", { name: "Increment parent", exact: true }).click();
  await readLifecycle.click();
  await expect(page.getByText("Controller mounts 1, teardowns 1")).toBeVisible();

  await page.getByRole("button", { name: "Reinsert controller", exact: true }).click();
  await expect(nativeButton).toHaveText("Controller 3");
  await readLifecycle.click();
  await expect(page.getByText("Controller mounts 2, teardowns 1")).toBeVisible();
});

test("an embedded controller has a parent and appears again after modal dismissal", async ({ page }) => {
  const read = page.getByRole("button", { name: "Read controller appearance" });
  await openPreview(page, read, "/?app=ios&height=560");
  await read.click();
  await expect(page.getByText("Appearances 1, disappearances 0, removals 0")).toBeVisible();

  await page.getByRole("button", { name: "Present from controller" }).click();
  await expect(read).toHaveCount(0);
  await page.getByRole("button", { name: "Dismiss embedded modal" }).click();
  await read.click();
  await expect(page.getByText("Appearances 2, disappearances 1, removals 0")).toBeVisible();

  await page.getByRole("button", { name: "Remove controller" }).click();
  await read.click();
  await expect(page.getByText("Appearances 2, disappearances 2, removals 1")).toBeVisible();
});
