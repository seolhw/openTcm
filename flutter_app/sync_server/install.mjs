import { readFile } from 'node:fs/promises'
import { db } from './db.mjs'
const client = await db.connect()
try {
  await client.query('BEGIN')
  const { rows } = await client.query("SELECT to_regnamespace('open_tcm_sync') AS existing")
  if (!rows[0].existing) {
    await client.query(await readFile(new URL('install.sql',import.meta.url),'utf8'))
    console.log('Installed sync triggers')
  }
  await client.query('SELECT collection,epoch,version,floor FROM open_tcm_sync.sync_versions')
  await client.query('COMMIT')
} catch (err) {
  await client.query('ROLLBACK')
  throw err
} finally {
  client.release()
  await db.end()
}
