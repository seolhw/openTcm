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
test('import accepts a validated batch without an app password', async () => {
  const req = [Buffer.from(JSON.stringify({
    collection: 'tmc', rows: [{name:'A', taste:'B', meridian:'C'}],
  }))]
  const res = {setHeader(){}, end(body){this.data = JSON.parse(body)}}
  const fake = {async connect(){return {async query(){return {rowCount:1}}, release(){}}}}
  await handleImport(req, res, fake, 'import')
  assert.deepEqual(res.data, {inserted:1, skipped:0})
})
test('mapping uses conversation context and disallows system turns', async () => {
  const history = [{role:'user',content:'中药'}, {role:'assistant',content:'请确认性味'}]
  const input = {headers:['药名','性','归经'],message:'第二列是性味',history}
  await suggest(input, async (_, init) => {
    assert.deepEqual(JSON.parse(init.body).messages.slice(1,-1), history)
    return Response.json({choices:[{message:{content:'{"collection":"tmc","mapping":{"taste":1}}'}}]})
  })
  await assert.rejects(suggest({...input, history:[{role:'system',content:'x'}]}), /对话记录/)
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
   assert.deepEqual((await db.query('SELECT source,user_source FROM '+schema+'.'+collection)).rows[0],{source:'3',user_source:'用户自建'})
   await insertRows(scoped,{collection,rows:[{...row,name:'custom',userSource:'  内部讲义  '}]})
   assert.equal((await db.query("SELECT user_source FROM "+schema+"."+collection+" WHERE name='custom'")).rows[0].user_source,'内部讲义')
   assert.deepEqual(await insertRows(scoped,payload),{inserted:0,skipped:2})
 }
 }finally{await db.query('DROP SCHEMA '+schema+' CASCADE');await db.end()}
})

test('plain text extracts multiple records and checks user-provided values', async () => {
  process.env.DEEPSEEK_API_KEY = 'test'
  const input = {source:'甲 性味乙，丁 性味戊',message:'甲归丙', history:[{role:'assistant',content:'编造'}]}
  const response = (rows) => Response.json({choices:[{message:{content:JSON.stringify({collection:'tmc',rows,reply:'请补充'})}}]})
  const result = await suggest(input,async (_,init)=>{
    assert.equal(JSON.parse(JSON.parse(init.body).messages.at(-1).content).source,input.source)
    return response([{name:'甲',taste:'乙',meridian:'丙',id:1},{name:'丁',taste:'戊',meridian:'编造'}])
  })
  assert.deepEqual(result.rows,[{name:'甲',taste:'乙',meridian:'丙'},{name:'丁',taste:'戊',meridian:''}])
  assert.equal((await suggest(input,async()=>response([]))).collection,null)
  await assert.rejects(suggest(input,async()=>response(Array(101).fill({}))),/100 条/)
  await assert.rejects(suggest({...input,source:'a'.repeat(12001)}),/12000/)
})

test('source mapping supports CSV columns, batch fallback and explicit text evidence', async () => {
  process.env.DEEPSEEK_API_KEY = 'test'
  const model = data => async () => Response.json({choices:[{message:{content:JSON.stringify(data)}}]})
  const csv = await suggest({headers:['名称','组成','主治','出处'],message:'缺省用内部讲义'},
    model({collection:'tmc',mapping:{name:0,composition:1,mainIndication:2},userSource:'内部讲义'}))
  assert.equal(csv.collection,'prescription')
  assert.equal(csv.mapping.userSource,3)
  assert.equal(csv.userSource,'内部讲义')
  const text = await suggest({source:'甲 来源：讲义乙',message:'整理中药'},model({
    collection:'tmc',rows:[{name:'甲',userSource:'讲义乙'},{name:'乙',userSource:'编造来源'}],
  }))
  assert.equal(text.rows[0].userSource,'讲义乙')
  assert.equal(text.rows[1].userSource,undefined)
})
