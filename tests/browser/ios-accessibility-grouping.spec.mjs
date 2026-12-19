import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("combines and replaces child semantics while retaining group bounds and modifier precedence", async ({ page }) => {
  const row = page.getByRole("group", { name: "Article row" });
  await openPreview(page, row, "/?app=ios&height=540");
  await expect(row).toHaveAttribute("data-accessibility-identifier", "article_row");
  await expect(page.locator('[data-accessibility-identifier="old_row_identifier"]')).toHaveCount(0);
  await expect(page.getByRole("group", { name: "Old row label" })).toHaveCount(0);
  expect(await row.boundingBox()).toMatchObject({ width: expect.closeTo(220, 1), height: expect.closeTo(48, 1) });
  await expect(page.getByRole("group", { name: "Spoken headline, Summary" })).toBeVisible();
  await expect(page.getByRole("group", { name: "Replacement group" })).toHaveAttribute(
    "data-accessibility-identifier", "replacement_group",
  );
  await expect(page.getByRole("group", { name: "New label" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Ignored action" })).toHaveCount(0);

  const cdp = await page.context().newCDPSession(page);
  const { nodes } = await cdp.send("Accessibility.getFullAXTree");
  const names = nodes.filter((node) => !node.ignored).map((node) => node.name?.value);
  expect(names.filter((name) => name === "Article row")).toHaveLength(1);
  for (const label of ["Row title", "Row metadata", "Headline", "Decorative detail", "Ignored child label", "Earlier label"]) {
    expect(names).not.toContain(label);
  }

  await page.getByRole("button", { name: "Resize row" }).click();
  await expect.poll(() => row.boundingBox()).toMatchObject({ width: expect.closeTo(260, 1), height: expect.closeTo(48, 1) });

  const combined = page.getByRole("button", { name: "Combined tools, Combined action", exact: true });
  await expect(combined).toHaveAttribute("data-accessibility-identifier", "combined_tools");
  await combined.focus();
  await expect(combined).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(page.getByText("Hits: 1")).toBeVisible();
});

test("contains a nested accessibility subtree and preserves tab order, keyboard actions, and pointer targets", async ({ page }) => {
  const section = page.getByRole("group", { name: "Contained section" });
  await openPreview(page, section, "/?app=ios&height=540");
  expect(await section.boundingBox()).toMatchObject({ width: expect.closeTo(260, 1), height: expect.closeTo(72, 1) });
  const cdp = await page.context().newCDPSession(page);
  const { nodes } = await cdp.send("Accessibility.getFullAXTree");
  const byId = new Map(nodes.map((node) => [node.nodeId, node]));
  const container = nodes.find((node) => node.role?.value === "group" && node.name?.value === "Contained section");
  const children = container.childIds.map((id) => byId.get(id));
  expect(children).toHaveLength(2);
  expect(children[0].childIds.map((id) => byId.get(id).name?.value)).toContain("Container title");
  expect(children[1].name?.value).toBe("Contained actions");
  const actions = children[1].childIds.map((id) => byId.get(id));
  expect(actions.map((node) => node.name?.value)).toEqual(["Contained action", "Unavailable action"]);
  await expect(page.getByRole("button", { name: "Unavailable action" })).toBeDisabled();
  const combinedAction = page.getByRole("button", { name: "Combined action", exact: true });
  await expect(combinedAction).toHaveCount(0);

  await page.keyboard.press("Tab");
  await expect(combinedAction).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(page.getByText("Hits: 1")).toBeVisible();
  await page.keyboard.press("Tab");
  await expect(page.getByRole("button", { name: "Contained action" })).toBeFocused();
  await page.keyboard.press("Space");
  await expect(page.getByText("Hits: 11")).toBeVisible();
  await page.keyboard.press("Tab");
  await expect(page.getByRole("button", { name: "Ignored action" })).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(page.getByText("Hits: 111")).toBeVisible();
  await page.keyboard.press("Tab");
  await expect(page.getByRole("button", { name: "Resize row" })).toBeFocused();
  await expect(page.getByRole("button", { name: "Ignored action" })).toHaveCount(0);
  await page.locator("#app-controls button").filter({ hasText: /^Ignored action$/ }).click();
  await expect(page.getByText("Hits: 211")).toBeVisible();
  await expect(page.getByRole("group", { name: "Replacement group" })).toBeVisible();
});
