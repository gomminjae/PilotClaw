import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("uses scheduled dates and supports pausing and resuming animation", async ({ page }, info) => {
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  const pause = page.getByRole("button", { name: "Pause animation" });
  await openPreview(page, pause, path);
  await expect(page.getByText("Periodic schedule fired", { exact: true })).toBeVisible();
  await expect(page.getByText("Final entry: 10", { exact: true })).toBeVisible();

  const animated = page.getByText(/^Animation time: /);
  const before = await animated.textContent();
  await expect(animated).not.toHaveText(before);

  await pause.click();
  const resume = page.getByRole("button", { name: "Resume animation" });
  await expect(resume).toBeVisible();
  const stopped = await animated.textContent();
  // A periodic test clock can tick without resuming the independent animation schedule.
  await page.waitForTimeout(600);
  await expect(animated).toHaveText(stopped);

  await resume.click();
  await expect(animated).not.toHaveText(stopped);
});
