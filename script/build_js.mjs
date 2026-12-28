// Builds the page scripts into app/assets/builds: one entry for the games
// (application.js), one for the other pages (site.js) and shared chunks.
// Rails fingerprints every file, so chunks.json lists them for the import map
// that ApplicationHelper#javascript_entry_tags writes. Source maps are only
// made for the development watcher.
import fs from 'node:fs'
import path from 'node:path'
import * as esbuild from 'esbuild'

const watch = process.argv.includes('--watch')
const outdir = 'app/assets/builds'
const manifestPath = path.join(outdir, 'chunks.json')

const options = {
  entryPoints: ['app/javascript/application.ts', 'app/javascript/site.ts'],
  bundle: true,
  splitting: true,
  minify: !watch,
  sourcemap: watch,
  format: 'esm',
  outdir,
  chunkNames: 'chunk-[hash]',
  publicPath: '/assets',
  loader: { '.js': 'jsx', '.ts': 'ts', '.tsx': 'tsx' },
  jsx: 'automatic',
  metafile: true,
  logLevel: 'info',
  plugins: [{
    name: 'chunks',
    setup(build) {
      build.onEnd(result => {
        if (!result.metafile) return
        const outputs = result.metafile.outputs
        const name = file => path.basename(file)
        const chunks = Object.keys(outputs).map(name).filter(file => /^chunk-.*\.js$/.test(file))
        const entries = {}
        const imports = {}
        for (const [file, output] of Object.entries(outputs)) {
          if (!file.endsWith('.js')) continue
          if (output.entryPoint) entries[output.entryPoint] = name(file)
          imports[name(file)] = output.imports.filter(dep => dep.kind === 'import-statement').map(dep => name(dep.path))
        }
        for (const file of fs.readdirSync(outdir)) {
          const stale = file.endsWith('.map') ? !watch || !fs.existsSync(path.join(outdir, file.slice(0, -4))) || (file.startsWith('chunk-') && !chunks.includes(file.slice(0, -4)))
            : file.startsWith('chunk-') && !chunks.includes(file)
          if (stale) fs.rmSync(path.join(outdir, file))
        }
        fs.writeFileSync(manifestPath, JSON.stringify({ chunks, entries, imports }))
      })
    }
  }]
}

if (watch) {
  const context = await esbuild.context(options)
  await context.watch()
} else {
  await esbuild.build(options)
}
