import { loadGuest } from "./guest.js";

export async function loadIOSApp(width, height) {
  const guest = await loadGuest("./pkg/ios", "App.wasm", "PILOTCLAW_FRAME ");
  const appFrame = (result) => {
    const frame = result.frame === undefined ? {} : JSON.parse(result.frame);
    if (result.status !== 0 || frame.error || !frame.root) {
      throw new Error(frame.error ?? "The iOS app did not publish its view tree.");
    }
    return { tree: frame.root, message: frame.title || "iOS app ready" };
  };

  const entry = guest.run("__main_argc_argv", 0, 0);
  if (entry.frame) {
    const frame = JSON.parse(entry.frame);
    if (frame.error) throw new Error(frame.error);
  }
  return {
    ...appFrame(guest.run("pilotclaw_app_mount", width, height)),
    tap: (id) => appFrame(guest.run("pilotclaw_app_tap", id)),
    edit: (id, value) => appFrame(guest.run("pilotclaw_app_edit", id, guest.sendInput(value))),
  };
}
