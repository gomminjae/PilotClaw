import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("runs ordered Dispatch callbacks and skips a cancelled delayed work item", async ({ page }) => {
  const run = page.getByRole("button", { name: "Run queues" });
  await openPreview(page, run);
  await run.click();

  await expect(page.getByText("Serial: [1, 2, 3, 4]", { exact: true })).toBeVisible();
  await expect(page.getByText("Main: [1, 2, 3, 4]", { exact: true })).toBeVisible();
  await expect(page.getByText("Delay: Elapsed", { exact: true })).toBeVisible();
  await expect(page.getByText("Callbacks: Completed", { exact: true })).toBeVisible();
  await expect(page.getByText("Cancelled body ran: false", { exact: true })).toBeVisible();
});
