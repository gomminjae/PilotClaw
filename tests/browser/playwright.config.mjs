import { defineConfig } from "@playwright/test";
import { fileURLToPath } from "node:url";

const linuxCI = Boolean(process.env.CI) && process.platform === "linux";
const browserGroup = process.env.PILOTCLAW_BROWSER_GROUP;
const workspace = fileURLToPath(new URL("../../", import.meta.url));

export default defineConfig({
  testDir: ".",
  globalSetup: "./preview-scratch.mjs",
  reporter: [["list", { printSteps: true }]],
  workers: 1,
  timeout: 60_000,
  use: {
    channel: linuxCI ? "chromium" : "chrome",
    ...(linuxCI ? {
      launchOptions: {
        // The Ubuntu runner uses SwiftShader to draw WebGPU canvases without a GPU.
        args: [
          "--enable-unsafe-webgpu",
          "--use-angle=swiftshader",
          "--enable-unsafe-swiftshader",
          "--use-vulkan=swiftshader",
          "--enable-features=Vulkan",
        ],
      },
    } : {}),
    trace: "retain-on-failure",
    screenshot: "only-on-failure",
    actionTimeout: 10_000,
    navigationTimeout: 15_000,
  },
  projects: [
    previewProject("ios-navigation", 8034),
    previewProject("ios-checklist", 8010),
    previewProject("uikit-guests", 8011),
    previewProject("uikit-images", 8023),
    previewProject("ios-images", 8014),
    previewProject("ios-images", 8015, { exported: true }),
    previewProject("ios-colors", 8016),
    previewProject("ios-layout", 8017),
    previewProject("ios-adaptive-layout", 8046),
    previewProject("ios-adaptive-layout", 8047, { exported: true }),
    previewProject("ios-text-layout", 8049),
    previewProject("ios-text-layout", 8050, { exported: true }),
    previewProject("ios-async-images", 8052),
    previewProject("ios-async-images", 8053, { exported: true }),
    previewProject("ios-imageio", 8055),
    previewProject("ios-imageio", 8056, { exported: true }),
    previewProject("ios-static-kingfisher", 8058, { staticKingfisher: true }),
    previewProject("ios-static-kingfisher", 8059, { exported: true, staticKingfisher: true }),
    previewProject("ios-shapes", 8018),
    previewProject("ios-offsets", 8039),
    previewProject("ios-offsets", 8040, { exported: true }),
    previewProject("ios-animation", 8041),
    previewProject("ios-animation", 8042, { exported: true }),
    previewProject("ios-representable", 8070),
    previewProject("ios-representable", 8071, { exported: true }),
    previewProject("ios-controller-representable", 8094),
    previewProject("ios-controller-representable", 8095, { exported: true }),
    previewProject("ios-webkit", 8073),
    previewProject("ios-webkit", 8074, { exported: true }),
    previewProject("ios-drag", 8078),
    previewProject("ios-drag", 8079, { exported: true }),
    previewProject("ios-gestures", 8110),
    previewProject("ios-gestures", 8111, { exported: true }),
    previewProject("uikit-gestures", 8112),
    previewProject("uikit-gestures", 8113, { exported: true }),
    previewProject("ios-accessibility", 8043),
    previewProject("ios-accessibility", 8044, { exported: true }),
    previewProject("ios-grid", 8032),
    previewProject("ios-scroll", 8114),
    previewProject("ios-scroll", 8115, { exported: true }),
    previewProject("uikit-scroll", 8116),
    previewProject("uikit-scroll", 8117, { exported: true }),
    previewProject("ios-fullscreen-cover", 8093),
    previewProject("ios-observable", 8081),
    previewProject("ios-publisher", 8082),
    previewProject("ios-async", 8035),
    previewProject("ios-async", 8036, { exported: true }),
    previewProject("ios-task-lifecycle", 8037),
    previewProject("ios-task-lifecycle", 8038, { exported: true }),
    previewProject("ios-fonts", 8028, process.platform === "darwin" ? { target: "FontPreview" } : {}),
    previewProject("ios-fonts", 8029, { exported: true }),
    ...(process.platform === "darwin" ? [
      previewProject("xcode-preview", 8020, { target: "TargetPreview" }),
      previewProject("xcode-dependencies", 8026, { target: "DependencyPreview" }),
      previewProject("xcode-workspace", 8027, {
        target: "WorkspacePreview",
        input: "examples/xcode-dependencies/DependencyPreview.xcworkspace",
      }),
      previewProject("xcode-preview", 8021, { target: "TargetPreview", exported: true }),
      previewProject("xcode-host-macros", 8710, { target: "MacroPreview" }),
      previewProject("xcode-host-macros", 8711, { target: "MacroPreview", exported: true }),
      previewProject("xcode-bundle-resources", 8712, { target: "BundleResourcesPreview" }),
      previewProject("xcode-bundle-resources", 8713, { target: "BundleResourcesPreview", exported: true }),
      previewProject("ios-preview-macro", 8714),
      previewProject("ios-preview-macro", 8715, { exported: true }),
      previewProject("ios-foundation-macros", 8119, { exported: true }),
      previewProject("ios-swiftdata", 8122, { exported: true }),
      previewProject("ios-swiftdata-persistence", 8123, {
        exported: true,
        alternateInput: "examples/ios-swiftdata-persistence/PersistenceApp.swift",
      }),
    ] : []),
    previewProject("ios-list", 8118),
    previewProject("ios-module-exports", 8140),
    previewProject("ios-module-exports", 8141, { exported: true }),
    previewProject("ios-dispatch", 8145),
    previewProject("ios-dispatch", 8146, { exported: true }),
    previewProject("ios-transitions", 8134),
    previewProject("ios-transitions", 8135, { exported: true }),
    previewProject("ios-paint-animation", 8160),
    previewProject("ios-paint-animation", 8161, { exported: true }),
    previewProject("ios-opacity", 8162, { exported: true }),
    previewProject("ios-safe-area", 8163),
    previewProject("ios-safe-area", 8164, { exported: true }),
    previewProject("ios-geometry-reader", 8125),
    previewProject("ios-geometry-reader", 8126, { exported: true }),
    previewProject("ios-affine-transform", 8121, { input: "examples/apple-framework-compat/affine-transform" }),
    previewProject("ios-affine-transform", 8122, { input: "examples/apple-framework-compat/affine-transform", exported: true }),
    previewProject("ios-url-session", 8720),
    previewProject("ios-url-session", 8721, { exported: true }),
    previewProject("ios-url-session-delegates", 8722),
    previewProject("ios-url-session-delegates", 8723, { exported: true }),
    previewProject("ios-notifications", 8724),
    previewProject("ios-notifications", 8725, { exported: true }),
    previewProject("uikit-object-associations", 8726),
    previewProject("uikit-object-associations", 8727, { exported: true }),
    previewProject("ios-oslog", 8728),
    previewProject("ios-security", 8729),
    previewProject("ios-security", 8730, { exported: true }),
  ].filter((_, index) => browserGroup === undefined || index % 3 + 1 === Number(browserGroup)),
});

