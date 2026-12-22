import { fileURLToPath } from 'node:url'
import pg from 'pg'
import { existsSync } from 'node:fs'
const config=fileURLToPath(new URL('./.env',import.meta.url))
if(existsSync(config))process.loadEnvFile(config)
if (!process.env.POSTGRES_URL) process.loadEnvFile(fileURLToPath(new URL('../../.env', import.meta.url)))
if (!process.env.POSTGRES_URL) throw Error('Missing POSTGRES_URL')
export const db = new pg.Pool({
  connectionString: process.env.POSTGRES_URL, connectionTimeoutMillis: 10000,
  statement_timeout: 30000, max: 5,
})
db.on('error', err => console.error('Database connection error', err.code))


