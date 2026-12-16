import { expect, test } from "@playwright/test";
import { fileURLToPath } from "node:url";
import { canvasPixels, openPreview } from "./preview.mjs";

const images = new URL("../../examples/ios-images/Resources/", import.meta.url);
const headers = { "access-control-allow-origin": "*" };

test("shares an in-flight image and replaces placeholders with downloaded pixels", async ({ page }) => {
  let release;
  const respond = new Promise((resolve) => { release = resolve; });
  let requests = 0;
  await page.route("https://covers.pilotclaw.test/cover", async (route) => {
    requests++;
    await respond;
    await route.fulfill({
      headers,
      contentType: "application/octet-stream",
      path: fileURLToPath(new URL("opaque.jpg", images)),
    });
  });

  try {
    const waiting = page.getByText("Cover waiting", { exact: true });
    await openPreview(page, waiting, "/?app=ios&width=320&height=500");
    await expect.poll(() => requests).toBe(1);
    release();
    await expect(page.getByText("Cover loaded", { exact: true })).toBeVisible();
    await expect(waiting).toHaveCount(0);
    const [cover, scaled, outside] = await canvasPixels(page, [[113, 50], [221, 50], [221, 30]]);
    for (const [red, green, blue] of [cover, scaled]) {
      expect(red).toBeLessThan(55);
      expect(green).toBeGreaterThan(170);
      expect(blue).toBeLessThan(75);
    }
    expect(outside[1]).toBeLessThan(170);
    expect(requests).toBe(1);
  } finally {
    release();
  }
});

test("cancels a replaced URL, reports failure, and recovers with another image", async ({ page }) => {
  const requests = [];
  let releaseInvalid;
  const respondInvalid = new Promise((resolve) => { releaseInvalid = resolve; });
  await page.route("https://covers.pilotclaw.test/**", async (route) => {
    const path = new URL(route.request().url()).pathname;
    requests.push(path);
    switch (path) {
      case "/delayed":
        return;
      case "/missing":
        return route.fulfill({ status: 404, headers });
      case "/invalid":
        await respondInvalid;
        return route.fulfill({ headers, contentType: "image/png", body: "Invalid image data" });
      case "/png":
        return route.fulfill({ headers, path: fileURLToPath(new URL("transparent.png", images)) });
      default:
        return route.fulfill({ headers, path: fileURLToPath(new URL("opaque.jpg", images)) });
    }
  });
  const loaded = page.getByText("Cover loaded", { exact: true });
  const failed = page.getByText("Cover unavailable", { exact: true });
  const waiting = page.getByText("Cover waiting", { exact: true });
  await openPreview(page, loaded, "/?app=ios&width=320&height=500");

  await page.getByRole("button", { name: "Load delayed cover" }).click();
  await expect(waiting).toBeVisible();
  await expect.poll(() => requests.includes("/delayed")).toBe(true);
  const cancelled = page.waitForEvent("requestfailed", { predicate: (request) => request.url().endsWith("/delayed") });
  await page.getByRole("button", { name: "Load missing cover" }).click();
  await cancelled;
  await expect(failed).toBeVisible();

  await page.getByRole("button", { name: "Load invalid cover" }).click();
  try {
    await expect.poll(() => requests.includes("/invalid")).toBe(true);
    await expect(waiting).toBeVisible();
  } finally {
    releaseInvalid();
  }
  await expect(failed).toBeVisible();

  await page.getByRole("button", { name: "Load PNG cover" }).click();
  await expect(loaded).toBeVisible();
  await page.getByRole("button", { name: "Clear cover" }).click();
  await expect(waiting).toBeVisible();
  await page.getByRole("button", { name: "Load JPEG cover" }).click();
  await expect(loaded).toBeVisible();
  expect(requests.filter((path) => path === "/cover")).toHaveLength(2);
});
