import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("preserves exact stack gaps and child frames in logical points", async ({ page }) => {
  const cases = [
    ["automatic", 8],
    ["zero", 0],
    ["fractional", 3.25],
    ["negative", -2.5],
    ["literal", -1],
    ["integer", 3],
    ["defaultInteger", 8],
  ];
  const button = (name) => page.getByRole("button", { name, exact: true });
  await openPreview(page, button("H automatic first"), "/?app=ios&width=400&height=400");

  for (const [sample, gap] of cases) {
    for (const [axis, expected] of [
      ["H", [[0, 0, 24, 20], [24 + gap, 0, 32, 28], [56 + gap, 0, 16, 16]]],
      ["V", [[0, 0, 24, 20], [0, 20 + gap, 32, 28], [0, 48 + gap, 16, 16]]],
    ]) {
      const frames = await Promise.all(["first", "second", "end"].map((part) =>
        button(`${axis} ${sample} ${part}`).evaluate(({ style }) =>
          // The scene supplies percentages of the 400-point root layer.
          [style.left, style.top, style.width, style.height].map((value) => Number.parseFloat(value) * 4)
        )
      ));
      const [left, top] = frames[0];
      const relativeFrames = frames.map(([x, y, width, height]) => [x - left, y - top, width, height]);
      // The end marker is a zero-gap sibling, so its position also checks the stack's measured length.
      expect(relativeFrames, `${axis} ${sample}`).toEqual(expected);
    }
  }
});
