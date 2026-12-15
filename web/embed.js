import { loadIOSApp } from "./ios-app.js";
import { startPreview } from "./preview.js";

startPreview(loadIOSApp, { embedded: true });
