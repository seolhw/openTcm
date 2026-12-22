import { randomBytes } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import assert from 'node:assert/strict'
import { db } from './db.mjs'
import { page, status, prune } from './queries.mjs'
const schema='verify_'+randomBytes(8).toString('hex')
const sql = s=>s.replaceAll('open_tcm_sync',schema).replaceAll('public.',schema+'.')
const scoped={query:(s,params)=>db.query(sql(s),params)}
const a=await db.connect(), b=await db.connect()
try {
  await a.query('BEGIN')
  await a.query('CREATE SCHEMA '+schema)
  for(const t of ['tmc','prescription']) await a.query(`CREATE TABLE ${schema}.${t} AS SELECT * FROM public.${t} WITH NO DATA`)
  const install=sql(await readFile(new URL('install.sql',import.meta.url),'utf8')).replace('CREATE SCHEMA '+schema+';','')
  await a.query(install)
  await a.query('COMMIT')
  const insert=sql("INSERT INTO public.tmc(id,name) VALUES ($1,'test')")
  await a.query('BEGIN')
  await a.query(insert,[1])
  const wait=b.query(insert,[2])
  assert.equal((await status(scoped)).tmc.version,0)
  await a.query('COMMIT')
  await wait
  assert.equal((await status(scoped)).tmc.version,2)
  assert.equal((await page(scoped,'tmc',true,1,1)).upserts[0].id,2)
  await scoped.query("UPDATE public.tmc SET name='edit' WHERE id=1")
  await scoped.query('DELETE FROM public.tmc WHERE id=2')
  const delta=await page(scoped,'tmc',false,2,500)
  assert.equal(delta.upserts[0].name,'edit')
  assert.deepEqual(delta.deletedIds,[2])
  await scoped.query("UPDATE open_tcm_sync.sync_changes SET changed_at=now()-interval '31 days'")
  await prune(scoped)
  assert.equal((await page(scoped,'tmc',false,1,500)).reset,true)
  await scoped.query('TRUNCATE public.tmc')
  assert.equal((await status(scoped)).tmc.floor,5)
  console.log('Isolated concurrent writes, paging, update/delete, expiry and reset passed')
} finally {
  await a.query('ROLLBACK')
  a.release(); b.release()
  await db.query('DROP SCHEMA IF EXISTS '+schema+' CASCADE')
  await db.end()
}
