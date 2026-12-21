import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("renders bundled system symbols and the fallback in an interactive trail guide", async ({ page }, info) => {
  const assets = [];
  await page.route("**/*", (route) => new URL(route.request().url()).origin === info.project.use.baseURL
    ? route.continue() : route.abort());
  page.on("response", (response) => {
    const path = new URL(response.url()).pathname;
    if (response.ok() && path.startsWith("/pkg/ios/SystemSymbols/")) assets.push(path.split("/").at(-1));
  });

  const trail = page.getByRole("button", { name: "Riverside trail", exact: true });
  await openPreview(page, trail, info.project.name.endsWith("-export") ? "/" : "/?app=ios");
  const canvas = await page.locator("#preview").boundingBox();
  const point = (box, x, y) => [box.x - canvas.x + x, box.y - canvas.y + y];
  const matchesColor = (rgb, color) => rgb.every((channel, j) => Math.abs(channel - color[j]) <= 25);
  const check = (points, colors) => expect.poll(async () => {
    const pixels = await canvasPixels(page, points);
    return pixels.map((rgb, i) => matchesColor(rgb, colors[i]) ? colors[i] : rgb);
  }).toEqual(colors);

  const row = await trail.boundingBox();
  const fallback = page.getByRole("img", { name: "Unknown conditions" });
  await expect(fallback).toBeVisible();
  const unknown = await fallback.boundingBox();
  expect([unknown.width, unknown.height]).toEqual([28, 28]);
  const blue = [0, 89, 204];
  const orange = [204, 89, 0];
  const white = [255, 255, 255];
  await check([
    point(row, row.width - 12, row.height / 2),
    point(unknown, 14, 3.5),
    point(unknown, 14, 19.4),
    point(unknown, 7, 14),
  ], [blue, orange, orange, white]);
  // At body font size the small chevron would stop short of these rows.
  const upperStroke = [6, 7].flatMap((dy) => [17, 18, 19, 20, 21].map((dx) =>
    point(row, row.width - dx, row.height / 2 - dy)));
  await expect.poll(async () => (await canvasPixels(page, upperStroke))
    .some((rgb) => matchesColor(rgb, blue))).toBe(true);

  await trail.click({ position: { x: row.width - 12, y: row.height / 2 } });
  const add = page.getByRole("button", { name: "Add favorite", exact: true });
  await expect(add).toBeVisible();
  const outline = await add.boundingBox();
  expect(outline.height).toBe(26);
  const red = [204, 0, 51];
  await check([point(outline, 13, 14), point(outline, 4, 11)], [white, red]);

  await add.click();
  const remove = page.getByRole("button", { name: "Remove favorite", exact: true });
  await expect(remove).toBeVisible();
  const filled = await remove.boundingBox();
  expect(filled.height).toBe(26);
  await check([point(filled, 13, 14), point(filled, 4, 11)], [red, red]);

  await page.getByRole("button", { name: "Back to trails", exact: true }).click();
  await expect(trail).toBeVisible();
  await expect(fallback).toBeVisible();
  expect(assets.sort()).toEqual(["chevron.right.png", "heart.fill.png", "heart.png", "unknown.png"]);
});
