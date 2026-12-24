// Run Desktop-managed `dsh plugin --profile desktop ...` commands against this
// project's DSH_TEST checkout without using the installed DeepSeek Harness app.
//
// The development checkout does not ship the installed Desktop CLI carrier, so
// this wrapper supplies the same two pieces the carrier supplies: the Desktop
// profile management permission and the project-local pnpm executable.
//
// Usage:
//   node scripts/dsh-desktop-cli.mjs plugin --profile desktop list
//   node scripts/dsh-desktop-cli.mjs plugin --profile desktop add <path-or-package>
//
// DSH_HOME and DSH_DESKTOP_USER_DATA_DIR must point at DSH_TEST paths. The Desktop
// must be fully stopped because the running application owns the desktop profile.

import { existsSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const projectRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const envRoot = join(projectRoot, 'DSH_TEST')
const checkout = join(envRoot, 'src', 'deepseek-harness')
const cliEntry = join(checkout, 'apps', 'cli', 'lib', 'bin.js')
const pnpmEntry = join(envRoot, 'tools', 'node_modules', 'pnpm', 'bin', 'pnpm.cjs')

if (!existsSync(cliEntry)) {
  console.error(`missing CLI build artifact: ${cliEntry} (run scripts/build-dsh-test.ps1 first)`)
  process.exit(1)
}
if (!existsSync(pnpmEntry)) {
  console.error(`missing project-local pnpm: ${pnpmEntry} (run scripts/setup-dsh-test.ps1 first)`)
  process.exit(1)
}

const forwarded = process.argv.slice(2)
if (forwarded.length === 0) {
  console.error('usage: dsh-desktop-cli.mjs <dsh arguments>')
  process.exit(2)
}

// runCli parses process.argv.slice(2), exactly as the shipped Desktop carrier does.
process.argv = [process.execPath, 'dsh', ...forwarded]

const { runCli } = await import(pathToFileURL(cliEntry).href)
await runCli({
  manageDesktopProfile: true,
  packageManager: { command: process.execPath, args: [pnpmEntry] },
})
