import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

const previewPath = "/?app=ios&width=350&height=460";

test("Form scrolls between sections and keeps Slider and Stepper bindings interactive", async ({ page }) => {
  const level = page.getByRole("slider", { name: "Level", exact: true });
  await openPreview(page, level, previewPath);
  await expect(page.getByRole("heading", { name: "Levels" })).toBeVisible();
  await expect(page.getByText("Low", { exact: true })).toBeVisible();
  await expect(page.getByText("High", { exact: true })).toBeVisible();
  await expect(level).toHaveValue("0.25");
  await level.press("ArrowRight");
  await expect(page.getByText("Level 50, Idle")).toBeVisible();

  const bounds = await level.boundingBox();
  const y = bounds.y + bounds.height / 2;
  await page.mouse.move(bounds.x + bounds.width / 2, y);
  await page.mouse.down();
  await expect(page.getByText("Level 50, Editing")).toBeVisible();
  await page.mouse.move(bounds.x + bounds.width - 2, y, { steps: 4 });
  await expect(page.getByText("Level 100, Editing")).toBeVisible();
  await page.mouse.up();
  await expect(page.getByText("Level 100, Finished")).toBeVisible();

  const balance = page.getByRole("slider", { name: "Balance" });
  await expect(balance).toHaveAttribute("step", "any");
  await balance.press("End");
  await expect(page.getByText("Balance 100")).toBeVisible();
  await page.getByRole("switch", { name: "Lock levels" }).click();
  await expect(level).toBeDisabled();
  await expect(balance).toBeDisabled();

  const scroll = page.locator('#scroll-viewport[data-axis="vertical"]');
  const increase = page.getByRole("button", { name: "Increase Quantity" });
  const decrease = page.getByRole("button", { name: "Decrease Quantity" });
  await expect(decrease).toBeDisabled();
  const beforeScroll = await increase.boundingBox();
  await scroll.hover();
  await page.mouse.wheel(0, 140);
  await expect.poll(() => scroll.evaluate((element) => element.scrollTop)).toBeGreaterThan(0);
  await expect.poll(async () => (await increase.boundingBox()).y).toBeLessThan(beforeScroll.y);
  await expect(increase).toBeInViewport();
  await expect(page.getByRole("heading", { name: "Counters" })).toBeVisible();
  await expect(page.getByText("Quantity changes by two")).toBeVisible();
  await increase.click();
  await expect(page.getByText("Quantity 9007199254740995")).toBeVisible();
  await increase.press("Enter");
  await expect(page.getByText("Quantity 9007199254740997")).toBeVisible();
  await expect(increase).toBeDisabled();
  await decrease.click();
  await expect(page.getByText("Quantity 9007199254740995")).toBeVisible();

  const custom = page.getByRole("button", { name: "Increase Custom" });
  await expect(page.getByRole("button", { name: "Decrease Custom" })).toBeDisabled();
  await custom.click();
  await expect(page.getByText("Custom 1")).toBeVisible();

  await page.getByRole("button", { name: "Reset" }).click();
  await expect(level).toHaveValue("0.25");
  await expect(decrease).toBeDisabled();
});

test("Compact DatePicker and ColorPicker round-trip their bindings", async ({ page }) => {
  const level = page.getByRole("slider", { name: "Level", exact: true });
  await openPreview(page, level, previewPath);
  const day = page.getByLabel("Day", { exact: true });
  const time = page.getByLabel("Time", { exact: true });
  const schedule = page.getByLabel("Schedule", { exact: true });
  await expect(day).toHaveValue("2025-01-15");
  await expect(day).toHaveAttribute("min", "2025-01-15");
  await expect(day).toHaveAttribute("max", "2025-01-17");
  await expect(time).toHaveValue("14:30");
  await day.fill("2025-01-18");
  await expect(day).toHaveValue("2025-01-15");
  await day.fill("2025-01-16");
  await expect(page.getByText("Timestamp 1737030630")).toBeVisible();
  await time.fill("16:45");
  await expect(page.getByText("Timestamp 1737038730")).toBeVisible();
  await expect(schedule).toHaveValue("2025-01-16T16:45");
  await schedule.fill("2025-01-18T20:10");
  await expect(page.getByText("Timestamp 1737223830")).toBeVisible();

  const accent = page.getByLabel("Accent", { exact: true });
  await expect(accent).toHaveValue("#336699");
  await accent.fill("#ff0000");
  await expect(page.getByText("Translucent red")).toBeVisible();
  const opacity = page.getByRole("slider", { name: "Accent opacity" });
  await expect(opacity).toHaveValue("0.4");
  await opacity.press("Home");
  await expect(page.getByText("Fully transparent")).toBeVisible();

  const solid = page.getByLabel("Solid", { exact: true });
  await solid.fill("#00ff00");
  await expect(solid).toHaveValue("#00ff00");
  await expect(page.getByRole("slider", { name: "Solid opacity" })).toHaveCount(0);

  await page.getByRole("button", { name: "Reset" }).click();
  await expect(day).toHaveValue("2025-01-15");
  await expect(time).toHaveValue("14:30");
  await expect(accent).toHaveValue("#336699");
  await expect(opacity).toHaveValue("0.4");
});
