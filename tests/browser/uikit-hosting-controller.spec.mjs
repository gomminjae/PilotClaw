import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("UIKit hosts, updates, measures, and dismisses interactive SwiftUI content", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const text = (value) => page.getByText(value, { exact: true });
  const counter = button("Hosted counter");
  await openPreview(page, counter, "/");
  await expect(text("Contained panel")).toBeVisible();
  await expect(text("Embedded UIKit")).toBeVisible();
  await expect(text("Initial root")).toHaveCount(0);
  await expect(text("Size 180 × 168")).toBeVisible();

  const canvas = await page.locator("#preview").boundingBox();
  const counterBounds = await counter.boundingBox();
  expect(counterBounds.x + counterBounds.width / 2 - canvas.x).toBeCloseTo(160, 0);
  expect(counterBounds.y - canvas.y).toBeGreaterThan(145);
  expect(counterBounds.y + counterBounds.height - canvas.y).toBeLessThan(345);

  await page.mouse.click(counterBounds.x + counterBounds.width / 2, counterBounds.y + counterBounds.height / 2);
  await expect(counter).toHaveText("Count 1");
  await counter.focus();
  await page.keyboard.press("Enter");
  await expect(counter).toHaveText("Count 2");
  const input = page.getByRole("textbox", { name: "Hosted input" });
  await input.click();
  await page.keyboard.type("UIKit");
  await expect(input).toHaveValue("UIKit");
  await expect(text("Input UIKit")).toBeVisible();

  await button("Replace root").click();
  await expect(text("Replaced panel")).toBeVisible();
  await expect(counter).toHaveText("Count 2");
  await expect(input).toHaveValue("UIKit");
  await button("Check size").click();
  await expect(text("Size 200 × 168")).toBeVisible();

  await button("Toggle containment").click();
  await expect(counter).toHaveCount(0);
  await button("Toggle containment").click();
  await expect(counter).toHaveText("Count 2");

  await button("Present hosted panel").click();
  await expect(counter).toHaveCount(0);
  const modal = button("Modal counter");
  await expect(modal).toHaveText("Count 0");
  await modal.click();
  await expect(modal).toHaveText("Count 1");
  await button("Dismiss hosted panel").click();
  await expect(modal).toHaveCount(0);
  await expect(counter).toHaveText("Count 2");

  await button("Make hosted root").click();
  await expect(text("Window root")).toBeVisible();
  await expect(button("Make hosted root")).toHaveCount(0);
  await expect(counter).toHaveText("Count 0");
});
