import { setTimeout as sleep } from 'node:timers/promises'
import pg from 'pg'

const transient = new Set(['57P01', '57P02', '57P03', 'ECONNRESET', 'ETIMEDOUT', 'EAI_AGAIN'])

export async function readHistory() {
  if (!process.env.POSTGRES_URL) throw new Error('Missing POSTGRES_URL')
  const client = new pg.Client({
    connectionString: process.env.POSTGRES_URL,
    connectionTimeoutMillis: 10000,
    statement_timeout: 10000,
  })
  try {
    await client.connect()
    const { rows } = await client.query('SELECT name, batch FROM "payload_migrations"')
    return rows
  } catch (error) {
    // On a fresh database Payload creates the migration table itself.
    if (error.code === '42P01') return []
    throw error
  } finally {
    await client.end()
  }
}

export async function checkMigrations(files, read = readHistory, wait = sleep) {
  // Match Payload 3.28's readMigrationFiles naming rules.
  const names = files
    .filter((file) => /\.[jt]s$/.test(file) && !/^index\.[jt]s$/.test(file))
    .map((file) => file.split('.')[0])

  for (let attempt = 1; ; attempt++) {
    try {
      const rows = await read()
      if (rows.some((row) => Number(row.batch) === -1)) {
        throw new Error(
          'Payload dev schema push detected. Review migrations manually before deployment.',
        )
      }
      const applied = new Set(rows.map((row) => row.name))
      return names.filter((name) => !applied.has(name))
    } catch (error) {
      const shutdown = error.code === '08P01' && /server shutting down/i.test(error.message)
      if (attempt >= 3 || !(shutdown || transient.has(error.code))) throw error
      console.warn('Migration history read interrupted (%s). Retrying...', error.code)
      await wait(attempt * 2000)
    }
  }
}