function previewProject(example, port, { exported = false, target, input, staticKingfisher = false, alternateInput } = {}) {
  const baseURL = `http://127.0.0.1:${port}`;
  const source = input ?? (target ? `examples/${example}/${target}.xcodeproj` : `examples/${example}`);
  const selectTarget = target ? ` --target ${target}` : "";
  const compatibility = staticKingfisher ? " --static-kingfisher" : "";
  const output = `"$PILOTCLAW_SMOKE_TMPDIR/export-${example}"`;
  const cli = 'TMPDIR="$PILOTCLAW_SMOKE_TMPDIR" cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw --';
  const alternate = alternateInput ? ` && ${cli} export ${alternateInput} ${output}/other` : "";
  return {
    name: exported ? `${example}-export` : example,
    testMatch: `**/${example}.spec.mjs`,
    use: { baseURL },
    webServer: {
      name: `${example} startup`,
      command: exported
        ? `${cli} export ${source} ${output}${selectTarget}${compatibility}${alternate} && python3 -m http.server --bind 127.0.0.1 --directory ${output} ${port}`
        : `${cli} run ${source} ${port}${selectTarget}${compatibility}`,
      cwd: workspace,
      url: exported ? `${baseURL}/` : `${baseURL}/?app=ios`,
      reuseExistingServer: false,
      stdout: "pipe",
      timeout: 300_000,
    },
  };
}
