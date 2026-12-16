import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("shares a Combine model and restores it by view identity", async ({ page }) => {
  const advance = page.getByRole("button", { name: "Advance page" });
  const argument = page.getByRole("button", { name: "Change initializer argument" });
  const replace = page.getByRole("button", { name: "Replace model" });
  await page.addInitScript(() => { document.hasFocus = () => true; });
  await openPreview(page, advance);
  await expect(page.getByText("Launched before scene", { exact: true })).toBeVisible();
  const launchEvents = page.getByText("will, did, scene", { exact: true });
  await expect(launchEvents).toBeVisible();
  await expect(page.getByText("Model 1", { exact: true })).toBeVisible();
  await expect(page.getByText("Page 1", { exact: true })).toBeVisible();

  await advance.click();
  await expect(page.getByText("Page 2", { exact: true })).toBeVisible();
  await expect(page.getByText("Published 2", { exact: true })).toBeVisible();
  await argument.click();
  await expect(page.getByText("Page 2", { exact: true })).toBeVisible();

  await expect(page.getByText("Model 1", { exact: true })).toBeVisible();

  await replace.click();
  await expect(page.getByText("Model 2", { exact: true })).toBeVisible();
  await expect(page.getByText("Page 11", { exact: true })).toBeVisible();
  await expect(page.getByText("Published 11", { exact: true })).toBeVisible();

  const setActivity = (visibility, focused, event) => page.evaluate(({ visibility, focused, event }) => {
    Object.defineProperty(document, "visibilityState", { configurable: true, value: visibility });
    document.hasFocus = () => focused;
    const target = event === "visibilitychange" ? document : window;
    target.dispatchEvent(new Event(event));
  }, { visibility, focused, event });
  await expect(page.getByText("Scene active, changes 0", { exact: true })).toBeVisible();
  await setActivity("visible", false, "blur");
  await expect(page.getByText("Scene inactive, changes 1", { exact: true })).toBeVisible();
  await setActivity("hidden", false, "visibilitychange");
  await expect(page.getByText("Scene background, changes 2", { exact: true })).toBeVisible();
  await setActivity("visible", true, "focus");
  await expect(page.getByText("Scene active, changes 3", { exact: true })).toBeVisible();
  await expect(page.getByText("Model 2", { exact: true })).toBeVisible();
  await expect(launchEvents).toBeVisible();
});
