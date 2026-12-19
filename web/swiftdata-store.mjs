// Synchronous WASI store ABI. A read returns a byte count, zero for a missing
// store, or a negative status. A write returns zero only after it commits.
const unavailable = -1;
const corrupted = -2;
const quotaExceeded = -3;
const writerBusy = -4;
const keyLimit = 4 * 1024;
const storeLimit = 1024 * 1024;
const prefix = "pilotclaw.swiftdata:";

function storeImports(memory, namespace, storage, writeStatus) {
  const encoder = new TextEncoder();
  const decoder = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true });
  const bytes = (pointer, length) => new Uint8Array(memory().buffer, pointer >>> 0, length);
  const key = (pointer, length) => {
    if (length <= 0 || length > keyLimit) throw new RangeError("Invalid SwiftData store key size.");
    return prefix + JSON.stringify([namespace, decoder.decode(bytes(pointer, length))]);
  };
  return {
    read(keyPointer, keyLength, output, capacity) {
      try {
        const value = storage().getItem(key(keyPointer, keyLength));
        if (value === null) return 0;
        if (!value.length || value.length > storeLimit || !value.isWellFormed()) return corrupted;
        const payload = encoder.encode(value);
        if (payload.length > storeLimit || payload.length > capacity) return corrupted;
        bytes(output, payload.length).set(payload);
        return payload.length;
      } catch {
        return unavailable;
      }
    },
    write(keyPointer, keyLength, input, length) {
      const status = writeStatus();
      if (status !== 0) return status;
      if (length > storeLimit) return quotaExceeded;
      if (length <= 0) return corrupted;
      try {
        const value = decoder.decode(bytes(input, length));
        storage().setItem(key(keyPointer, keyLength), value);
        return 0;
      } catch (error) {
        return error?.name === "QuotaExceededError" ? quotaExceeded : unavailable;
      }
    },
  };
}

export function ephemeralStoreImports(memory) {
  const records = new Map();
  const storage = { getItem: (key) => records.get(key) ?? null, setItem: (key, value) => records.set(key, value) };
  return storeImports(memory, "compat", () => storage, () => 0);
}

export async function openBrowserStore(memory, namespace) {
  let status = unavailable;
  let releaseLock;
  let accessed = false;
  const onRestore = ({ persisted }) => {
    if (persisted && accessed) location.reload();
  };
  const onHide = () => {
    status = unavailable;
    releaseLock?.();
  };
  const dispose = () => {
    onHide();
    window.removeEventListener("pagehide", onHide);
    window.removeEventListener("pageshow", onRestore);
  };
  const storage = () => {
    accessed = true;
    if (status === unavailable) throw new Error("SwiftData storage is unavailable.");
    return window.localStorage;
  };
  if (typeof namespace === "string" && /^[0-9a-f]{64}$/.test(namespace)) {
    try {
      await new Promise((ready, failed) => {
        navigator.locks.request(prefix + namespace, { ifAvailable: true }, (lock) => {
          status = lock ? 0 : writerBusy;
          const held = lock ? new Promise((release) => { releaseLock = release; }) : undefined;
          ready();
          return held;
        }).catch(failed);
      });
      window.addEventListener("pagehide", onHide, { once: true });
      window.addEventListener("pageshow", onRestore);
    } catch {
      status = unavailable;
    }
  }
  return { imports: storeImports(memory, namespace, storage, () => status), dispose };
}
