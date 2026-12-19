import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("SwiftUI scrolling synchronizes a retained UIKit hierarchy", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const outer = page.locator('.scroll-viewport[data-axis="vertical"]');
  const inner = outer.locator('.scroll-viewport[data-axis="horizontal"]');
  const inspect = async (report) => {
    await button("Inspect UIKit").click();
    await expect(page.getByText(report)).toBeVisible();
  };
  const watchOffset = (view, edge) => expect.poll(() => view.evaluate((element, property) => element[property], edge));
  await openPreview(page, button("Inspect UIKit"));
  await expect(inner).toHaveCount(1);
  await inspect("240x112 / 240x260 @0,0 on/on nested idle original");

  await inner.hover();
  await page.mouse.wheel(68, 0);
  await watchOffset(inner, "scrollLeft").toBeCloseTo(68, 0);
  await inspect("240x112 / 240x260 @0,68 on/on nested delegate original");
  await outer.hover({ position: { x: 5, y: 92 } });
  await page.mouse.wheel(0, 42);
  await watchOffset(outer, "scrollTop").toBeCloseTo(42, 0);
  await button("Expand").click();
  await inspect("240x148 / 240x260 @42,68 on/on nested delegate original");

  await button("Disable SwiftUI").click();
  await expect(outer).not.toHaveAttribute("data-scroll-y");
  await expect(inner).not.toHaveAttribute("data-scroll-x");
  const bounds = await outer.boundingBox();
  await page.mouse.move(bounds.x + 5, bounds.y + 92);
  await page.mouse.wheel(0, 54);
  await inspect("240x148 / 240x260 @42,68 off/off nested delegate original");
  await button("Jump").click();
  await watchOffset(outer, "scrollTop").toBeCloseTo(80, 0);
  await inspect("240x148 / 240x260 @80,68 off/off nested delegate original");

  await button("Enable SwiftUI").click();
  await button("Toggle UIKit").click();
  await expect(outer).not.toHaveAttribute("data-scroll-y");
  await expect(inner).toHaveAttribute("data-scroll-x", "");
  await button("Disable SwiftUI").click();
  await button("Enable SwiftUI").click();
  await inspect("240x148 / 240x260 @80,68 off/on nested delegate original");
  await button("Toggle UIKit").click();
  await button("Animate").click();
  await watchOffset(outer, "scrollTop").toBeCloseTo(28, 0);
  await inspect("240x148 / 240x260 @28,68 on/on nested delegate original");

  await button("Shrink content").click();
  await watchOffset(outer, "scrollTop").toBe(0);
  await inspect("240x148 / 240x72 @0,68 on/on nested delegate original");
  await button("Grow content").click();
  await expect(button("Bottom action")).not.toBeInViewport();
  await outer.evaluate((view) => { view.scrollTop = view.scrollHeight; });
  await button("Bottom action").click();
  await expect(page.getByText("Bottom action tapped")).toBeVisible();

  await button("Unmount").click();
  await expect(outer).toHaveCount(0);
  await inspect("UIKit detached");
  await button("Remount").click();
  await expect(inner).toHaveCount(1);
  await inspect("240x148 / 240x260 @0,0 on/on nested delegate new");
  await expect(page.getByText(/^Preview failed:/)).toHaveCount(0);
});
