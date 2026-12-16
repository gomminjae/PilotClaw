import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("hides accessibility nodes without blocking clicks or adding decorative text to a button name", async ({ page }) => {
  const show = page.getByRole("button", { name: "Show action" });
  await openPreview(page, show);
  const action = page.locator("button").filter({ hasText: /^Hidden action$/ });
  await expect(page.getByRole("button", { name: "Hidden action" })).toHaveCount(0);
  await expect(action).toHaveAttribute("aria-hidden", "true");
  await expect(page.getByRole("button", { name: "Export", exact: true })).toBeVisible();
  await page.keyboard.press("Tab");
  await expect(show).toBeFocused();
  await action.click();
  await expect(page.getByText("Hits: 1")).toBeVisible();

  await show.click();
  const visibleAction = page.getByRole("button", { name: "Hidden action" });
  await expect(visibleAction).toBeVisible();
  await page.keyboard.press("Shift+Tab");
  await expect(visibleAction).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(page.getByText("Hits: 2")).toBeVisible();
});

test("resolves UIKit colors and refreshes SwiftUI motion preferences without remounting", async ({ page }) => {
  await page.emulateMedia({ colorScheme: "light", reducedMotion: "reduce" });
  await openPreview(page, page.getByText("Reduced motion", { exact: true }));
  await expect(page.getByText("Light appearance")).toBeVisible();
  await expect(page.getByText("Motion task idle")).toBeVisible();
  await expect.poll(() => canvasPixels(page, [[12, 12]])).toEqual([[48, 80, 112]]);
  const action = page.locator("button").filter({ hasText: /^Hidden action$/ });
  await action.click();

  await page.emulateMedia({ colorScheme: "dark", reducedMotion: "no-preference" });
  await expect(page.getByText("Dark appearance")).toBeVisible();
  await expect(page.getByText("Standard motion")).toBeVisible();
  await expect(page.getByText("Motion task progressed")).toBeVisible();
  await expect.poll(() => canvasPixels(page, [[12, 12]])).toEqual([[16, 32, 48]]);
  await expect(page.getByText("Hits: 1")).toBeVisible();

  await page.emulateMedia({ reducedMotion: "reduce" });
  await expect(page.getByText("Reduced motion", { exact: true })).toBeVisible();
  await expect(page.getByText("Motion task idle")).toBeVisible();
});
