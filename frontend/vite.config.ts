import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
  plugins: [react()],
  server: {
    // Same-origin API during local development, mirroring the Kubernetes ingress.
    proxy: {
      "/api": "http://localhost:3000"
    }
  }
});
