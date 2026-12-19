import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("Foundation reads localized strings and JavaScript from each Xcode product", async ({ page }, info) => {
  const rows = [
    "App English / App 日本語 / App 한국어 · core + selection",
    "Framework English / Framework 日本語 / Framework 한국어 · core",
    "Bundle English / Bundle 日本語 / Bundle 한국어 · core",
  ];
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  await openPreview(page, page.getByText(rows[0], { exact: true }), path);
  for (const row of rows) {
    await expect(page.getByText(row, { exact: true })).toBeVisible();
  }
  expect(await page.evaluate(() => globalThis.pilotclawBundledScript)).toBeUndefined();
});
