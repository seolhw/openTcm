import 'dotenv/config'
import { readdir } from 'node:fs/promises'
import { execFileSync } from 'node:child_process'
import { checkMigrations } from './migration-check.mjs'

const files = await readdir(new URL('../src/migrations/', import.meta.url))
const pending = await checkMigrations(files)
if (!pending.length) {
  console.log('All Payload migrations are already applied.')
} else {
  console.log('Pending Payload migrations:', pending.join(', '))
  // Never retry the mutating CLI. An unsuccessful migration must fail the build.
  execFileSync(process.execPath, ['node_modules/payload/bin.js', 'migrate'], {
    stdio: 'inherit',
    env: { ...process.env, NODE_OPTIONS: '--no-deprecation' },
  })
}
