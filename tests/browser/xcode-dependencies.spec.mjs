import { expect, test } from "@playwright/test";
import { execFile } from "node:child_process";
import { cp, readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { openPreview } from "./preview.mjs";

test("SwiftUI renders through local Xcode modules with a native SDK link declaration", async ({ page }) => {
  const next = page.getByRole("button", { name: "Advance to 1", exact: true });
  await openPreview(page, next);
  await expect(page.getByText("Score 0", { exact: true })).toBeVisible();
  await next.click();
  await expect(page.getByRole("button", { name: "Advance to 2", exact: true })).toBeVisible();
  await expect(page.getByText("Score 1", { exact: true })).toBeVisible();
});

test("an unconditional native SDK import fails during guest compilation", async ({}, testInfo) => {
  test.setTimeout(300_000);
  const fixture = testInfo.outputPath("xcode-dependencies");
  await cp(new URL("../../examples/xcode-dependencies/", import.meta.url), fixture, { recursive: true });
  const swift = join(fixture, "Libraries/Text/ScoreText.swift");
  await writeFile(swift, `import CFNetwork\n${await readFile(swift, "utf8")}`);

  const result = await promisify(execFile)("cargo", [
    "run", "--quiet", "--locked", "--manifest-path", "engine/Cargo.toml", "--bin", "pilotclaw", "--",
    "compat", join(fixture, "DependencyPreview.xcodeproj"), "--target", "DependencyPreview", "--json",
  ], { cwd: fileURLToPath(new URL("../../", import.meta.url)) }).catch((error) => error);
  expect(result).toMatchObject({
    code: 1,
    stderr: expect.stringMatching(/skipping native SDK link declaration .*CFNetwork\.framework for Wasm/),
  });
  expect(JSON.parse(result.stdout)).toMatchObject({
    passed: false,
    phase: "swift-build",
    diagnostics: expect.arrayContaining([expect.stringContaining("no such module 'CFNetwork'")]),
  });
});

test("framework and resource bundle assets keep their variants and font in the guest", async ({ page }) => {
  await openPreview(page, page.getByText("Framework font loaded", { exact: true }));
  const index = await (await page.request.get("/pkg/ios/images.json")).json();
  const app = index.names.Tile.variants;
  const widgets = index.bundles["PreviewWidgets.framework"].names.Tile.variants;
  expect(app.map(({ scale }) => scale)).toEqual([1, 3]);
  expect(widgets.map(({ scale }) => scale)).toEqual([1, 3]);
  expect(new Set([...app, ...widgets].map(({ path }) => path)).size).toBe(4);
  expect(index.bundleFiles).toContain("PreviewWidgets.framework/AtkinsonHyperlegible-Regular.ttf");
  expect(index.fontNames).toContain("AtkinsonHyperlegible-Regular");
  expect(index.bundles["PreviewPalette.bundle"].names).toEqual({});
  expect(index.bundleFiles.some((path) => path.startsWith("PreviewPalette.bundle/"))).toBe(false);
  await expect(page.getByText("Framework font loaded", { exact: true })).toBeVisible();
  await expect(page.getByText("UIKit scales 1/1", { exact: true })).toBeVisible();

  const cdp = await page.context().newCDPSession(page);
  const canvas = page.locator("#preview");
  const imageColors = [[225, 50, 45], [40, 175, 110], [155, 70, 225], [30, 115, 245]];
  const lightColors = [[255, 170, 25], [30, 180, 215], [190, 145, 90]];
  const darkColors = [[130, 15, 95], [55, 55, 150], [145, 90, 45]];
  const counts = async () => {
    const { data } = await cdp.send("Page.captureScreenshot", {
      format: "png", clip: { ...await canvas.boundingBox(), scale: 1 },
    });
    return page.evaluate(async ({ data, colors }) => {
      const bytes = Uint8Array.from(atob(data), (value) => value.charCodeAt(0));
      const bitmap = await createImageBitmap(new Blob([bytes], { type: "image/png" }));
      const canvas = new OffscreenCanvas(bitmap.width, bitmap.height);
      const context = canvas.getContext("2d");
      context.drawImage(bitmap, 0, 0);
      const pixels = context.getImageData(0, 0, bitmap.width, bitmap.height).data;
      const counts = colors.map(() => 0);
      const indices = new Map(colors.map(([r, g, b], i) => [(r * 256 + g) * 256 + b, i]));
      for (let offset = 0; offset < pixels.length; offset += 4) {
        const index = indices.get((pixels[offset] * 256 + pixels[offset + 1]) * 256 + pixels[offset + 2]);
        if (index !== undefined) counts[index]++;
      }
      // Tiles and swatches are 20 × 20 points. Two lookups draw the framework image and color.
      return counts.map((count) => Math.round(count / (400 * devicePixelRatio ** 2)));
    }, { data, colors: [...imageColors, ...lightColors, ...darkColors] });
  };
  await expect.poll(counts).toEqual([1, 2, 0, 0, 1, 2, 1, 0, 0, 0]);

  const { width, height } = page.viewportSize();
  await cdp.send("Emulation.setDeviceMetricsOverride", {
    width, height: height + 1, deviceScaleFactor: 3, mobile: false,
  });
  await expect(page.getByText("UIKit scales 3/3", { exact: true })).toBeVisible();
  await expect.poll(counts).toEqual([0, 0, 1, 2, 1, 2, 1, 0, 0, 0]);

  await page.emulateMedia({ colorScheme: "dark" });
  await expect.poll(counts).toEqual([0, 0, 1, 2, 0, 0, 0, 1, 2, 1]);
});
