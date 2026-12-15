export async function loadGuest(directory, name, framePrefix = "") {
  const [{ ConsoleStdout, File, OpenFile, WASI }, response] = await Promise.all([
    import(`${directory}/wasi/index.js`),
    fetch(`${directory}/${name}`),
  ]);
  if (!response.ok) {
    throw new Error(`Could not load ${name} (${response.status}). Build the app before opening its preview.`);
  }

  let frame;
  const input = new OpenFile(new File(new Uint8Array()));
  const wasi = new WASI([], [], [
    input,
    ConsoleStdout.lineBuffered((line) => {
      if (line.startsWith(framePrefix)) frame = line.slice(framePrefix.length);
      else if (line) console.debug(line);
    }),
    ConsoleStdout.lineBuffered((line) => { console.error(line); }),
  ]);
  const { instance } = await WebAssembly.instantiateStreaming(response, {
    wasi_snapshot_preview1: wasi.wasiImport,
  });
  wasi.initialize(instance);

  return {
    run(name, ...args) {
      frame = undefined;
      const status = instance.exports[name](...args);
      return { status, frame };
    },
    sendInput(value) {
      const bytes = new TextEncoder().encode(value);
      wasi.fds[0] = new OpenFile(new File(bytes));
      return bytes.length;
    },
  };
}
