import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test.beforeEach(async ({ page }, info) => {
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  await openPreview(page, page.getByRole("searchbox", { name: "Find a trail" }), path);
});

test("UIKit navigation search keeps editing through table updates, selection, and Back", async ({ page }) => {
  const search = page.getByRole("searchbox", { name: "Find a trail" });
  const button = (name) => page.getByRole("button", { name, exact: true });
  const ridge = button("Alpine Ridge");
  const cedar = button("Cedar Loop");
  await expect(search).toHaveAttribute("placeholder", "Find a trail");
  await expect(cedar).toBeVisible();
  await search.click();
  await search.pressSequentially("ALP");
  await expect(search).toHaveValue("ALP");
  await expect(search).toBeFocused();
  await expect(cedar).toHaveCount(0);
  await expect(ridge).toBeVisible();

  await button("Alpine Lake").click();
  await expect(page.getByText("Selected Alpine Lake", { exact: true })).toBeVisible();
  await expect(search).toBeFocused();
  await page.keyboard.type("ine");
  await expect(search).toHaveValue("ALPine");

  await ridge.click();
  await expect(search).toHaveCount(0);
  await expect(page.getByText("Alpine Ridge", { exact: true })).toBeVisible();
  await button("Trails").click();
  await expect(search).toBeFocused();
  await expect(search).toHaveValue("ALPine");
  await expect(cedar).toHaveCount(0);

  await page.keyboard.type("zzz");
  await expect(ridge).toHaveCount(0);
  await expect(search).toBeFocused();
  await search.fill("");
  await expect(cedar).toBeVisible();
  await expect(search).toBeFocused();

  await ridge.press("Enter");
  await expect(search).toHaveCount(0);
  await button("Trails").press("Enter");
  await expect(search).toBeVisible();
  await expect(search).not.toBeFocused();
  await expect(page.getByText(/^Preview failed:/)).toHaveCount(0);
});

test("UIKit collection search handles programmatic text, disabled input, and keyboard navigation", async ({ page }) => {
  const tableSearch = page.getByRole("searchbox", { name: "Find a trail" });
  const gridSearch = page.getByRole("searchbox", { name: "Find a grid trail" });
  const button = (name) => page.getByRole("button", { name, exact: true });
  const river = button("River Walk");
  await button("Open trail grid").click();
  await expect(tableSearch).toHaveCount(0);
  await expect(gridSearch).not.toBeFocused();
  await expect(river).toBeVisible();

  await button("Find cedar").click();
  await expect(gridSearch).toHaveValue("cedar");
  await expect(river).toHaveCount(0);
  await gridSearch.fill("river");
  await river.click();
  await expect(page.getByText("Selected River Walk", { exact: true })).toBeVisible();
  await expect(gridSearch).toBeFocused();

  await button("Disable search").click();
  await expect(gridSearch).toBeDisabled();
  await expect(gridSearch).not.toBeFocused();
  await page.keyboard.type("zzz");
  await expect(gridSearch).toHaveValue("river");
  await expect(river).toBeVisible();
  await button("Enable search").click();
  await expect(gridSearch).toBeEnabled();
  await expect(gridSearch).not.toBeFocused();
  await gridSearch.focus();
  await page.keyboard.press("Shift+Tab");
  await expect(gridSearch).not.toBeFocused();
  await button("Trails").click();
  await expect(gridSearch).toHaveCount(0);
  await expect(tableSearch).not.toBeFocused();
  await expect(tableSearch).toHaveValue("");
  await expect(page.getByText(/^Preview failed:/)).toHaveCount(0);
});
