import { loadGuest } from "./guest.js";
import { createTaskScheduler } from "./swift-tasks.mjs";

export async function loadSwiftCounter() {
  const tasks = createTaskScheduler((tokens) => {
    for (const token of tokens) {
      if (guest.run("pilotclaw_app_run_task", token).status !== 0) {
        throw new Error("The Swift counter could not resume a task.");
      }
    }
  });
  const guest = await loadGuest("./pkg/swift-counter", "Counter.wasm", "", { pilotclaw_tasks: tasks.imports });
  guest.run("pilotclaw_app_install_executors");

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
