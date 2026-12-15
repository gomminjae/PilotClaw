import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("SwiftUI checklist keeps state when the summary is hidden", async ({ page }) => {
  const destination = page.getByRole("textbox", { name: "Destination", exact: true });
  const tickets = page.getByRole("switch", { name: "Tickets ready", exact: true });
  const showSummary = page.getByRole("button", { name: "Show summary", exact: true });
  const prompt = page.getByText("Pick a destination", { exact: true });
  const pending = page.getByText("Tickets are pending", { exact: true });
  const trip = page.getByText("Destination: Seoul", { exact: true });
  const ready = page.getByText("Tickets are ready", { exact: true });
  const twoPassengers = page.getByRole("button", { name: "Passengers: 2", exact: true });

  await openPreview(page, destination);

  await test.step("Show the initial summary", async () => {
    await expect(prompt).toBeHidden();
    await expect(pending).toBeHidden();
    await expect(tickets).toBeChecked({ checked: false });
    await showSummary.click();
    await expect(prompt).toBeVisible();
    await expect(pending).toBeVisible();
  });

  await test.step("Edit the destination and mark tickets ready", async () => {
    await destination.fill("Seoul");
    await expect(trip).toBeVisible();
    await tickets.click();
    await expect(tickets).toBeChecked();
    await expect(ready).toBeVisible();
    await expect(pending).toBeHidden();
    await page.getByRole("button", { name: "Passengers: 1", exact: true }).click();
    await expect(twoPassengers).toBeVisible();
  });

  await test.step("Hide and reopen the summary without losing state", async () => {
    await page.getByRole("button", { name: "Hide summary", exact: true }).click();
    await expect(trip).toBeHidden();
    await expect(ready).toBeHidden();
    await expect(destination).toHaveValue("Seoul");
    await expect(tickets).toBeChecked();
    await expect(twoPassengers).toBeVisible();

    await showSummary.click();
    await expect(trip).toBeVisible();
    await expect(ready).toBeVisible();
    await expect(twoPassengers).toBeVisible();
  });
});
