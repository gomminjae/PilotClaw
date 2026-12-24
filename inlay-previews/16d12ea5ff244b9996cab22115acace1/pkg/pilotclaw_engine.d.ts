/* tslint:disable */
/* eslint-disable */

export class BrowserEngine {
    private constructor();
    free(): void;
    [Symbol.dispose](): void;
    advanceAnimation(timestamp: number): boolean;
    static create(canvas: HTMLCanvasElement, display_scale?: number | null): Promise<BrowserEngine>;
    currentLayoutFeedback(): string;
    gestureRegions(x: number, y: number): string;
    hasGestureRegions(): boolean;
    hasLayoutAnimation(): boolean;
    hasMultitouchRegions(): boolean;
    hitTest(x: number, y: number): number | undefined;
    inspect(): string;
    measureLayout(json: string, retain_scroll: boolean): string;
    registerBitmap(id: number, encoded: Uint8Array | number[], scale: number): void;
    registerCatalogImage(name: string, path: string, encoded: Uint8Array | number[], scale: number, point_width?: number | null, point_height?: number | null): void;
    registerFont(encoded: Uint8Array | number[]): void;
    registerImage(name: string, encoded: Uint8Array | number[]): void;
    registerRemoteImage(id: number, encoded: Uint8Array | number[], scale: number): Float64Array;
    registerUnavailableImage(name: string, error: string): void;
    releaseBitmap(id: number): void;
    releaseRemoteImage(id: number): void;
    scrollViewports(): string;
    setDisplayScale(scale: number): void;
    setSafeArea(json: string): void;
    setScene(json: string): void;
    setScrollOffsets(json: string): boolean;
    setTree(json: string, animation: string | null | undefined, timestamp: number, page_changed: boolean): boolean;
}

export type InitInput = RequestInfo | URL | Response | BufferSource | WebAssembly.Module;

export interface InitOutput {
    readonly memory: WebAssembly.Memory;
    readonly __wbg_browserengine_free: (a: number, b: number) => void;
    readonly browserengine_advanceAnimation: (a: number, b: number) => [number, number, number];
    readonly browserengine_create: (a: any, b: number, c: number) => any;
    readonly browserengine_currentLayoutFeedback: (a: number) => [number, number, number, number];
    readonly browserengine_gestureRegions: (a: number, b: number, c: number) => [number, number, number, number];
    readonly browserengine_hasGestureRegions: (a: number) => number;
    readonly browserengine_hasLayoutAnimation: (a: number) => number;
    readonly browserengine_hasMultitouchRegions: (a: number) => number;
    readonly browserengine_hitTest: (a: number, b: number, c: number) => number;
    readonly browserengine_inspect: (a: number) => [number, number, number, number];
    readonly browserengine_measureLayout: (a: number, b: number, c: number, d: number) => [number, number, number, number];
    readonly browserengine_registerBitmap: (a: number, b: number, c: number, d: number, e: number) => [number, number];
    readonly browserengine_registerCatalogImage: (a: number, b: number, c: number, d: number, e: number, f: number, g: number, h: number, i: number, j: number, k: number, l: number) => [number, number];
    readonly browserengine_registerFont: (a: number, b: number, c: number) => [number, number];
    readonly browserengine_registerImage: (a: number, b: number, c: number, d: number, e: number) => [number, number];
    readonly browserengine_registerRemoteImage: (a: number, b: number, c: number, d: number, e: number) => [number, number, number, number];
    readonly browserengine_registerUnavailableImage: (a: number, b: number, c: number, d: number, e: number) => void;
    readonly browserengine_releaseBitmap: (a: number, b: number) => void;
    readonly browserengine_releaseRemoteImage: (a: number, b: number) => void;
    readonly browserengine_scrollViewports: (a: number) => [number, number, number, number];
    readonly browserengine_setDisplayScale: (a: number, b: number) => [number, number];
    readonly browserengine_setSafeArea: (a: number, b: number, c: number) => [number, number];
    readonly browserengine_setScene: (a: number, b: number, c: number) => [number, number];
    readonly browserengine_setScrollOffsets: (a: number, b: number, c: number) => [number, number, number];
    readonly browserengine_setTree: (a: number, b: number, c: number, d: number, e: number, f: number, g: number) => [number, number, number];
    readonly wasm_bindgen__convert__closures_____invoke__h0ff4613eed054f3d: (a: number, b: number, c: any) => [number, number];
    readonly wasm_bindgen__convert__closures_____invoke__h0ff4613eed054f3d_27: (a: number, b: number, c: any) => [number, number];
    readonly wasm_bindgen__convert__closures_____invoke__h0ff4613eed054f3d_28: (a: number, b: number, c: any) => [number, number];
    readonly wasm_bindgen__convert__closures_____invoke__h3dceed28a0d2c515: (a: number, b: number, c: any, d: any) => void;
    readonly wasm_bindgen__convert__closures_____invoke__hd2716281fd1cfe14: (a: number, b: number, c: any) => [number, number];
    readonly __wbindgen_malloc: (a: number, b: number) => number;
    readonly __wbindgen_realloc: (a: number, b: number, c: number, d: number) => number;
    readonly __wbindgen_free: (a: number, b: number, c: number) => void;
    readonly __wbindgen_exn_store: (a: number) => void;
    readonly __externref_table_alloc: () => number;
    readonly __wbindgen_externrefs: WebAssembly.Table;
    readonly __wbindgen_destroy_closure: (a: number, b: number) => void;
    readonly __externref_table_dealloc: (a: number) => void;
    readonly __wbindgen_start: () => void;
}

export type SyncInitInput = BufferSource | WebAssembly.Module;

/**
 * Instantiates the given `module`, which can either be bytes or
 * a precompiled `WebAssembly.Module`.
 *
 * @param {{ module: SyncInitInput }} module - Passing `SyncInitInput` directly is deprecated.
 *
 * @returns {InitOutput}
 */
export function initSync(module: { module: SyncInitInput } | SyncInitInput): InitOutput;

/**
 * If `module_or_path` is {RequestInfo} or {URL}, makes a request and
 * for everything else, calls `WebAssembly.instantiate` directly.
 *
 * @param {{ module_or_path: InitInput | Promise<InitInput> }} module_or_path - Passing `InitInput` directly is deprecated.
 *
 * @returns {Promise<InitOutput>}
 */
export default function __wbg_init (module_or_path?: { module_or_path: InitInput | Promise<InitInput> } | InitInput | Promise<InitInput>): Promise<InitOutput>;
