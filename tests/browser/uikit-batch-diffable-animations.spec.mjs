import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

const button = (page, name) => page.getByRole("button", { name, exact: true });
const status = (page, text) => page.getByText(text, { exact: true });
const press = (page, name) => button(page, name).evaluate((control) => control.click());
const y = async (page, name) => (await button(page, name).boundingBox()).y;
const red = [255, 0, 0];
const green = [0, 255, 0];

async function start(page, { reducedMotion = "no-preference" } = {}) {
  await page.emulateMedia({ colorScheme: "light", reducedMotion });
  await page.clock.install();
  await openPreview(page, button(page, "Apply batch"), "/?app=ios&width=480&height=610");
  await page.clock.pauseAt(await page.evaluate(() => Date.now() + 100));
}

async function expectOrder(page, prefix, titles) {
  const positions = await Promise.all(titles.map((title) => y(page, `${prefix} ${title}`)));
  expect(positions).toEqual([...positions].sort((a, b) => a - b));
  expect(new Set(positions).size).toBe(positions.length);
}

async function checkMotion(page, prefixes, top, trigger, pending, settled) {
  const source = await Promise.all(prefixes.map((prefix) => y(page, `${prefix} C`)));
  const target = await Promise.all(prefixes.map((prefix) => y(page, `${prefix} A`)));
  const deletePoints = [[210, top + 37], [446, top + 37]];
  const insertPoints = [[210, top + 87], [446, top + 87]];
  expect(await canvasPixels(page, deletePoints)).toEqual([red, red]);

  await press(page, trigger);
  await expect(status(page, pending)).toBeVisible();
  for (const prefix of prefixes) {
    await expect(button(page, `${prefix} B`)).toHaveCount(0);
    await expect(button(page, `${prefix} New`)).toBeAttached();
  }

  await page.clock.fastForward(152);
  for (const [index, prefix] of prefixes.entries()) {
    const moving = await y(page, `${prefix} C`);
    expect(moving).toBeGreaterThan(target[index] + 5);
    expect(moving).toBeLessThan(source[index] - 5);
  }
  await expect(status(page, pending)).toBeVisible();
  const [tableExit, gridExit, tableEnter, gridEnter] = await canvasPixels(page, [...deletePoints, ...insertPoints]);
  for (const [r, g, b] of [tableExit, gridExit]) {
    expect(r).toBe(255);
    expect(g).toBeGreaterThan(0);
    expect(g).toBeLessThan(255);
    expect(b).toBe(g);
  }
  for (const [r, g, b] of [tableEnter, gridEnter]) {
    expect(g).toBe(255);
    expect(r).toBeGreaterThan(0);
    expect(r).toBeLessThan(255);
    expect(b).toBe(r);
  }

  await page.clock.fastForward(250);
  await expect(status(page, settled)).toBeVisible();
  expect(await canvasPixels(page, insertPoints)).toEqual([green, green]);
  for (const [index, prefix] of prefixes.entries()) {
    expect(await y(page, `${prefix} C`)).toBeCloseTo(target[index], 0);
    await expectOrder(page, prefix, ["C", "A", "D updated", "New", "E"]);
  }
}

test("renders native table and collection batches and completes nested updates", async ({ page }) => {
  await start(page);
  await press(page, "Table C");
  await press(page, "Grid C");
  await checkMotion(page, ["Table", "Grid"], 118, "Apply batch", "Batch pending",
    "Batch complete true · retained true · selected true");

  await press(page, "Change sections");
  await expect(status(page, "Sections pending")).toBeVisible();
  await page.clock.fastForward(400);
  await expect(status(page, "Sections complete true")).toBeVisible();
  for (const prefix of ["Table", "Grid"]) {
    await expect(button(page, `${prefix} Spare`)).toHaveCount(0);
    await expect(button(page, `${prefix} Archive`)).toHaveCount(0);
    await expectOrder(page, prefix, ["Trail", "C", "A", "D updated", "New", "E", "Island", "History", "Notes"]);
  }

  await press(page, "Move across sections");
  await expect(status(page, "Move pending")).toBeVisible();
  await page.clock.fastForward(400);
  await expect(status(page, "Move complete true · selected true")).toBeVisible();
  for (const prefix of ["Table", "Grid"]) {
    await expectOrder(page, prefix, ["C", "Trail", "A", "D updated", "New", "E", "Island", "History", "Notes"]);
  }
});

test("animates flat snapshots, preserves selection, and applies false immediately", async ({ page }) => {
  await start(page);
  await press(page, "Diff table C");
  await press(page, "Diff grid C");
  await checkMotion(page, ["Diff table", "Diff grid"], 362, "Apply animated snapshots", "Snapshots pending",
    "Snapshots complete · C · C");

  await press(page, "Apply immediate snapshots");
  await expect(status(page, "Snapshots complete · C · C")).toBeVisible();
  for (const prefix of ["Diff table", "Diff grid"]) {
    await expect(button(page, `${prefix} New`)).toHaveCount(0);
    await expectOrder(page, prefix, ["A", "B", "C", "D", "E"]);
  }
  expect(await canvasPixels(page, [[210, 399], [446, 399]])).toEqual([red, red]);

  // The false path also settles a list with an active transition.
  await press(page, "Apply animated snapshots");
  await expect(status(page, "Snapshots pending")).toBeVisible();
  await page.clock.fastForward(120);
  await press(page, "Apply immediate snapshots");
  await expect(status(page, "Snapshots complete · C · C")).toBeVisible();
  const white = [255, 255, 255];
  expect(await canvasPixels(page, [[210, 399], [446, 399], [210, 449], [446, 449]])).toEqual([red, red, white, white]);
});

test("animates a collection outline and resumes the async apply", async ({ page }) => {
  await start(page);
  const before = await y(page, "Diff grid B");
  await expect(button(page, "Diff grid Child")).toHaveCount(0);
  await press(page, "Expand outline");
  await expect(status(page, "Outline pending")).toBeVisible();
  await page.clock.runFor(40);
  await expect(button(page, "Diff grid Child")).toBeAttached();
  await page.clock.fastForward(140);
  const moving = await y(page, "Diff grid B");
  expect(moving).toBeGreaterThan(before + 2);
  await expect(status(page, "Outline pending")).toBeVisible();
  await page.clock.resume();
  await expect(status(page, "Outline complete")).toBeVisible();
  expect(await y(page, "Diff grid B")).toBeGreaterThan(moving + 2);
  await expectOrder(page, "Diff grid", ["A", "Child", "B", "C", "D", "E"]);
});

test("renders list updates immediately with reduced motion", async ({ page }) => {
  await start(page, { reducedMotion: "reduce" });
  await press(page, "Apply animated snapshots");
  await expect(status(page, "Snapshots complete · - · -")).toBeVisible();
  expect(await canvasPixels(page, [[210, 449], [446, 449]])).toEqual([green, green]);
});
