import { mkdtemp, rm } from "node:fs/promises";
import { fileURLToPath } from "node:url";

export default async function setupPreviewScratch() {
  // Playwright stops the server process groups before running this teardown.
  // Clean up the CLI's staged builds even when it cannot exit normally.
  const directory = await mkdtemp(fileURLToPath(new URL("./.preview-", import.meta.url)));
  process.env.PILOTCLAW_SMOKE_TMPDIR = directory;
  return () => rm(directory, { recursive: true, force: true });
}
