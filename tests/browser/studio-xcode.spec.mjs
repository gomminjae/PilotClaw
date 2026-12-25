import { expect, test } from "@playwright/test";
import { fileURLToPath } from "node:url";

const fixture = (path) => fileURLToPath(new URL(`../../examples/${path}`, import.meta.url));
const pathInput = (page) => page.getByLabel("Local Xcode project or workspace");

async function openStudio(page) {
  await page.goto("/");
  await page.getByLabel("Project type").selectOption("xcode");
}

async function findTargets(page, path) {
  await pathInput(page).fill(path);
  await page.getByRole("button", { name: "Find app targets" }).click();
}

async function buildTarget(page, name) {
  const targets = page.getByLabel("App target");
  await expect(targets).toBeVisible();
  await targets.selectOption({ label: name });
  await page.getByRole("button", { name: "Build preview", exact: true }).click();
  await expect(page.getByRole("status").getByText("Preview built")).toBeVisible({ timeout: 310_000 });
}

test("selects an Xcode project's app target and copies the running preview to another page", async ({ page, context, baseURL }, info) => {
  await context.grantPermissions(["clipboard-read", "clipboard-write"], { origin: baseURL });
  await openStudio(page);
  await findTargets(page, fixture("missing/Preview.xcodeproj"));
  await expect(page.getByRole("alert")).toContainText("existing local");
  await findTargets(page, fixture("xcode-preview/TargetPreview.xcodeproj"));
  await expect(page.getByLabel("App target").locator("option")).toHaveCount(4);
  await expect(page.getByRole("button", { name: "Build preview", exact: true })).toBeDisabled();
  await buildTarget(page, "FixturePreview");

  const preview = page.frameLocator("#preview");
  await expect(preview.getByRole("button", { name: "Switch fixture image" })).toBeVisible({ timeout: 25_000 });
  const previewURL = await page.getByLabel("Preview link", { exact: true }).inputValue();
  expect(new URL(previewURL).origin).not.toBe(new URL(baseURL).origin);
  const manifest = await page.request.get(new URL("pkg/ios/images.json", previewURL).href);
  expect(manifest.ok()).toBe(true);
  const { files } = await manifest.json();
  const alternate = files.find(({ name }) => name === "Resources/PreviewArt/Alternate");
  expect(alternate).toBeDefined();
  await page.getByRole("button", { name: "Copy link", exact: true }).click();
  await expect(page.getByText("Preview link copied")).toBeVisible();
  expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(previewURL);
  await page.getByRole("button", { name: "Copy embed code" }).click();
  await expect(page.getByText("Embed code copied")).toBeVisible();

  const consumer = await context.newPage();
  try {
    const embedCode = await page.evaluate(() => navigator.clipboard.readText());
    await consumer.goto(baseURL);
    await consumer.setContent(embedCode);
    const frame = consumer.frameLocator("iframe");
    const control = frame.getByRole("button", { name: "Switch fixture image" });
    await expect(control).toBeVisible({ timeout: 25_000 });
    const alternateImage = consumer.waitForResponse((response) => response.url().endsWith(alternate.path));
    await control.click();
    expect((await alternateImage).ok()).toBe(true);
  } finally {
    await consumer.close();
  }

  await page.setViewportSize({ width: 390, height: 844 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);
  const previewBox = await page.locator("#preview").boundingBox();
  const shareBox = await page.getByRole("region", { name: "Share preview" }).boundingBox();
  expect(previewBox.y).toBeLessThan(shareBox.y);
  await preview.getByRole("button", { name: "Switch fixture image" }).scrollIntoViewIfNeeded();
  await page.screenshot({ path: info.outputPath("studio-mobile.png"), fullPage: true });
});

test("runs a workspace app with dependencies in another Xcode project", async ({ page }, info) => {
  await page.setViewportSize({ width: 1280, height: 880 });
  await openStudio(page);
  await findTargets(page, fixture("xcode-dependencies/DependencyPreview.xcworkspace"));
  await buildTarget(page, "WorkspacePreview");
  const preview = page.frameLocator("#preview");
  const advance = preview.getByRole("button", { name: "Advance to 1", exact: true });
  await advance.click({ timeout: 25_000 });
  await expect(preview.getByText("Score 1", { exact: true })).toBeVisible();
  await page.screenshot({ path: info.outputPath("studio-workspace.png"), fullPage: true });
});
