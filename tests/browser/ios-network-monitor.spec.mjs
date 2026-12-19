import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("browser connectivity updates independent monitors until cancellation", async ({ page, context }) => {
  const probe = page.getByRole("button", { name: "Probe connectivity" });
  const text = (value) => page.getByText(value, { exact: true });
  await openPreview(page, probe, "/");
  await expect(text("Monitor: online (1)")).toBeAttached();
  await probe.click();
  await expect(text("Probe: online (1)")).toBeAttached();

  await context.setOffline(true);
  await expect(text("Monitor: offline (2)")).toBeAttached();
  await expect(text("Probe: online (1)")).toBeAttached();
  await probe.click();
  await expect(text("Probe: offline (2)")).toBeAttached();

  await context.setOffline(false);
  await expect(text("Monitor: online (3)")).toBeAttached();
  await expect(text("Probe: offline (2)")).toBeAttached();

  await page.getByRole("button", { name: "Stop monitor" }).click();
  await context.setOffline(true);
  await probe.click();
  await expect(text("Probe: offline (3)")).toBeAttached();
  await expect(text("Monitor: online (3)")).toBeAttached();
  await expect(page.getByText(/^Preview failed:/)).toHaveCount(0);
});
