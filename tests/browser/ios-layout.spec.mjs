import { expect, test } from "@playwright/test";

for (const width of [320, 560]) {
  test(`frames and spacers match the reference at ${width} logical points`, async ({ page }) => {
    await page.goto(`/?app=ios&width=${width}&height=240`);
    const back = page.getByRole("button", { name: "Back", exact: true });
    const save = page.getByRole("button", { name: "Save", exact: true });
    const options = page.getByRole("button", { name: "Options", exact: true });
    const canvas = page.locator("#preview");
    await expect(save).toBeVisible({ timeout: 25_000 });
    await expect(canvas).toHaveAttribute("width", String(width));

    // Reference geometry measured with the same frames and stacks in Apple SwiftUI.
    expect(await boundsInCanvas(canvas, back)).toEqual([12, 79, 72, 44]);
    expect(await boundsInCanvas(canvas, save)).toEqual([width - 116, 67, 104, 56]);
    expect(await boundsInCanvas(canvas, options)).toEqual([width - 102, 133, 90, 40]);

    // Select the edge of the rendered control, outside its text.
    await save.click({ position: { x: 2, y: 2 } });
    await expect(page.getByRole("button", { name: "Saved", exact: true })).toBeVisible();
  });
}

async function boundsInCanvas(canvas, control) {
  const [viewport, frame] = await Promise.all([canvas.boundingBox(), control.boundingBox()]);
  const width = Number(await canvas.getAttribute("width"));
  const height = Number(await canvas.getAttribute("height"));
  const scaleX = width / viewport.width;
  const scaleY = height / viewport.height;
  return [
    (frame.x - viewport.x) * scaleX,
    (frame.y - viewport.y) * scaleY,
    frame.width * scaleX,
    frame.height * scaleY,
  ].map(Math.round);
}
