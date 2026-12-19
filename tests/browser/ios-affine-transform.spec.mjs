import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("matches the native CoreGraphics affine geometry fixture", async ({ page }, testInfo) => {
  const passed = page.getByText(/^CoreGraphics affine geometry passed \(\d+ checks\)$/);
  const failed = page.getByText(/^CoreGraphics affine geometry failed:/);
  const path = testInfo.project.name.endsWith("-export") ? "/" : "/?app=ios";
  await openPreview(page, passed.or(failed), path);
  expect(await failed.allTextContents()).toEqual([]);
});
