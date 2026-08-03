import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// Built into panel/dist, which wrangler.toml serves as static assets.
//
// No hashed subdirectories and no code splitting: the panel is small, one
// bundle arrives in one request, and a single file is one less thing to get
// wrong in the Content-Security-Policy.
export default defineConfig({
  plugins: [react()],
  build: {
    outDir: 'dist',
    emptyOutDir: true,
    rollupOptions: {
      output: {
        entryFileNames: 'app.[hash].js',
        chunkFileNames: 'app.[hash].js',
        assetFileNames: 'app.[hash][extname]',
      },
    },
  },
  server: {
    // `npm --prefix panel run dev` against a locally running Worker.
    proxy: { '/api': 'http://127.0.0.1:8787' },
  },
});
