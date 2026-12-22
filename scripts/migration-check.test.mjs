import assert from 'node:assert/strict'
import test from 'node:test'
import { checkMigrations } from './migration-check.mjs'

const files = ['index.ts', 'old.ts', 'old.json', 'new.js']
const shutdown = Object.assign(new Error('server shutting down'), { code: '08P01' })

test('uses only Payload migration scripts and skips applied names', async () => {
  const applied = [{ name: 'old' }]
  assert.deepEqual(await checkMigrations(files, async () => applied), ['new'])
  assert.deepEqual(await checkMigrations(files, async () => []), ['old', 'new'])
})

test('recovers from the Neon shutdown while reading history', async () => {
  let reads = 0
  const pending = await checkMigrations(
    files,
    async () => {
      if (++reads === 1) throw shutdown
      return [{ name: 'old' }, { name: 'new' }]
    },
    async () => {},
  )
  assert.deepEqual(pending, [])
  assert.equal(reads, 2)
})

test('persistent shutdown fails after three attempts', async () => {
  let reads = 0
  await assert.rejects(
    checkMigrations(
      files,
      async () => {
        reads++
        throw shutdown
      },
      async () => {},
    ),
    shutdown,
  )
  assert.equal(reads, 3)
})

test('does not suppress bad credentials, other protocol errors or dev pushes', async () => {
  for (const code of ['28P01', '08P01']) {
    const error = Object.assign(new Error('different failure'), { code })
    await assert.rejects(
      checkMigrations(
        files,
        async () => {
          throw error
        },
        assert.fail,
      ),
      error,
    )
  }
  await assert.rejects(
    checkMigrations(files, async () => [{ batch: -1 }]),
    /dev schema/,
  )
})
