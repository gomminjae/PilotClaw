import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("measures hosted, list, and constrained content at the available width", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const title = "A long title that wraps across several lines when the preview supplies a smaller width";
  const row = button(title);
  const constrained = button("Auto Layout row");
  const card = button(`Card 1, ${title}`);
  await openPreview(page, button("Show details"));

  const geometry = async (locator) => {
    await expect(locator).toBeInViewport();
    return await locator.boundingBox();
  };
  const initial = await geometry(row);
  const fitted = await geometry(constrained);
  const firstCard = await geometry(card);
  expect(initial.height).toBeGreaterThan(45);
  expect(fitted.height).toBeGreaterThan(45);
  expect(firstCard.height).toBeGreaterThan(45);
  expect(fitted.y).toBeGreaterThanOrEqual(initial.y + initial.height - 1);

  await button("Show details").click();
  await expect(button("Hide details")).toBeVisible();
  await expect.poll(async () => (await geometry(row)).y).toBeGreaterThan(initial.y + 12);
  await button("Hide details").click();

  await button("Narrow lists").click();
  await expect.poll(async () => (await geometry(row)).height).toBeGreaterThan(initial.height + 10);
  await expect.poll(async () => (await geometry(card)).height).toBeGreaterThan(firstCard.height + 10);
  await button("Jump to card").click();
  await expect(button(`Card 21, ${title}`)).toBeInViewport();
  await expect(card).toHaveCount(0);
});
