import { test } from 'node:test'
import assert from 'node:assert/strict'
import { randomBytes } from 'node:crypto'
import { suggest,insertRows,handleImport } from './import.mjs'
import { db } from './db.mjs'

test('DeepSeek only gets headers and mapping; unrecognized fields discarded', async()=>{
 process.env.DEEPSEEK_API_KEY='test'
 const data=await suggest({headers:['药名','性味','归经'],message:'中药',rows:['private']},async(url,init)=>{
   assert.equal(url,'https://api.deepseek.com/chat/completions')
   assert.ok(!init.body.includes('private'))
   return Response.json({choices:[{message:{content:JSON.stringify({collection:'tmc',mapping:{id:0,name:0,taste:1,meridian:2,source:5}})}}]})
 })
 assert.deepEqual(data.mapping,{name:0,taste:1,meridian:2})
})
test('reject unauthenticated requests before access',async()=>{
 process.env.IMPORT_TOKEN='test-only'
 const res={setHeader(){},writeHead(code){this.code=code;return this},end(){}}
 await handleImport({headers:{}},res,null,'import')
 assert.equal(res.code,401)
})
test('allowlisted inserts, required fields and retries in isolated schema',async()=>{
 const schema='import_test_'+randomBytes(8).toString('hex')
 await db.query('CREATE SCHEMA '+schema)
 try{
 const scoped={async connect(){
   const c=await db.connect()
   return {query:(q,p)=>c.query(q.replaceAll('public.',schema+'.'),p),release:()=>c.release()}
 }}
 for(const collection of ['tmc','prescription']){
   await db.query(`CREATE TABLE ${schema}.${collection} AS SELECT * FROM public.${collection} WITH NO DATA`)
   const row=collection==='tmc'?{name:"test'1",taste:'A',meridian:'B'}:{name:'test2',composition:'C',mainIndication:'D'}
   await assert.rejects(insertRows(scoped,{collection,rows:[{}]}))
   const payload={collection,rows:[row,row]}
   assert.deepEqual(await insertRows(scoped,payload),{inserted:1,skipped:1})
   assert.deepEqual(await insertRows(scoped,payload),{inserted:0,skipped:2})
 }
 }finally{await db.query('DROP SCHEMA '+schema+' CASCADE');await db.end()}
})
