import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test.use({ deviceScaleFactor: 2 });

test("SwiftUI displays sandboxed HTML and relays document sizing and link events", async ({ page }) => {
  const shorten = page.getByRole("button", { name: "Shorten document", exact: true });
  await openPreview(page, shorten);
  const frame = page.frameLocator('iframe[title="Embedded web content"]');
  const title = frame.getByRole("heading", { name: "Rendered HTML" });
  await expect(title).toHaveCSS("color", "rgb(24, 80, 136)");
  await expect(frame.getByText("Page script executed")).toHaveCount(0);
  await expect(frame.getByText("Third paragraph")).toBeVisible();
  const renderer = page.locator("iframe");
  const surface = page.locator(".web-view");
  await expect.poll(async () => (await surface.boundingBox())?.height).toBe(142);
  const viewport = () => frame.locator("body").evaluate(() => [innerWidth, innerHeight]);
  await expect.poll(viewport).toEqual([270, 142]);
  await expect(renderer).toHaveCSS("transform", "matrix(1, 0, 0, 1, 0, 0)");

  const link = await frame.getByRole("link", { name: "Read details" }).evaluate((element) => {
    const rect = element.getBoundingClientRect();
    return { x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 };
  });
  // Map the document point to the visible surface. The compensated iframe can be larger.
  const bounds = await surface.boundingBox();
  const [width, height] = await viewport();
  await page.mouse.click(bounds.x + link.x * bounds.width / width, bounds.y + link.y * bounds.height / height);
  await expect(page.getByText("Requested /details")).toBeVisible();
  await shorten.click();
  await expect(frame.getByText("Third paragraph")).toHaveCount(0);
  await expect.poll(async () => (await surface.boundingBox())?.height).toBe(52);
  await expect.poll(viewport).toEqual([270, 52]);
  await expect(page.getByText("After the document")).toBeVisible();
});
