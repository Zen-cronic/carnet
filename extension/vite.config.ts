// Builds the extension into dist/: the popup and side panel pages, and background.js (the service worker)
// at a fixed name for the manifest. Everything is bundled; nothing is loaded from the network.
import { defineConfig } from "vite";
import { resolve } from "node:path";

const here = import.meta.dirname;

export default defineConfig({
  base: "",
  build: {
    outDir: "dist",
    emptyOutDir: true,
    target: "chrome138",
    modulePreload: false,
    assetsInlineLimit: 0,
    rollupOptions: {
      input: {
        popup: resolve(here, "popup.html"),
        sidepanel: resolve(here, "sidepanel.html"),
        mic: resolve(here, "mic.html"),
        background: resolve(here, "src/background.ts"),
      },
      output: {
        entryFileNames: (chunk) => (chunk.name === "background" ? "background.js" : "assets/[name]-[hash].js"),
      },
    },
  },
  server: { port: 47233, strictPort: true, fs: { allow: [resolve(here, "..")] } },
});
