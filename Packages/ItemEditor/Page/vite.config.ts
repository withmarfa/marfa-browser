import { defineConfig } from 'vite'
import { viteSingleFile } from 'vite-plugin-singlefile'

// One self-contained page, written into the package's `Editor/` resource folder so the app builds without Node. Vite
// keeps the inlined chunks in `dist/` until license collection finishes (`deleteInlinedFiles: false`);
// `scripts/copy-page.mjs` ships only the offline page and the notices. The notice this build writes follows this
// lockfile, and InkKit's own notices cover the dependencies it bundles.
export default defineConfig({
  base: './',
  plugins: [viteSingleFile({ deleteInlinedFiles: false })],
  build: {
    target: 'safari26',
    modulePreload: false,
    cssCodeSplit: false,
    license: { fileName: 'EDITOR-THIRD-PARTY-NOTICES.md' },
    outDir: 'dist',
    emptyOutDir: true,
    rollupOptions: { input: 'editor.html' },
  },
})
