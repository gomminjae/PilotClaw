import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

const offset = (viewport, axis) => viewport.evaluate((view, axis) => view[axis], axis);

test("reader jumps to stable IDs after a reorder and still accepts touch and wheel input", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const row = (id) => button(`Reader row ${id}`);
  const viewport = page.locator('.scroll-viewport[data-axis="vertical"]');
  const horizontal = page.locator('.scroll-viewport[data-axis="horizontal"]');
  const move = button("Move and center reader row");
  await openPreview(page, move);
  await expect(row(12)).not.toBeInViewport();
  await expect.poll(() => offset(horizontal, "scrollLeft")).toBe(192);

  await move.click();
  await expect(row(12)).toBeInViewport({ ratio: 0.99 });
  await expect.poll(() => offset(viewport, "scrollTop")).toBe(128);
  const target = await row(12).boundingBox();
  const bounds = await viewport.boundingBox();
  expect(target.y + target.height / 2).toBeCloseTo(bounds.y + bounds.height / 2, 0);
  expect(await offset(horizontal, "scrollLeft")).toBe(192);
  await row(12).click();
  await expect(page.getByText("Selected reader row 12", { exact: true })).toBeVisible();

  await button("Missing ID").click();
  expect(await offset(viewport, "scrollTop")).toBe(128);
  await button("Reveal first ID").click();
  await expect(row(1)).toBeInViewport({ ratio: 0.99 });
  await expect.poll(() => offset(viewport, "scrollTop")).toBe(96);
  await button("Reveal first ID").click();
  expect(await offset(viewport, "scrollTop")).toBe(96);

  await viewport.hover();
  await page.mouse.wheel(0, 65);
  await expect.poll(() => offset(viewport, "scrollTop")).toBeGreaterThan(150);
  await move.click();
  await expect.poll(() => offset(viewport, "scrollTop")).toBe(128);

  const touch = await page.context().newCDPSession(page);
  const x = bounds.x + bounds.width / 2;
  const y = bounds.y + bounds.height - 4;
  await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x, y }] });
  for (const distance of [15, 38, 63, 82]) {
    await touch.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [{ x, y: y - distance }] });
  }
  await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await expect.poll(() => offset(viewport, "scrollTop")).toBeGreaterThan(160);
  await expect(page.getByText(/^Preview failed:/)).toHaveCount(0);
});

test("a scroll position binding follows inserted and moved cards and is updated by the wheel", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const card = (id) => button(`Card ${id}`);
  const boundID = (id) => page.getByText(`Bound ID ${id}`, { exact: true });
  const viewport = page.locator('.scroll-viewport[data-axis="horizontal"]');
  await openPreview(page, button("Add and select card"));
  await expect(card(4)).toBeInViewport({ ratio: 0.99 });
  await expect.poll(() => offset(viewport, "scrollLeft")).toBe(192);

  await button("Add and select card").click();
  await expect(boundID(40)).toBeVisible();
  await expect(card(40)).toBeInViewport({ ratio: 0.99 });
  await expect.poll(() => offset(viewport, "scrollLeft")).toBe(576);

  await button("Move selected card").click();
  await expect(card(40)).toBeInViewport({ ratio: 0.99 });
  await expect.poll(() => offset(viewport, "scrollLeft")).toBe(192);
  await expect(boundID(40)).toBeVisible();

  await viewport.hover();
  await page.mouse.wheel(145, 0);
  await expect(boundID(5)).toBeVisible();
  await expect.poll(() => offset(viewport, "scrollLeft")).toBe(337);

  await button("Disable targets").click();
  await expect(boundID(10)).toBeVisible();
  expect(await offset(viewport, "scrollLeft")).toBe(337);
  await expect(card(10)).not.toBeInViewport();
  await button("Enable targets").click();
  await expect(card(10)).toBeInViewport({ ratio: 0.99 });
  await expect.poll(() => offset(viewport, "scrollLeft")).toBe(640);
  await expect(page.getByText(/^Preview failed:/)).toHaveCount(0);
});
