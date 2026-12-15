import { expect, test } from "@playwright/test";

export async function openPreview(page, firstControl) {
  await test.step("Load the WebGPU preview", async () => {
    const response = await page.goto("/?app=ios");
    expect(response?.ok(), "Preview page returned a successful response").toBe(true);

    // The controls appear only after the WebGPU engine draws the first frame.
    const failure = page.getByText(/^Preview failed:/);
    await expect(firstControl.or(failure).first()).toBeVisible({ timeout: 25_000 });
    expect(await failure.allTextContents(), "Preview startup errors").toEqual([]);
  });
}
