import { test, expect } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

const blue = [0, 0, 255];
const red = [255, 0, 0];
const green = [0, 255, 0];
const yellow = [255, 255, 0];

test("reserves explicit container insets and extends only the selected edges", async ({ page }, info) => {
  const exported = info.project.name.endsWith("-export");
  const path = `/?${exported ? "" : "app=ios&"}width=320&height=420&safeArea=24,13,31,19`;
  await openPreview(page, page.getByRole("button", { name: "Show insets" }), path);
  await expect(page.getByText("Frame 13,0 307×389")).toBeVisible();
  await expect(page.getByText("Insets 0,13,31,0")).toBeVisible();
  expect(await canvasPixels(page, [[5, 100], [245, 9], [309, 155], [140, 407]]))
    .toEqual([blue, red, red, blue]);
  await page.locator("#preview").screenshot({ path: info.outputPath("edges.png") });

  await page.getByRole("button", { name: "Show insets" }).click();
  await expect(page.getByText("Frame 38,52 262×300")).toBeVisible();
  await expect(page.getByText("Insets 52,38,68,19")).toBeVisible();
  expect(await canvasPixels(page, [[100, 30], [100, 48], [100, 90], [20, 315], [280, 375], [280, 405]]))
    .toEqual([green, blue, red, yellow, green, blue]);
  await page.locator("#preview").screenshot({ path: info.outputPath("insets.png") });

  const canvas = page.locator("#preview");
  const atInset = { position: { x: 275, y: 372 } };
  await canvas.click(atInset);
  await expect(page.getByText("Inset taps: 1")).toBeVisible();
  await page.getByRole("button", { name: "Show cover" }).click();
  await expect(page.getByRole("button", { name: "Dismiss cover" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Show edges" })).toHaveCount(0);
  expect(await canvasPixels(page, [[5, 100], [275, 372]])).toEqual([[0, 0, 0], [0, 0, 0]]);
  await canvas.click(atInset);
  await page.getByRole("button", { name: "Dismiss cover" }).click();
  await expect(page.getByText("Inset taps: 1")).toBeVisible();
  await canvas.click(atInset);
  await expect(page.getByText("Inset taps: 2")).toBeVisible();

  await openPreview(page, page.getByRole("button", { name: "Show insets" }),
    `/?${exported ? "" : "app=ios&"}width=320&height=420`);
  await expect(page.getByText("Frame 0,0 320×420")).toBeVisible();
  await expect(page.getByText("Insets 0,0,0,0")).toBeVisible();
});
