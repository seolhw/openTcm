import pg from 'pg'
import configPromise from '@payload-config'
import { getPayload } from 'payload'
import { deleteImported } from '../../../../flutter_app/sync_server/delete.mjs'
import { processImport } from '../../../../flutter_app/sync_server/import.mjs'
import { page, prune, status } from '../../../../flutter_app/sync_server/queries.mjs'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'
export const maxDuration = 60

let pool, cached, pending
let expires = 0

function database() {
  if (!process.env.POSTGRES_URL) throw new Error('Missing POSTGRES_URL')
  if (!pool) {
    pool = new pg.Pool({
      connectionString: process.env.POSTGRES_URL,
      connectionTimeoutMillis: 10000,
      statement_timeout: 30000,
      idleTimeoutMillis: 5000,
      max: 3,
    })
    pool.on('error', (err) => console.error('Sync connection error', err.code))
  }
  return pool
}

async function versions() {
  if (Date.now() < expires) return cached
  pending ??= status(database())
    .then((data) => {
      cached = data
      expires = Date.now() + 1500
      return data
    })
    .finally(() => {
      pending = undefined
    })
  return pending
}

function headers(request) {
  const origin = request.headers.get('origin')
  const result = { 'Cache-Control': 'no-store', Vary: 'Origin' }
  if (
    origin &&
    (origin === process.env.WEB_ORIGIN ||
      /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin))
  ) {
    result['Access-Control-Allow-Origin'] = origin
  }
  return result
}

export function OPTIONS(request) {
  return new Response(null, {
    status: 204,
    headers: {
      ...headers(request),
      'Access-Control-Allow-Headers': 'Authorization, Content-Type',
      'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    },
  })
}

async function handle(request, context) {
  const { action } = await context.params
  const reply = (data, status = 200) => Response.json(data, { status, headers: headers(request) })
  const auth = request.headers.get('authorization')
  try {
    if (request.method === 'POST' && action === 'delete') {
      if (!auth?.startsWith('JWT ')) return reply({ error: '删除需要后台账号验证' }, 401)
      const payload = await getPayload({ config: configPromise })
      const { user } = await payload.auth({ headers: new Headers({ authorization: auth }) })
      if (user?.collection !== 'users') return reply({ error: '请重新登录后台账号' }, 401)
      const body = await request.json().catch(() => null)
      const result = await deleteImported(database(), body)
      expires = 0
      return reply(result)
    }
    if (request.method === 'POST' && ['map', 'import'].includes(action)) {
      const result = await processImport(request.body, database(), action)
      if (action === 'import') expires = 0
      return reply(result)
    }
    if (request.method !== 'GET') return reply({ error: 'Method not allowed' }, 405)
    if (action === 'status') return reply(await versions())
    if (action === 'prune') {
      if (!process.env.CRON_SECRET || auth !== 'Bearer ' + process.env.CRON_SECRET) {
        return reply({ error: 'Unauthorized' }, 401)
      }
      await prune(database())
      return reply({ ok: true })
    }
    if (action !== 'full' && action !== 'changes') return reply({ error: 'Not found' }, 404)
    const q = new URL(request.url).searchParams
    const full = action === 'full'
    const cursor = Number(q.get(full ? 'after' : 'since') ?? 0)
    let limit = Number(q.get('limit') ?? 500)
    while (true) {
      const data = await page(database(), q.get('collection'), full, cursor, limit)
      if (!data) return reply({ error: 'Invalid page' }, 400)
      const body = JSON.stringify(data)
      if (Buffer.byteLength(body) <= 4000000) {
        return new Response(body, {
          headers: { ...headers(request), 'Content-Type': 'application/json; charset=utf-8' },
        })
      }
      if (limit === 1) return reply({ error: 'Record too large' }, 413)
      limit = Math.floor(limit / 2)
    }
  } catch (err) {
    if (err.publicStatus) return reply({ error: err.message }, err.publicStatus)
    console.error('Sync failed', action, err.code)
    return reply({ error: '同步服务暂不可用' }, 503)
  }
}

export { handle as GET, handle as POST }
