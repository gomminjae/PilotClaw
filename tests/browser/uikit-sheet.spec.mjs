import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test.use({ viewport: { width: 1280, height: 1120 } });

test("UIKit page sheets render configured detents and preserve selection and presentation identity", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const panel = (size) => page.getByText(`Panel ${size}`, { exact: true });
  const selection = (identifier) => page.getByText(`Selection ${identifier}`, { exact: true });
  await openPreview(page, button("Present page sheet"), "/?app=ios&width=390&height=800");
  await button("Present page sheet").click();
  await expect(panel("390 x 168")).toBeVisible();
  await expect(selection("nil")).toBeVisible();
  await expect(button("Present page sheet")).toHaveCount(0);
  const dismissY = async () => (await button("Dismiss sheet").boundingBox()).y -
    (await page.locator("#preview").boundingBox()).y;
  const originalY = await dismissY();

  await button("Medium").click();
  await expect(panel("390 x 441")).toBeVisible();
  const mediumY = await dismissY();
  expect(mediumY).toBeLessThan(originalY);
  await button("Large").click();
  await expect(panel("390 x 788")).toBeVisible();
  expect(await dismissY()).toBeLessThan(mediumY);
  await button("Fraction").click();
  await expect(panel("390 x 315")).toBeVisible();
  await expect(selection("fraction")).toBeVisible();
  await button("Grow fixed").click();
  await expect(panel("390 x 204")).toBeVisible();
  await button("Inactive").click();
  await expect(panel("390 x 204")).toBeVisible();
  await expect(selection("inactive")).toBeVisible();
  await button("Unknown").click();
  await expect(panel("390 x 204")).toBeVisible();
  await expect(selection("unavailable")).toBeVisible();
  await button("Capped").click();
  await expect(panel("390 x 788")).toBeVisible();

  await button("Dismiss sheet").click();
  await expect(page.getByText("Dismissed sheet 1")).toBeVisible();
  await button("Present page sheet").click();
  await expect(panel("390 x 168")).toBeVisible();
  await expect(selection("nil")).toBeVisible();
  await button("Dismiss sheet").click();
  await expect(page.getByText("Dismissed sheet 2")).toBeVisible();
});

test("UIKit sheet geometry adapts to regular width and compact height", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const panel = (size) => page.getByText(`Panel ${size}`, { exact: true });
  await openPreview(page, button("Present form sheet"), "/?app=ios&width=720&height=960");
  await button("Present form sheet").click();
  await expect(panel("460 x 168")).toBeVisible();
  await button("Fraction").click();
  await expect(panel("460 x 379")).toBeVisible();
  await button("Dismiss sheet").click();
  await button("Present page sheet").click();
  await expect(panel("640 x 168")).toBeVisible();
  await button("Dismiss sheet").click();
  await button("Present automatic sheet").click();
  await expect(panel("460 x 168")).toBeVisible();
  await button("Dismiss sheet").click();

  await openPreview(page, button("Present page sheet"), "/?app=ios&width=800&height=390");
  await button("Present page sheet").click();
  await expect(panel("800 x 390")).toBeVisible();
  await button("Medium").click();
  await expect(panel("800 x 390")).toBeVisible();
  await expect(page.getByText("Selection com.apple.UIKit.medium")).toBeVisible();
  await button("Dismiss sheet").click();
  await expect(page.getByText("Dismissed sheet 1")).toBeVisible();
});

test("resizing a mounted UIKit guest keeps its selected sheet detent", async ({ page }) => {
  await page.goto("/?app=ios");
  const observed = await page.evaluate(async () => {
    const { loadGuest } = await import("/guest.js");
    const { createTaskScheduler } = await import("/swift-tasks.mjs");
    const { createDownloads } = await import("/downloads.js");
    const downloads = createDownloads(() => {});
    const scheduler = createTaskScheduler(() => {});
    const guest = await loadGuest("./pkg/ios", "App.wasm", "PILOTCLAW_FRAME ", {
      pilotclaw_tasks: scheduler.imports,
      pilotclaw_http: { acknowledge: downloads.acknowledge },
    });
    const run = (operation, ...args) => {
      const result = guest.run(operation, ...args);
      const frame = result.frame && JSON.parse(result.frame);
      if (result.status !== 0 || frame?.error) throw new Error(frame?.error ?? `Guest failed in ${operation}`);
      return frame;
    };
    const descendants = (node, kind) => {
      if (node === null || typeof node !== "object") return [];
      return (node[kind] ? [node[kind]] : []).concat(Object.values(node).flatMap((value) => descendants(value, kind)));
    };
    const tap = (frame, label) => {
      const button = descendants(frame.root, "button").find((item) => item.label === label);
      return run("pilotclaw_app_tap", button.id);
    };
    const labels = (frame) => descendants(frame.root, "text").map(({ label }) => label);
    try {
      guest.run("pilotclaw_app_install_executors");
      run("__main_argc_argv", 0, 0);
      const start = run("pilotclaw_app_mount", 390, 800);
      const opened = tap(start, "Present page sheet");
      const fraction = tap(opened, "Fraction");
      const resized = run("pilotclaw_app_mount", 720, 960);
      const dismissed = tap(resized, "Dismiss sheet");
      return [labels(fraction), labels(resized), labels(dismissed)];
    } finally {
      scheduler.dispose();
    }
  });
  expect(observed[0]).toContain("Panel 390 x 315");
  expect(observed[1]).toEqual(expect.arrayContaining(["Panel 640 x 379", "Selection fraction"]));
  expect(observed[2]).toContain("Dismissed sheet 1");
});
