import { browserPreferences, openBrowserStore } from "./swiftdata-store.mjs";

const appBundle = "App.app";
const logPrefix = "PILOTCLAW_LOG ";
const consoleMethods = new Map([
  ["trace", "debug"], ["debug", "debug"], ["info", "info"],
  ["default", "log"], ["notice", "log"], ["warning", "warn"],
  ["error", "error"], ["critical", "error"], ["fault", "error"],
]);

function guestStderr(line) {
  if (line.startsWith(logPrefix)) {
    let entry;
    try {
      entry = JSON.parse(line.slice(logPrefix.length));
    } catch {
      // Fall through to the ordinary stderr handler for malformed records.
    }
    const { level, subsystem, category, message } = entry ?? {};
    const method = consoleMethods.get(level);
    if (method && [subsystem, category, message].every((value) => typeof value === "string")) {
      // Keep guest text out of the console format string.
      console[method]("%s", message, { level, subsystem, category });
      return;
    }
  }
  console.error(line);
}

function bundlePath(path) {
  const components = path.split("/");
  if (components.some((part) => !part || part === "." || part === "..")) {
    throw new Error(`Invalid app bundle resource path "${path}".`);
  }
  return components;
}

async function fetchBundleFiles(directory, filenames) {
  return Promise.all(filenames.map(async (path) => {
    const components = bundlePath(path);
    const encoded = components.map(encodeURIComponent).join("/");
    const response = await fetch(`${directory}/${appBundle}/${encoded}`);
    if (!response.ok) throw new Error(`Could not load app bundle resource "${path}" (${response.status}).`);
    return [components, await response.arrayBuffer()];
  }));
}

export async function loadGuest(directory, name, framePrefix = "", imports = {}, appResources) {
  const fontFiles = appResources?.then(({ fonts = [] }) => Promise.all(fonts.map(async (path) => {
    const url = bundlePath(path).map(encodeURIComponent).join("/");
    const font = await fetch(`${directory}/${url}`);
    if (!font.ok) throw new Error(`Could not load font "${path}" (${font.status}).`);
    return [path, new Uint8Array(await font.arrayBuffer())];
  })));
  const bundle = appResources?.then(async ({ bundleFiles = [], bundles = {} }) => ({
    files: await fetchBundleFiles(directory, bundleFiles),
    directories: Object.keys(bundles).map(bundlePath),
  }));
  const [{ ConsoleStdout, Directory, File, OpenFile, PreopenDirectory, WASI }, response, resources, metadata, fonts] = await Promise.all([
    import(`${directory}/wasi/index.js`),
    fetch(`${directory}/${name}`),
    bundle,
    appResources,
    fontFiles,
  ]);
  if (!response.ok) {
    throw new Error(`Could not load ${name} (${response.status}). Build the app before opening its preview.`);
  }

  let frame;
  const input = new OpenFile(new File(new Uint8Array()));
  const fds = [
    input,
    ConsoleStdout.lineBuffered((line) => {
      if (line.startsWith(framePrefix)) frame = line.slice(framePrefix.length);
      else if (line) console.debug(line);
    }),
    ConsoleStdout.lineBuffered(guestStderr),
  ];
  const args = [];
  if (resources) {
    const root = new Map();
    const entriesAt = (components) => {
      let entries = root;
      for (const part of components) {
        if (!entries.has(part)) entries.set(part, new Map());
        entries = entries.get(part);
      }
      return entries;
    };
    for (const components of resources.directories) entriesAt(components);
    for (const [components, data] of resources.files) {
      entriesAt(components.slice(0, -1)).set(components.at(-1), data);
    }
    const inodes = (entries) => new Map(Array.from(entries, ([path, value]) => [
      path, value instanceof Map
        ? new Directory(inodes(value))
        : new File(value, { readonly: true }),
    ]));
    fds.push(new PreopenDirectory(`/${appBundle}`, inodes(root)));
    args.push(`/${appBundle}/${name}`);
  }
  if (fonts?.length) {
    fds.push(new PreopenDirectory("/PilotClawFonts", new Map(fonts.map(([path, bytes]) =>
      [path.split("/").at(-1), new File(bytes, { readonly: true })],
    ))));
  }
  const wasi = new WASI(args, [], fds);
  const module = await WebAssembly.compileStreaming(response);
  let instance;
  const importedModules = new Set(WebAssembly.Module.imports(module).map(({ module }) => module));
  const store = importedModules.has("pilotclaw_store")
    ? await openBrowserStore(() => instance.exports.memory, metadata?.previewStorageId)
    : undefined;
  const preferences = importedModules.has("pilotclaw_preferences")
    ? browserPreferences(() => instance.exports.memory, metadata?.previewStorageId)
    : undefined;
  try {
    instance = await WebAssembly.instantiate(module, {
      wasi_snapshot_preview1: wasi.wasiImport,
      ...imports,
      ...(store && { pilotclaw_store: store.imports }),
      ...(preferences && { pilotclaw_preferences: preferences.imports }),
    });
    wasi.initialize(instance);
  } catch (error) {
    store?.dispose();
    throw error;
  }

  return {
    observesPreferences: preferences?.observes,
    run(name, ...args) {
      frame = undefined;
      const status = instance.exports[name](...args);
      return { status, frame };
    },
    sendInput(value) {
      const bytes = typeof value === "string" ? new TextEncoder().encode(value) : value;
      wasi.fds[0] = new OpenFile(new File(bytes));
      return bytes.length;
    },
  };
}
