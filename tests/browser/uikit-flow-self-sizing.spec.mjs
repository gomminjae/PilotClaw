import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

const path = "/?app=ios&width=390&height=450";
const button = (page, name) => page.getByRole("button", { name, exact: true });

test("estimated Flow Layout fits mixed cells, wraps rows, and reflows on invalidation", async ({ page }) => {
  const first = button(page, "Card 1");
  const second = button(page, "Card 2");
  const third = button(page, "Card 3");
  await openPreview(page, first, path);
  const a = await first.boundingBox();
  const b = await second.boundingBox();
  const c = await third.boundingBox();
  const constrained = await button(page, "Constrained card").boundingBox();
  expect([a.width, a.height].map(Math.round)).toEqual([160, 64]);
  expect([b.width, b.height].map(Math.round)).toEqual([150, 100]);
  expect([constrained.width, constrained.height].map(Math.round)).toEqual([128, 58]);
  expect(b.x).toBeGreaterThan(a.x + a.width);
  expect(c.y).toBeGreaterThan(b.y + b.height);

  await button(page, "Grow first").click();
  await expect.poll(async () => Math.round((await first.boundingBox()).width)).toBe(220);
  await expect.poll(async () => {
    const grown = await first.boundingBox();
    return (await second.boundingBox()).y - grown.y - grown.height;
  }).toBeGreaterThan(0);
  await button(page, "Last item").click();
  await expect(button(page, "Card 40")).toBeInViewport();
});

test("automatic estimated sizes also work for horizontally scrolling Flow Layout", async ({ page }) => {
  const first = button(page, "Card 1");
  await openPreview(page, first, path);
  await button(page, "Horizontal").click();
  await expect.poll(async () => (await button(page, "Card 2").boundingBox()).y)
    .toBeGreaterThan((await first.boundingBox()).y + (await first.boundingBox()).height);
  const constrained = await button(page, "Constrained card").boundingBox();
  expect([constrained.width, constrained.height].map(Math.round)).toEqual([128, 58]);
  await button(page, "Last item").click();
  await expect(button(page, "Card 40")).toBeInViewport();
});
