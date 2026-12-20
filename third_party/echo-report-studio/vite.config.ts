import { fileURLToPath, URL } from 'node:url';
import react from '@vitejs/plugin-react';
import packageJson from './package.json';
import { defineConfig, loadEnv } from 'vite';

/**
 * The renderer is shared between three shells:
 *  - browser/dev server (Electron renderer + Capacitor web view in dev)
 *  - Capacitor Android asset bundle  -> relative paths (base: './')
 *  - Electron packaged app           -> file:// protocol (base: './')
 */
export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), 'VITE_');
  return {
    base: './',
    define: {
      // Keep the renderer version aligned with package.json in ordinary builds;
      // release workflows may override it with their version plus build metadata.
      'import.meta.env.VITE_APP_VERSION': JSON.stringify(env.VITE_APP_VERSION || packageJson.version),
      'import.meta.env.VITE_BUILD_NUMBER': JSON.stringify(env.VITE_BUILD_NUMBER || '1'),
    },
    plugins: [react()],
    resolve: {
      alias: {
        '@': fileURLToPath(new URL('./src', import.meta.url)),
      },
    },
    server: {
      host: '0.0.0.0',
      port: 5173,
      // The app is proxied behind the sandbox preview host; allow that origin so
      // the dev server (and any WebSocket HMR connection) is reachable.
      allowedHosts: true,
      cors: true,
      strictPort: false,
    },
    build: {
      outDir: 'dist',
      emptyOutDir: true,
      // Keep asset names deterministic so the Electron/Capacitor bundles resolve reliably.
      assetsDir: 'assets',
      target: 'es2022',
      sourcemap: false,
    },
  };
});
