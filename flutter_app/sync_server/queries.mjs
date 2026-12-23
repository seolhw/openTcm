const columns = {
  prescription: 'b.id,b.name,b.composition,b.main_indication AS "mainIndication",b.effect,b.detailed,b.source,b.user_source AS "userSource"',
  tmc: 'b.id,b.name,b.taste,b.meridian,b.source,b.user_source AS "userSource"',
}
export async function status(db) {
  const {rows} = await db.query('SELECT collection,epoch,version,floor FROM open_tcm_sync.sync_versions')
  return Object.fromEntries(rows.map(r => [r.collection, {epoch:r.epoch, version:Number(r.version), floor:Number(r.floor)}]))
}

// Read the version and rows in a single statement, including on pooled connections.
export async function page(db, collection, full, cursor, limit) {
  if (!Object.hasOwn(columns, collection) || !Number.isSafeInteger(cursor) || cursor < 0 ||
      !Number.isInteger(limit) || limit < 1 || limit > 500) return null
  const fields = columns[collection] + ',b.created_at AS "createdAt",b.updated_at AS "updatedAt"'
  const query = full
    ? `SELECT ${fields} FROM public.${collection} b WHERE b.id > $2 ORDER BY b.id LIMIT $3`
    : `SELECT c.version AS seq,c.record_id AS key,${fields}
       FROM open_tcm_sync.sync_changes c LEFT JOIN public.${collection} b ON b.id=c.record_id
       WHERE c.collection=$1 AND c.version > $2 ORDER BY c.version LIMIT $3`
  const {rows:[r]} = await db.query(`
    SELECT epoch,version,floor,(SELECT json_agg(p) FROM (${query}) p) AS items
    FROM open_tcm_sync.sync_versions WHERE collection=$1`, [collection,cursor,limit])
  const items = r.items ?? []
  const version = Number(r.version)
  if (!full && (cursor < Number(r.floor) || cursor > version)) return {reset:true}
  if (full) return {epoch:r.epoch,version,upserts:items,hasMore:items.length===limit}
  const latest = new Map()
  for (const {seq,key,...row} of items) latest.set(key,row.id===null?null:row)
  const next = items.at(-1)?.seq ?? cursor
  if (next - cursor !== items.length || (!items.length && cursor < version)) return {reset:true}
  return {epoch:r.epoch,version:next,hasMore:next<version,
    upserts:[...latest.values()].filter(Boolean),
    deletedIds:[...latest.keys()].filter(k=>latest.get(k)===null)}
}

export async function prune(db) {
  await db.query(`WITH expired AS (
    DELETE FROM open_tcm_sync.sync_changes
    WHERE (collection,version) IN (
      SELECT collection,version FROM open_tcm_sync.sync_changes
      WHERE changed_at < now()-interval '30 days' ORDER BY changed_at LIMIT 10000
    ) RETURNING collection,version
  ) UPDATE open_tcm_sync.sync_versions v SET floor=greatest(v.floor,e.last)
    FROM (SELECT collection,max(version) AS last FROM expired GROUP BY collection) e
    WHERE v.collection=e.collection`)
}
