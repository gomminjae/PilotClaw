import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("composes roles and selection while preserving control behavior", async ({ page }) => {
  const link = page.getByRole("link", { name: "Advance preview" });
  await openPreview(page, link);
  const heading = page.getByRole("heading", { name: "Activity", level: 2 });
  await expect(heading).toBeVisible();
  await expect(heading).not.toHaveAttribute("aria-current");
  await expect(page.getByRole("img", { name: "Artwork" })).toBeVisible();
  await expect(page.getByRole("link", { name: "Unavailable" })).toBeDisabled();

  const search = page.getByRole("searchbox", { name: "Find activity" });
  await search.fill("Active");
  await expect(page.getByText("Query: Active")).toBeVisible();
  const toggle = page.getByRole("switch", { name: "Alerts", checked: false });
  await toggle.click();
  await expect(page.getByRole("switch", { name: "Alerts", checked: true })).toBeFocused();
  await expect(page.getByText("Alerts on")).toBeVisible();

  await page.keyboard.press("Shift+Tab");
  await expect(search).toBeFocused();
  await page.keyboard.press("Shift+Tab");
  await expect(link).toBeFocused();
  await expect(link).toHaveAttribute("aria-current", "true");
  await page.keyboard.press("Enter");

  const selected = page.getByRole("button", { name: "Advance preview", pressed: true });
  await expect(selected).toBeFocused();
  await expect(selected).not.toHaveAttribute("aria-current");
  await selected.click();

  const control = page.getByRole("group", { name: "Advance preview" });
  await expect(control).toBeFocused();
  await expect(control).not.toHaveAttribute("aria-pressed");
  await expect(page.getByRole("textbox", { name: "Find activity" })).toHaveValue("Active");
  await page.getByRole("button", { name: "Alerts" }).click();
  await expect(page.getByText("Alerts off")).toBeVisible();
});

test("updates the accessible loading label without an announcing live region", async ({ page }) => {
  const advance = page.getByRole("link", { name: "Advance preview" });
  await openPreview(page, advance);
  const loading = page.locator('[data-accessibility-identifier="loading_view"]');
  const cdp = await page.context().newCDPSession(page);
  await expect(loading).toHaveAttribute("aria-live", "off");
  await expect(loading).toMatchAriaSnapshot(`- text: Loading 0`);
  expect(await loading.boundingBox()).toMatchObject({ width: 50, height: 50 });
  const initialNode = await loading.elementHandle();

  await advance.click();
  await expect(loading).toMatchAriaSnapshot(`- text: Loading 1`);
  await expect.poll(async () => {
    const { nodes } = await cdp.send("Accessibility.getFullAXTree");
    const current = nodes.find((node) => node.role?.value === "StaticText" && node.name?.value === "Loading 1");
    return Boolean(current) && !nodes.some((node) => node.name?.value === "Loading 0");
  }).toBe(true);
  await expect(loading).toHaveAttribute("aria-live", "off");
  await expect(page.locator('#app-controls [aria-live="polite"], #app-controls [aria-live="assertive"]')).toHaveCount(0);
  await expect(page.locator("#app-controls").getByRole("status")).toHaveCount(0);
  await expect(page.locator("#app-controls").getByRole("alert")).toHaveCount(0);

  await page.getByRole("button", { name: "Advance preview" }).click();
  await expect(loading).toMatchAriaSnapshot(`- text: Loading 2`);
  await expect(loading).not.toHaveAttribute("aria-live");
  expect(await loading.evaluate((element, initial) => element === initial, initialNode)).toBe(true);
});
