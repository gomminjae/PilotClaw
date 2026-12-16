const appBundle = "App.app";

async function fetchBundleFiles(directory, filenames) {
  return Promise.all(filenames.map(async (path) => {
    const components = path.split("/");
    if (components.some((part) => !part || part === "." || part === "..")) {
      throw new Error(`Invalid app bundle resource path "${path}".`);
    }
    const encoded = components.map(encodeURIComponent).join("/");
    const response = await fetch(`${directory}/${appBundle}/${encoded}`);
    if (!response.ok) throw new Error(`Could not load app bundle resource "${path}" (${response.status}).`);
    return [components, await response.arrayBuffer()];
  }));
}

export async function loadGuest(directory, name, framePrefix = "", imports = {}, bundleFiles) {
  const [{ ConsoleStdout, Directory, File, OpenFile, PreopenDirectory, WASI }, response, resources] = await Promise.all([
    import(`${directory}/wasi/index.js`),
    fetch(`${directory}/${name}`),
    bundleFiles?.then((files) => fetchBundleFiles(directory, files)),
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
    ConsoleStdout.lineBuffered((line) => { console.error(line); }),
  ];
  const args = [];
  if (resources) {
    const root = new Map();
    for (const [components, data] of resources) {
      let entries = root;
      for (const part of components.slice(0, -1)) {
        if (!entries.has(part)) entries.set(part, new Map());
        entries = entries.get(part);
      }
      entries.set(components.at(-1), data);
    }
    const inodes = (entries) => new Map(Array.from(entries, ([path, value]) => [
      path, value instanceof Map
        ? new Directory(inodes(value))
        : new File(value, { readonly: true }),
    ]));
    fds.push(new PreopenDirectory(`/${appBundle}`, inodes(root)));
    args.push(`/${appBundle}/${name}`);
  }
  const wasi = new WASI(args, [], fds);
  const { instance } = await WebAssembly.instantiateStreaming(response, {
    wasi_snapshot_preview1: wasi.wasiImport,
    ...imports,
  });
  wasi.initialize(instance);

  return {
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
