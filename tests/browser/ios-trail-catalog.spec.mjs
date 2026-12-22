import { expect, test } from "@playwright/test";
import { canvasPixels } from "./preview.mjs";

test("browses the bundled trail catalog and restores scroll and favorites after Back", async ({ page, baseURL }, info) => {
  const exported = info.project.name.endsWith("-export");
  const assetRoot = exported ? "/demos/trail-catalog/" : "/";
  const previewURL = new URL(exported ? `${assetRoot}index.html` : "/?app=ios", baseURL);
  const articleURL = new URL("/", baseURL);
  articleURL.hostname = "localhost";
  const loaded = new Set();
  const blocked = [];

  await page.route("**/*", (route) => {
    const url = new URL(route.request().url());
    if (exported && url.href === articleURL.href) return route.continue();
    if (url.origin === previewURL.origin && url.pathname.startsWith(assetRoot)) return route.continue();
    blocked.push(url.href);
    return route.abort();
  });
  page.on("response", (response) => {
    const url = new URL(response.url());
    if (response.ok() && url.origin === previewURL.origin) loaded.add(url.pathname.slice(assetRoot.length));
  });

  const started = performance.now();
  expect((await page.goto(exported ? articleURL.href : previewURL.href))?.ok()).toBe(true);
  if (exported) {
    // Load the host document over loopback before inserting the cross-origin iframe.
    await page.setContent(`<!doctype html><iframe title="Interactive trail catalog" src="${previewURL}"
      style="width:336px;height:440px;border:0"></iframe>`);
  }
  const preview = exported
    ? await (await page.locator("iframe").elementHandle()).contentFrame()
    : page;
  if (exported) await expect.poll(() => preview.url()).toBe(previewURL.href);
  const button = (name) => preview.getByRole("button", { name, exact: true });
  const first = button("Willow Bend, 1.4 km · Easy");
  const ridge = button("Juniper Ridge, 6.4 km · Moderate");
  const error = preview.getByText(/^Preview failed:|^Could not load Trails\.json/);
  await expect(first.or(error)).toBeVisible({ timeout: 25_000 });
  await expect(error).toHaveCount(0);
  const seconds = ((performance.now() - started) / 1000).toFixed(2);
  console.log(`Time to first interactive control: ${seconds}s (${info.project.name})`);

  await test.step("See the first thumbnail and chevron, then wheel to a later trail", async () => {
    const thumbnailSky = [168, 214, 212];
    const chevronColor = [0, 89, 204];
    const chevronArea = [0.4, 0.45, 0.5, 0.55, 0.6].flatMap((y) =>
      [0.95, 0.96, 0.97, 0.98, 0.99].map((x) => [x, y]));
    const [thumbnail, ...chevron] = await relativePixels(preview, first, [[0.08, 0.34], ...chevronArea]);
    expect(nearColor(thumbnail, thumbnailSky)).toBe(true);
    expect(chevron.some((rgb) => nearColor(rgb, chevronColor))).toBe(true);

    await expect(ridge).not.toBeInViewport();
    await first.hover();
    await page.mouse.wheel(0, 340);
    await expect(ridge).toBeInViewport();
    await expect(first).not.toBeInViewport();
  });

  const viewport = preview.locator("#scroll-viewport");
  const scrollBefore = await viewport.evaluate((element) => element.scrollTop);
  expect(scrollBefore).toBeGreaterThan(0);
  const back = button("Back");
  const add = button("Add favorite");
  const remove = button("Remove favorite");
  await test.step("Open the detail and toggle the prominent favorite action", async () => {
    await ridge.click();
    await expect(preview.getByText("A steady climb through junipers leads to a broad overlook.")).toBeVisible();
    const illustration = preview.getByRole("img", { name: "Juniper Ridge illustration" });
    await expect(illustration).toBeVisible();
    const [sky] = await relativePixels(preview, illustration, [[0.12, 0.12]]);
    expect(nearColor(sky, [187, 204, 232])).toBe(true);
    await expect(add).toBeVisible();
    const [fill, outlineEdge, outlineCenter] = await relativePixels(preview, add, [
      [0.08, 0.5], [0.21, 0.46], [0.255, 0.5],
    ]);
    expect(fill).toEqual([24, 83, 181]);
    expect(nearColor(outlineEdge, [255, 255, 255])).toBe(true);
    expect(outlineCenter).toEqual(fill);
    await add.click();
    await expect(remove).toBeVisible();
    const [filledCenter] = await relativePixels(preview, remove, [[0.175, 0.5]]);
    expect(nearColor(filledCenter, [255, 255, 255])).toBe(true);
  });

  await test.step("Go back to the same scroll position and reopen the saved trail", async () => {
    await back.click();
    await expect.poll(() => viewport.evaluate((element) => element.scrollTop)).toBe(scrollBefore);
    const saved = button("Juniper Ridge, 6.4 km · Moderate, favorite");
    await expect(saved).toBeInViewport();
    await saved.click();
    await expect(remove).toBeVisible();
    await remove.press("Enter");
    await expect(add).toBeVisible();
    await back.click();
    await expect(ridge).toBeInViewport();
  });

  const manifest = await page.request.get(new URL("pkg/ios/images.json", previewURL).href);
  expect(manifest.ok()).toBe(true);
  const { files } = await manifest.json();
  const illustrations = files.filter(({ path }) => path && loaded.has(`pkg/ios/${path}`));
  expect(illustrations.map(({ name }) => name).filter((name) => name.startsWith("Resources/")).sort())
    .toEqual(["Resources/Meadow", "Resources/Ridge", "Resources/River"]);
  expect([...loaded]).toEqual(expect.arrayContaining([
    "preview.css",
    "pkg/ios/images.json",
    "pkg/pilotclaw_engine_bg.wasm",
    "pkg/ios/App.wasm",
    "pkg/ios/App.app/Trails.json",
    "pkg/ios/SystemSymbols/chevron.right.png",
    "pkg/ios/SystemSymbols/heart.png",
    "pkg/ios/SystemSymbols/heart.fill.png",
  ]));
  expect(blocked).toEqual([]);
  await expect(error).toHaveCount(0);
});

async function relativePixels(preview, locator, points) {
  const canvas = preview.locator("#preview");
  const [bounds, box, [width, height]] = await Promise.all([
    canvas.boundingBox(),
    locator.boundingBox(),
    canvas.evaluate(({ dataset }) => [Number(dataset.logicalWidth), Number(dataset.logicalHeight)]),
  ]);
  return canvasPixels(preview, points.map(([x, y]) => [
    (box.x - bounds.x + box.width * x) * width / bounds.width,
    (box.y - bounds.y + box.height * y) * height / bounds.height,
  ]));
}

function nearColor(pixel, color) {
  return pixel.every((channel, index) => Math.abs(channel - color[index]) <= 12);
}
