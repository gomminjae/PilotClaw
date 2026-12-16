import { startPreview } from "./preview.js";

async function loadApp(width, height, engine) {
  const selected = new URLSearchParams(location.search).get("app");
  if (selected === "ios") {
    const { loadIOSApp } = await import("./ios-app.js");
    return loadIOSApp(width, height, engine);
  }
  if (selected === "counter") {
    const { loadSwiftCounter } = await import("./swift-counter.js");
    return loadSwiftCounter();
  }

  const response = await fetch("./scene.json");
  if (!response.ok) {
    throw new Error(`Could not load scene (${response.status}).`);
  }
  return { scene: await response.text(), message: "WebGPU ready. Tap either rectangle." };
}

startPreview(loadApp);
