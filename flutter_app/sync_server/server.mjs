import { handleImport } from './import.mjs'
import { createServer } from 'node:http'
import { gzip } from 'node:zlib'
import { promisify } from 'node:util'
import { db } from './db.mjs'
import { status, page, prune } from './queries.mjs'

const compress = promisify(gzip)
let cached, expires = 0, pending
async function versions() {
  if (Date.now() < expires) return cached
  pending ??= status(db).then(data => {
    cached = data
    expires = Date.now()+1500
    return data
  }).finally(()=>{pending=undefined})
  return pending
}
function cleanup() {
  prune(db).catch(err => console.error('Sync cleanup failed',err.code))
}
setInterval(cleanup, 3600000).unref()
cleanup()

createServer(async (req,res) => {
  const origin = req.headers.origin
  if (origin && (origin === process.env.WEB_ORIGIN ||
      /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin))) {
    res.setHeader('Access-Control-Allow-Origin',origin)
  }
  res.setHeader('Vary','Origin, Accept-Encoding')
  res.setHeader('Cache-Control','no-store')
  try {
    const {pathname,searchParams:q} = new URL(req.url,'http://localhost')
    if (pathname==='/sync/map'||pathname==='/sync/import'||pathname==='/sync/delete') {
      if(req.method==='OPTIONS'){
        res.setHeader('Access-Control-Allow-Headers','Authorization, Content-Type')
        res.setHeader('Access-Control-Allow-Methods','POST')
        return res.writeHead(204).end()
      }
      if(req.method==='POST'){
        if(pathname==='/sync/delete' && req.headers['content-type']?.split(';')[0].trim()!=='application/json') return res.writeHead(415).end()
        await handleImport(req,res,db,pathname.split('/').at(-1))
        if(pathname!=='/sync/map') expires=0
        return
      }
    }
    if (req.method !== 'GET') return res.writeHead(405).end()
    let data
    if (pathname === '/sync/status') data = await versions()
    else if (pathname === '/sync/full' || pathname === '/sync/changes') {
      const full = pathname === '/sync/full'
      data = await page(db,q.get('collection'),full,Number(q.get(full?'after':'since') ?? 0),Number(q.get('limit') ?? 500))
      if (!data) return res.writeHead(400).end()
    } else return res.writeHead(404).end()
    const body = JSON.stringify(data)
    res.setHeader('Content-Type','application/json; charset=utf-8')
    if (body.length > 1024 && /\bgzip\b/.test(req.headers['accept-encoding'] || '')) {
      const bytes = await compress(body)
      res.setHeader('Content-Encoding','gzip')
      res.end(bytes)
    } else res.end(body)
  } catch (err) {
    console.error('Sync unavailable',err.code)
    res.writeHead(503).end()
  }
}).listen(Number(process.env.SYNC_PORT || 8787),process.env.SYNC_HOST || '127.0.0.1',
  function(){console.log('Open TCM sync listening on port',this.address().port)})


