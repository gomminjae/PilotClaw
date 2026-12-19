import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

const button = (page, name) => page.getByRole("button", { name, exact: true });
const press = (page, name) => button(page, name).evaluate((control) => control.click());

async function start(page) {
  await page.clock.install();
  await openPreview(page, button(page, "Fade"));
  await page.clock.pauseAt(await page.evaluate(() => Date.now() + 100));
  const canvas = await page.locator("#preview").boundingBox();
  const scale = canvas.width / 320;
  return {
    point: (x, y) => [(x - canvas.x) / scale, (y - canvas.y) / scale],
    scale,
  };
}

const frame = (page, ms) => page.clock.fastForward(ms);
const center = ({ x, y, width, height }) => [x + width / 2, y + height / 2];
const black = [0, 0, 0];

test("composites the whole opacity transition and removes controls before the pixels", async ({ page }) => {
  const { point } = await start(page);
  const fade = button(page, "Fade button");
  const original = await fade.boundingBox();
  const [x, y] = center(original);
  const background = point(x - 31, y + 10);
  const descendants = [];
  for (let dy = -12; dy <= 12; dy++) {
    for (let dx = -14; dx <= 14; dx++) descendants.push(point(x + dx, y + dy));
  }
  const full = await canvasPixels(page, [background, ...descendants]);
  expect(full[0]).toEqual([255, 0, 0]);

  // A changed label on the same view leaves it fully opaque.
  await press(page, "Rename");
  const retained = button(page, "Changed button");
  await expect(retained).toBeVisible();
  expect(await retained.boundingBox()).toEqual(original);
  const renamed = await canvasPixels(page, [background, ...descendants]);
  const white = renamed.reduce((best, [, , blue], index) => blue > renamed[best][2] ? index : best, 0);
  const yellow = renamed.findIndex(([r, g, b]) => r > 240 && g > 190 && b < 15);
  expect(renamed[0]).toEqual([255, 0, 0]);
  expect(white).toBeGreaterThan(0);
  expect(renamed[white][2]).toBeGreaterThan(175);
  expect(yellow).toBeGreaterThan(0);
  const pixels = () => canvasPixels(page, [background, descendants[white - 1], descendants[yellow - 1]]);

  await press(page, "Fade");
  await expect(retained).toHaveCount(0);
  await page.mouse.click(x, y);
  await expect(page.getByText("Hits: 0")).toBeVisible();
  await frame(page, 480);
  await expect.poll(async () => {
    const [[red], text, stripe] = await pixels();
    return red > 80 && red < 205
      && Math.abs(text[0] - red) < 5 && text[1] > 40 && text[2] > 40
      && text[1] < renamed[white][1] - 25 && text[2] < renamed[white][2] - 25
      && Math.abs(stripe[0] - red) < 5 && Math.abs(stripe[1] - red * renamed[yellow][1] / 255) < 5
      && stripe[2] < 5;
  }).toBe(true);

  const [outgoing] = await pixels();
  await press(page, "Fade");
  await expect(retained).toBeVisible();
  const [reversed] = await pixels();
  expect(Math.abs(reversed[0] - outgoing[0])).toBeLessThan(10);
  await frame(page, 270);
  expect((await pixels())[0][0]).toBeGreaterThan(outgoing[0] + 15);
  await frame(page, 800);
  expect((await pixels())[0]).toEqual([255, 0, 0]);
  await page.mouse.click(x, y);
  await expect(page.getByText("Hits: 1")).toBeVisible();

  await press(page, "Plain");
  await expect(retained).toHaveCount(0);
  await expect.poll(async () => (await pixels())[0]).toEqual(black);
  await press(page, "Plain");
  await expect(retained).toBeVisible();
  await expect.poll(async () => (await pixels())[0]).toEqual([255, 0, 0]);
  await press(page, "Fade");
  await expect(retained).toHaveCount(0);
  await frame(page, 1100);
  expect((await pixels())[0]).toEqual(black);
});

