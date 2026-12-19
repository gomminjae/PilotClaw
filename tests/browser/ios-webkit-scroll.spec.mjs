import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test.use({ deviceScaleFactor: 2 });

test("opaque WebKit scrolling updates its UIKit delegate and follows the mounted document", async ({ page }) => {
  await page.addInitScript(() => {
    window.scrollMessages = [];
    window.forwardedWheels = 0;
    addEventListener("message", ({ data, origin }) => {
      if (origin !== "null") return;
      if (data?.kind === "scroll") scrollMessages.push(data);
      if (data?.kind === "wheel") forwardedWheels += 1;
    });
  });
  const button = (name) => page.getByRole("button", { name, exact: true });
  const top = button("Back to top");
  const navigate = button("Next document");
  const toggleScroll = button("Toggle scrolling");
  const toggleMount = button("Toggle mount");
  const far = button("Go past bottom");
  const setOffset = button("Set offset to 320");
  const iframe = page.locator('iframe[title="Embedded web content"]');
  const frame = iframe.contentFrame();
  const heading = (name) => frame.getByRole("heading", { name });
  const position = () => frame.locator("body").evaluate(() => scrollY);
  const status = page.getByText(/^Offset \d+ · \d+ changes · \d+ repeats$/);
  const messages = () => page.evaluate(() => window.scrollMessages);

  await openPreview(page, navigate);
  await expect(heading("Long document")).toBeVisible();
  await expect(iframe).toHaveAttribute("sandbox", "allow-scripts");
  expect(await iframe.evaluate((element) => element.contentDocument)).toBeNull();
  await expect(heading("Document script ran")).toHaveCount(0);
  await expect.poll(async () => (await messages()).length).toBeGreaterThan(0);
  await expect.poll(() => frame.locator("html").evaluate(() => [innerWidth, innerHeight])).toEqual([284, 280]);
  await expect(status).toHaveText("Offset 0 · 0 changes · 0 repeats");
  await expect(top).toHaveCount(0);

  await page.locator(".web-view").hover();
  await page.mouse.wheel(0, 120);
  await expect.poll(position).toBe(120);
  await expect(status).toHaveText("Offset 120 · 1 changes · 0 repeats");
  await expect(top).toHaveCount(0);
  await page.mouse.wheel(0, 180);
  await expect.poll(position).toBe(300);
  await expect(status).toHaveText("Offset 300 · 2 changes · 0 repeats");
  await expect(top).toBeVisible();
  const oldScroll = (await messages()).at(-1);
  await top.click();
  await expect.poll(position).toBe(0);
  await expect(status).toHaveText(/^Offset 0 · \d+ changes · 0 repeats$/);
  await expect(top).toHaveCount(0);
  const resetMessages = (await messages()).filter(({ scroll }) => scroll.revision !== oldScroll.scroll.revision);
  expect(resetMessages.some(({ scroll }) => scroll.programmatic && scroll.y > 0 && scroll.y < 300)).toBe(true);

  await toggleScroll.click();
  await expect.poll(() => frame.locator("html").evaluate((html) => getComputedStyle(html).overflowY)).toBe("hidden");
  await setOffset.click();
  await expect.poll(position).toBe(320);
  await expect(status).toHaveText(/^Offset 320 · \d+ changes · 0 repeats$/);
  await page.locator(".web-view").hover();
  await page.mouse.wheel(0, 900);
  await expect.poll(() => page.evaluate(() => window.forwardedWheels)).toBe(1);
  await expect.poll(position).toBe(320);
  await expect(status).toHaveText(/^Offset 320 · \d+ changes · 0 repeats$/);
  await top.click();
  await expect.poll(position).toBe(0);
  await expect(status).toHaveText(/^Offset 0 · \d+ changes · 0 repeats$/);
  await toggleScroll.click();
  await expect.poll(() => frame.locator("html").evaluate((html) => getComputedStyle(html).overflowY)).toBe("visible");

  await far.click();
  const limit = await frame.locator("html").evaluate((html) => html.scrollHeight - html.clientHeight);
  await expect.poll(position).toBe(limit);
  await expect(status).toHaveText(new RegExp(`^Offset ${limit} · \\d+ changes · 0 repeats$`));
  const clamped = await status.textContent();
  const clampedRevision = (await messages()).at(-1).scroll.revision;
  await far.click();
  await expect.poll(async () => (await messages()).at(-1).scroll.revision).toBeGreaterThan(clampedRevision);
  await expect(status).toHaveText(clamped);

  await toggleMount.click();
  await expect(iframe).toHaveCount(0);
  await toggleMount.click();
  await expect.poll(position).toBe(limit);
  await expect(status).toHaveText(clamped);
  await toggleMount.click();
  await expect(iframe).toHaveCount(0);
  await setOffset.click();
  await toggleMount.click();
  await expect.poll(position).toBe(320);
  await expect(status).toHaveText(/^Offset 320 · \d+ changes · 0 repeats$/);
  const beforeNavigation = (await messages()).at(-1);

  await navigate.click();
  await expect(heading("New document")).toBeVisible();
  await expect.poll(position).toBe(0);
  await expect(status).toHaveText(/^Offset 0 · \d+ changes · 0 repeats$/);
  const settled = await status.textContent();
  await expect.poll(async () => (await messages()).at(-1).channel).not.toBe(beforeNavigation.channel);
  const current = (await messages()).at(-1);
  await frame.locator("body").evaluate((_, inputs) => {
    for (const data of inputs) parent.postMessage(data, "*");
  }, [
    { ...current, channel: beforeNavigation.channel, scroll: { ...current.scroll, y: 450 } },
    { ...current, scroll: { ...beforeNavigation.scroll, y: 900 } },
  ]);
  await expect.poll(async () => (await messages()).at(-1).scroll.y).toBe(900);
  await expect(status).toHaveText(settled);
  await expect(top).toHaveCount(0);
});
