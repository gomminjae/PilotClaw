import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("exported stacks lay out transparent children with the parent's spacing and keep row identity", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const row = (name, taps = 0) => button(`Row ${name}: ${taps}`);
  const canvas = page.locator("#preview");
  const rowBounds = async (...controls) => Promise.all(controls.map((control) => control.boundingBox()));
  const verticalGap = (first, next) => next.y - first.y - first.height;
  const horizontalGap = (first, next) => next.x - first.x - first.width;

  await openPreview(page, row("A"), "/?width=360&height=340");
  const scale = 360 / (await canvas.boundingBox()).width;
  const [a, b, c] = await rowBounds(row("A"), row("B"), row("C"));
  for (const bounds of [a, b, c]) expect(bounds.height * scale).toBeCloseTo(56, 1);
  expect(verticalGap(a, b) * scale).toBeCloseTo(1, 1);
  expect(verticalGap(b, c) * scale).toBeCloseTo(1, 1);

  const [item, extra, top, bottom, last, end] = await rowBounds(
    ...["Item 0", "Extra", "Top", "Bottom", "Item 1", "End"].map(button),
  );
  for (const [first, next] of [[item, extra], [extra, top], [top, last], [last, end]]) {
    expect(horizontalGap(first, next) * scale).toBeCloseTo(6, 1);
    expect(next.y).toBeCloseTo(first.y, 1);
  }
  expect(bottom.x).toBeCloseTo(top.x, 1);
  expect(verticalGap(top, bottom) * scale).toBeCloseTo(3, 1);

  const originalA = await row("A").elementHandle();
  await row("A").click();
  await expect(row("A", 1)).toBeVisible();
  await button("Toggle extras").click();
  await expect.poll(async () => {
    const [a, b, c] = await rowBounds(row("A", 1), row("B"), row("C"));
    return [verticalGap(a, b), verticalGap(b, c)].map((gap) => Math.round(gap * scale));
  }).toEqual([0, 0]);

  await button("Reverse rows").click();
  await expect.poll(async () => {
    const [c, b, a] = await rowBounds(row("C"), row("B"), row("A", 1));
    return [verticalGap(c, b), verticalGap(b, a)].map((gap) => Math.round(gap * scale));
  }).toEqual([0, 0]);
  expect(await row("A", 1).evaluate((element, original) => element === original, originalA)).toBe(true);

  await row("B").click();
  await expect(row("B", 1)).toBeVisible();
  await expect(row("A", 1)).toBeVisible();
  await expect(row("C")).toBeVisible();
});
