import { expect, test } from "@playwright/test";
import { canvasPixels } from "./preview.mjs";

test("Xcode target images resolve by name, retain point size, and load on demand", async ({ page }, info) => {
  const exported = info.project.name.endsWith("-export");
  const requests = [];
  const bundleRequests = [];
  page.on("request", (request) => {
    const path = new URL(request.url()).pathname;
    if (path.includes("/CatalogImages/")) requests.push(path);
    if (path.includes("/App.app/")) bundleRequests.push(path);
  });
  await page.goto(exported ? "/" : "/?app=ios");
  const button = page.getByRole("button", { name: "Switch image" });
  await expect(button).toBeVisible({ timeout: 25_000 });
  expect(bundleRequests).toEqual(["/pkg/ios/App.app/Button%20Label.txt"]);

  const response = await page.request.get("./pkg/ios/images.json");
  const { files: assets, templateImages } = await response.json();
  expect(assets).toMatchObject([
    { name: "Resources/PreviewArt/Alternate", scale: 3, pointSize: [32.125, 24] },
    { name: "Resources/PreviewArt/Badge", scale: 2, pointSize: [32, 24] },
    { name: "Resources/PreviewArt/Badge", scale: 3, pointSize: [32, 24] },
  ]);
  expect(templateImages).toEqual([assets[0].resource]);
  const [alternate, badge, denseBadge] = assets.map(({ path }) => `/pkg/ios/${path}`);
  expect(requests).toEqual([badge]);
  const background = [26, 51, 128];
  const green = [20, 220, 85];
  const cdp = await page.context().newCDPSession(page);
  const sampleBadge = () => canvasPixels(page, [
    [143, 191], [145, 191], [175, 191], [177, 191], [160, 178], [160, 180],
  ], cdp);
  expect(await sampleBadge()).toEqual([background, green, green, background, background, green]);

  const { width, height } = page.viewportSize();
  const setScale = (scale, heightChange) => cdp.send("Emulation.setDeviceMetricsOverride", {
    width, height: height + heightChange, deviceScaleFactor: scale, mobile: false,
  });
  const blue = [50, 52, 245];
  await setScale(3, 1);
  await expect.poll(sampleBadge).toEqual([background, blue, blue, background, background, blue]);
  expect(requests).toEqual([badge, denseBadge]);

  await button.click();
  const samplePDF = () => canvasPixels(page, [[145, 191], [160, 188], [160, 198]], cdp);
  const yellow = [255, 255, 0];
  const pdfColors = [background, yellow, yellow];
  await expect.poll(samplePDF).toEqual(pdfColors);
  await setScale(2, 2);
  await expect(page.locator("#preview")).toHaveAttribute("width", "640");
  await expect.poll(samplePDF).toEqual(pdfColors);

  await button.click();
  await expect.poll(sampleBadge).toEqual([background, green, green, background, background, green]);
  expect(requests).toEqual([badge, denseBadge, alternate]);

  await page.emulateMedia({ colorScheme: "dark" });
  const dark = [0, 123, 255];
  await expect.poll(sampleBadge).toEqual([dark, green, green, dark, dark, green]);
  await button.click();
  await expect.poll(samplePDF).toEqual([dark, yellow, yellow]);

  await page.emulateMedia({ colorScheme: "light" });
  await expect.poll(samplePDF).toEqual(pdfColors);
});
