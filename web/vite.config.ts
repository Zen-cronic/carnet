import { resolve } from "node:path";
import { defineConfig } from "vite";

export default defineConfig({
  server: { port: 4863, strictPort: true },
  preview: { port: 4863, strictPort: true },
  build: {
    rollupOptions: {
      input: {
        main: resolve(import.meta.dirname, "index.html"),
        tts: resolve(import.meta.dirname, "checks/tts.html"),
        ondevice: resolve(import.meta.dirname, "checks/ondevice.html"),
      },
    },
  },
});
