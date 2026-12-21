import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

const teal = [20, 84, 118];
const violet = [72, 42, 113];

test("paints native material and glass source in the right bounds and preserves input", async ({ page }, info) => {
  const exported = info.project.name.endsWith("-export");
  const path = `/?${exported ? "" : "app=ios&"}width=320&height=404&safeArea=24,0,20,0`;
  const add = page.getByRole("button", { name: "Add", exact: true });
  const canvas = page.locator("#preview");
  await page.emulateMedia({ colorScheme: "light" });
  await openPreview(page, add, path);

  const [safeTop, safeBottom, bareTeal, bareViolet, thinLeft, thinRight, thick, thickCorner] =
    await canvasPixels(page, [[40, 12], [40, 394], [20, 86], [305, 86], [60, 90], [255, 90], [60, 132], [31, 119]]);
  expect(safeTop[0]).toBeGreaterThan(safeBottom[0] + 70);
  expect(bareTeal).toEqual(teal);
  expect(bareViolet).toEqual(violet);
  expect(thinLeft[0]).toBeGreaterThan(teal[0] + 20);
  expect(thinRight[0]).toBeGreaterThan(thinLeft[0] + 20);
  expect(thick[0]).toBeGreaterThan(thinLeft[0] + 100);
  expect(thickCorner).toEqual(teal);

  const [regular, regularCorner, belowRim, clear, clipped, identity, orange, nearby, ...rim] =
    await canvasPixels(page, [[54, 175], [31, 161], [68, 172], [132, 177], [121, 161], [225, 171],
      [176, 243], [205, 243], [68, 159], [68, 160], [68, 161], [68, 162]]);
  expect(regular[0]).toBeGreaterThan(clear[0] + 35);
  expect(clear[0]).toBeGreaterThan(teal[0] + 8);
  expect(regularCorner).toEqual(teal);
  expect(Math.max(...rim.map(([red]) => red))).toBeGreaterThan(belowRim[0] + 30);
  expect(clipped).toEqual(teal);
  expect(identity).toEqual(violet);
  expect(orange[0]).toBeGreaterThan(nearby[0] + 35);
  expect(orange[2]).toBeLessThan(orange[0]);
  await canvas.screenshot({ path: info.outputPath("material-light.png") });

  await expect(page.getByRole("button")).toHaveCount(2);
  const bounds = await canvas.boundingBox();
  const tap = (x, y) => page.mouse.click(bounds.x + x * bounds.width / 320, bounds.y + y * bounds.height / 404);
  await tap(134, 225);
  await expect(page.getByText("Glass 0 · Behind 1")).toBeVisible();
  await tap(160, 249);
  await expect(page.getByText("Glass 1 · Behind 1")).toBeVisible();
  await add.focus();
  await page.keyboard.press("Enter");
  await expect(page.getByText("Glass 2 · Behind 1")).toBeVisible();
  await page.getByRole("textbox", { name: "Name", exact: true }).fill("Ada");
  await expect(page.getByText("Name: Ada")).toBeVisible();

  await page.emulateMedia({ colorScheme: "dark" });
  await expect.poll(async () => {
    const [material, glass] = await canvasPixels(page, [[60, 132], [54, 175]]);
    return Math.max(material[0], glass[0]);
  }).toBeLessThan(75);
  await expect(page.getByText("Name: Ada")).toBeVisible();
  await canvas.screenshot({ path: info.outputPath("material-dark.png") });
});
