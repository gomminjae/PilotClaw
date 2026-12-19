import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("delivers Foundation notifications to legacy observers and SwiftUI", async ({ page }) => {
  const send = page.getByRole("button", { name: "Send matching event" });
  await openPreview(page, send);
  await expect(page.getByText("No deliveries", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Send unrelated events" }).click();
  await expect(page.getByText("No deliveries", { exact: true })).toBeVisible();

  await send.click();
  await expect(page.getByText("Payload", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Send object payload" }).click();
  await expect(page.getByText("Payload | Object payload", { exact: true })).toBeVisible();
  await send.click();
  await expect(page.getByText("Payload | Object payload | Payload", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "Verify legacy observer" }).click();
  await expect(page.getByText("Observer and publisher semantics passed", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Verify operation queues" }).click();
  await expect(page.getByText("Queue semantics passed", { exact: true })).toBeVisible();
});
