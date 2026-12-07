import path from 'node:path';
import { defineConfig, loadEnv } from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';
export default defineConfig(({ mode }) => {
    const env = loadEnv(mode, process.cwd(), '');
    const appName = env.VITE_APP_NAME;
    const uiBasePath = env.VITE_UI_BASE_PATH;
    if (!appName || !uiBasePath) {
        throw new Error('VITE_APP_NAME and VITE_UI_BASE_PATH must be set.');
    }
    // The dev server's proxy target, from config/local.env. Unset for a build.
    const ordsOrigin = env.ROAD_ORDS_HOST ? new URL(env.ROAD_ORDS_HOST).origin : undefined;
    return {
        plugins: [react(), tailwindcss()],
        // The @ alias is what the shadcn CLI writes into every component it adds.
        resolve: {
            alias: { '@': path.resolve(import.meta.dirname, './src') }
        },
        base: `/ords/${uiBasePath}/ui/${appName}/`,
        server: {
            // In development the API is proxied, so the browser sees one origin, as it will once ORDS
            // serves the app. Every ORDS path except the app itself. The Origin header is rewritten to the
            // target: ORDS refuses origins not in ORIGINS_ALLOWED, and changeOrigin rewrites only Host.
            proxy: ordsOrigin
                ? {
                    [`^/ords/(?!${uiBasePath}/ui/)`]: {
                        target: ordsOrigin,
                        changeOrigin: true,
                        secure: true,
                        headers: { origin: ordsOrigin }
                    }
                }
                : undefined
        }
    };
});
