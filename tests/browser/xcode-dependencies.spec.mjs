import { expect, test } from "@playwright/test";
import { execFile } from "node:child_process";
import { cp, readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { openPreview } from "./preview.mjs";

test("SwiftUI renders through local Xcode modules with a native SDK link declaration", async ({ page }) => {
  const next = page.getByRole("button", { name: "Advance to 1", exact: true });
  await openPreview(page, next);
  await expect(page.getByText("Score 0", { exact: true })).toBeVisible();
  await next.click();
  await expect(page.getByRole("button", { name: "Advance to 2", exact: true })).toBeVisible();
  await expect(page.getByText("Score 1", { exact: true })).toBeVisible();
});

test("an unconditional native SDK import fails during guest compilation", async ({}, testInfo) => {
  test.setTimeout(300_000);
  const fixture = testInfo.outputPath("xcode-dependencies");
  await cp(new URL("../../examples/xcode-dependencies/", import.meta.url), fixture, { recursive: true });
  const swift = join(fixture, "Libraries/Text/ScoreText.swift");
  await writeFile(swift, `import CFNetwork\n${await readFile(swift, "utf8")}`);

  const result = await promisify(execFile)("cargo", [
    "run", "--quiet", "--locked", "--manifest-path", "engine/Cargo.toml", "--bin", "pilotclaw", "--",
    "compat", join(fixture, "DependencyPreview.xcodeproj"), "--target", "DependencyPreview", "--json",
  ], { cwd: fileURLToPath(new URL("../../", import.meta.url)) }).catch((error) => error);
  expect(result).toMatchObject({
    code: 1,
    stderr: expect.stringMatching(/skipping native SDK link declaration .*CFNetwork\.framework for Wasm/),
  });
  expect(JSON.parse(result.stdout)).toMatchObject({
    passed: false,
    phase: "swift-build",
    diagnostics: expect.arrayContaining([expect.stringContaining("no such module 'CFNetwork'")]),
  });
});
