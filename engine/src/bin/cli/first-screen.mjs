import { existsSync, readFileSync, readSync, writevSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { WASI } from 'node:wasi';

// WASI Preview 1 uses its own errno values and a 32-bit ciovec layout.
const EOVERFLOW = 61;
const EIO = 29;
const FD_WRITE = 1n << 6n;
const writeErrno = {
    EACCES: 2, EAGAIN: 6, EBADF: 8, ECONNRESET: 15, EDESTADDRREQ: 17,
    EDQUOT: 19, EFAULT: 21, EFBIG: 22, EINTR: 27, EINVAL: 28,
    ENOBUFS: 42, ENOMEM: 48, ENOSPC: 51, ENOTCONN: 53, EOVERFLOW, EPERM: 63, EPIPE: 64,
};

function stdioImports(native, getMemory) {
    // Avoid Node's native WASI write path for the probe's stdout and stderr.
    // Keep the mapping in step with native WASI descriptor changes.
    const stdio = new Map([[1, 1], [2, 2]]);
    return {
        ...native,
        fd_close(fd) {
            const errno = native.fd_close(fd);
            if (errno === 0) stdio.delete(fd);
            return errno;
        },
        fd_renumber(from, to) {
            const errno = native.fd_renumber(from, to);
            if (errno === 0 && from !== to) {
                const host = stdio.get(from);
                stdio.delete(from);
                if (host === undefined) stdio.delete(to);
                else stdio.set(to, host);
            }
            return errno;
        },
        fd_fdstat_set_rights(fd, base, inheriting) {
            const errno = native.fd_fdstat_set_rights(fd, base, inheriting);
            if (errno === 0 && (base & FD_WRITE) === 0n) stdio.delete(fd);
            return errno;
        },
        fd_write(fd, iovs, count, written) {
            const host = stdio.get(fd);
            if (host === undefined) return native.fd_write(fd, iovs, count, written);

            const { buffer } = getMemory();
            const view = new DataView(buffer);
            iovs >>>= 0;
            count >>>= 0;
            written >>>= 0;
            if (iovs >= view.byteLength || iovs + count * 8 > view.byteLength
                || written + 4 > view.byteLength) return EOVERFLOW;

            const chunks = [];
            for (let offset = iovs; offset < iovs + count * 8; offset += 8) {
                const start = view.getUint32(offset, true);
                const length = view.getUint32(offset + 4, true);
                if (start >= view.byteLength || start + length > view.byteLength) return EOVERFLOW;
                chunks.push(new Uint8Array(buffer, start, length));
            }

            let size = 0;
            if (chunks.length > 0) {
                try {
                    size = writevSync(host, chunks);
                } catch (error) {
                    return writeErrno[error.code] ?? EIO;
                }
            }
            view.setUint32(written, size, true);
            return 0;
        },
    };
}

const { createTaskScheduler } = await import(pathToFileURL(process.argv[2]));
const { ephemeralPreferenceImports, ephemeralStoreImports } = await import(pathToFileURL(process.argv[4]));
const scheduler = createTaskScheduler(() => {});
// The host sends a length, followed by exactly that many bytes for the guest
// to consume from WASI stdin. EOF (or zero length) ends the layout exchange.
function readLength() {
    const header = Buffer.alloc(4);
    let offset = 0;
    while (offset < header.length) {
        const count = readSync(0, header, offset, header.length - offset);
        if (count === 0) return 0;
        offset += count;
    }
    return header.readUInt32LE();
}
try {
    const fonts = join(dirname(process.argv[1]), 'fonts');
    const wasi = new WASI({
        version: 'preview1',
        args: ['/App.app/App.wasm'],
        preopens: { '/App.app': process.argv[3], ...(existsSync(fonts) ? { '/PilotClawFonts': fonts } : {}) },
    });
    const app = new WebAssembly.Instance(new WebAssembly.Module(readFileSync(process.argv[1])), {
        wasi_snapshot_preview1: stdioImports(wasi.wasiImport, () => app.exports.memory),
        pilotclaw_tasks: scheduler.imports,
        pilotclaw_http: { acknowledge() { throw new Error('HTTP streams need the browser preview.'); } },
        pilotclaw_store: ephemeralStoreImports(() => app.exports.memory),
        pilotclaw_preferences: ephemeralPreferenceImports(() => app.exports.memory),
    });
    wasi.initialize(app);
    app.exports.pilotclaw_app_install_executors();
    if (app.exports.pilotclaw_app_set_images(readLength()) !== 0) {
        process.exitCode = 1;
    } else {
        app.exports.__main_argc_argv(0, 0);
        if (app.exports.pilotclaw_app_mount(320, 420) !== 0) process.exitCode = 1;
        for (let length; !process.exitCode && (length = readLength()) !== 0;) {
            if (app.exports.pilotclaw_app_layout_views(length) !== 0) process.exitCode = 1;
        }
    }
} finally {
    scheduler.dispose();
}