test("uses the nearest changed animation value and clips the moving subtree", async ({ page }) => {
  const { point, scale } = await start(page);
  const fade = button(page, "Fade button");
  const top = button(page, "Top target button");
  const [fx, fy] = center(await fade.boundingBox());
  const fadePoint = point(fx - 24, fy);

  await press(page, "Untracked");
  await expect(top).toBeVisible();
  const immediate = await top.boundingBox();
  const [ix, iy] = center(immediate);
  await expect.poll(() => canvasPixels(page, [point(ix - 24, iy)])).toEqual([[0, 170, 0]]);
  await press(page, "Untracked");
  await expect(top).toHaveCount(0);
  await expect.poll(() => canvasPixels(page, [point(ix - 24, iy)])).toEqual([black]);

  await press(page, "Both");
  await expect(top).toBeVisible();
  await expect(fade).toHaveCount(0);
  // Both change in one update. The scoped animation cannot fade its sibling.
  await expect.poll(() => canvasPixels(page, [fadePoint])).toEqual([black]);
  const starting = await top.boundingBox();
  await frame(page, 235);
  const middle = await top.boundingBox();
  const [mx, my] = center(middle);
  expect((middle.y - starting.y) / scale).toBeGreaterThan(16);
  expect((middle.y - starting.y) / scale).toBeLessThan(28);
  await expect.poll(async () => {
    const [[, green], outside] = await canvasPixels(page, [point(mx - 24, my), point(mx, middle.y + 3)]);
    return green > 45 && green < 135 && outside.every((channel) => channel === 0);
  }).toBe(true);

  await frame(page, 315);
  const resting = await top.boundingBox();
  expect((resting.y - starting.y) / scale).toBeCloseTo(44, 0);
  const [rx, ry] = center(resting);
  const [[, green], [, , blue]] = await canvasPixels(page, [
    point(rx - 24, ry),
    point(resting.x + resting.width + 1, resting.y + resting.height + 10),
  ]);
  expect(green).toBe(170);
  expect(blue).toBeGreaterThan(100);
  expect(blue).toBeLessThan(200);

  await press(page, "Rename");
  expect(await top.boundingBox()).toEqual(resting);
  expect((await canvasPixels(page, [point(rx - 24, ry)]))[0][1]).toBe(170);

  // Reverse a moving removal, including its translation, while it is still visible.
  await press(page, "Top");
  await expect(top).toHaveCount(0);
  await frame(page, 245);
  const out = (await canvasPixels(page, [point(mx - 24, my)]))[0][1];
  expect(out).toBeGreaterThan(45);
  expect(out).toBeLessThan(135);
  await press(page, "Top");
  await expect(top).toBeVisible();
  expect(Math.abs((await top.boundingBox()).y - middle.y) / scale).toBeLessThan(5);
  await frame(page, 550);
  expect(await top.boundingBox()).toEqual(resting);
});

test("moves along logical horizontal edges and reverses leading in RTL", async ({ page }) => {
  const { scale } = await start(page);
  const targets = ["Leading", "Trailing", "RTL leading"].map((title) => button(page, title + " button"));
  await press(page, "Edges");
  for (const target of targets) await expect(target).toBeAttached();
  const starting = await Promise.all(targets.map((target) => target.boundingBox()));
  await frame(page, 470);
  const moving = await Promise.all(targets.map((target) => target.boundingBox()));
  await frame(page, 570);
  const settled = await Promise.all(targets.map((target) => target.boundingBox()));
  for (const [index, sign] of [-1, 1, 1].entries()) {
    const initial = (starting[index].x - settled[index].x) / scale * sign;
    const intermediate = (moving[index].x - settled[index].x) / scale * sign;
    expect(initial).toBeCloseTo(76, 0);
    expect(intermediate).toBeGreaterThan(33);
    expect(intermediate).toBeLessThan(47);
  }
});

test("clips bottom transitions at the scroll viewport and honors a changed nil animation", async ({ page }) => {
  const { point } = await start(page);
  const viewport = page.locator("[data-scroll-y]");
  const scroll = await viewport.boundingBox();
  const bottom = button(page, "Bottom target button");
  await viewport.evaluate((element) => { element.scrollTop = 42; });

  await press(page, "Bottom");
  await expect(bottom).toBeAttached();
  await frame(page, 455);
  const [mx, my] = center(await bottom.boundingBox());
  const end = scroll.y + scroll.height;
  expect(my).toBeGreaterThan(end - 12);
  await expect.poll(async () => {
    const [inside, outside] = await canvasPixels(page, [point(mx - 22, end - 5), point(mx - 22, end + 2)]);
    return inside[2] > 60 && inside[2] < 190 && outside[2] === 0;
  }).toBe(true);

  await frame(page, 600);
  const [x, y] = center(await bottom.boundingBox());
  const ink = point(x - 23, y);
  expect((await canvasPixels(page, [ink]))[0]).toEqual([0, 0, 255]);

  await press(page, "Bottom");
  await expect(bottom).toHaveCount(0);
  await frame(page, 420);
  await expect.poll(async () => {
    const [inside, outside] = await canvasPixels(page, [point(mx - 22, end - 5), point(mx - 22, end + 2)]);
    return inside[2] > 60 && inside[2] < 190 && outside[2] === 0;
  }).toBe(true);
  await frame(page, 630);
  expect((await canvasPixels(page, [ink]))[0]).toEqual(black);

  await press(page, "Suppress");
  await expect(bottom).toBeVisible();
  await expect.poll(() => canvasPixels(page, [ink])).toEqual([[0, 0, 255]]);
  await press(page, "Suppress");
  await expect(bottom).toHaveCount(0);
  await expect.poll(() => canvasPixels(page, [ink])).toEqual([black]);
});
