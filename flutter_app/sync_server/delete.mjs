function reject(message, publicStatus) {
  throw Object.assign(new Error(message), { publicStatus })
}

// The caller verifies the Payload user. Only one reviewed, unchanged import may be removed.
export async function deleteImported(db, body) {
  const { collection, id, name, updatedAt, confirmed } = body ?? {}
  if (!['tmc', 'prescription'].includes(collection) || !Number.isSafeInteger(id) ||
      id < 1 || id > 2147483647 || confirmed !== true || typeof name !== 'string' ||
      !name.trim() || typeof updatedAt !== 'string' || !Number.isFinite(Date.parse(updatedAt))) {
    reject('请先选择并确认一条有效的自建资料', 400)
  }
  const result = await db.query(`
    WITH removed AS (
      DELETE FROM public.${collection}
      WHERE id=$1 AND name=$2 AND source='3' AND updated_at=$3::timestamptz
      RETURNING id
    ), clean_index AS (
      DELETE FROM public.search WHERE id IN (
        SELECT parent_id FROM public.search_rels
        WHERE ${collection}_id IN (SELECT id FROM removed)
      )
    )
    SELECT id FROM removed`, [id, name, updatedAt])
  if (!result.rowCount) reject('资料已变更、已删除或不是自建资料，请重新查询', 409)
  return { collection, id, deleted: true }
}
