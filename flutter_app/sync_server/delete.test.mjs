import { test } from 'node:test'
import assert from 'node:assert/strict'
import { db } from './db.mjs'
import { processImport } from './import.mjs'
import { deleteImported } from './delete.mjs'

test('delete only one confirmed, unchanged imported row and its index', async () => {
  const client = await db.connect()
  try {
    await client.query('BEGIN')
    await client.query(`
      CREATE TEMP TABLE search(id int PRIMARY KEY);
      CREATE TEMP TABLE search_rels(parent_id int,tmc_id int,prescription_id int);
      INSERT INTO pg_temp.search VALUES(1),(2),(3);
      INSERT INTO pg_temp.search_rels VALUES(1,1,null),(2,null,1),(3,2,null);
    `)
    const scoped = { query:(sql,args)=>client.query(sql.replaceAll('public.','pg_temp.'),args) }
    for (const collection of ['tmc','prescription']) {
      await client.query(`CREATE TEMP TABLE ${collection}(id int PRIMARY KEY,name text,source text,updated_at timestamptz);
        INSERT INTO pg_temp.${collection} VALUES (1,'same','3','2026-01-01T00:00:00Z'),(2,'same','1','2026-01-01T00:00:00Z'),(3,'same','3','2026-01-01T00:00:00Z'),(4,'same','2','2026-01-01T00:00:00Z')`)
      const input={collection,id:1,name:'same',updatedAt:'2026-01-01T00:00:00Z',confirmed:true}
      for(const patch of [{confirmed:false},{collection:'users'},{id:2,source:'3'},{id:4,source:'3'},{name:'other'},{updatedAt:'2026-03-01T00:00:00Z'}]){
        await assert.rejects(deleteImported(scoped,{...input,...patch}),e=>[400,409].includes(e.publicStatus))
      }
      assert.equal((await processImport([Buffer.from(JSON.stringify(input))], scoped, 'delete')).deleted,true)
      await assert.rejects(deleteImported(scoped,input),e=>e.publicStatus===409)
      assert.equal((await client.query('SELECT * FROM pg_temp.'+collection)).rowCount,3)
    }
    assert.deepEqual((await client.query('SELECT * FROM pg_temp.search')).rows,[{id:3}])
  } finally {
    await client.query('ROLLBACK')
    client.release()
    await db.end()
  }
})
