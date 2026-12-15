import { loadGuest } from "./guest.js";

export async function loadSwiftCounter() {
  const guest = await loadGuest("./pkg/swift-counter", "Counter.wasm");

  const update = (name, ...args) => {
    const { status: count, frame: scene } = guest.run(name, ...args);
    if (count < 0 || scene === undefined) {
      throw new Error("The Swift counter did not publish a scene.");
    }
    return { scene, message: `Swift counter: ${count}` };
  };

  return {
    ...update("pilotclaw_mount"),
    tap: (id) => update("pilotclaw_tap", id),
  };
}
