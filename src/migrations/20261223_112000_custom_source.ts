import { MigrateUpArgs, MigrateDownArgs, sql } from '@payloadcms/db-vercel-postgres'

export async function up({ db }: MigrateUpArgs): Promise<void> {
  await db.execute(sql`
    ALTER TABLE public.tmc ADD COLUMN IF NOT EXISTS user_source varchar;
    ALTER TABLE public.prescription ADD COLUMN IF NOT EXISTS user_source varchar;
    UPDATE public.tmc SET user_source = '用户自建' WHERE source = '3' AND user_source IS NULL;
    UPDATE public.prescription SET user_source = '用户自建' WHERE source = '3' AND user_source IS NULL;
  `)
}

export async function down({ db }: MigrateDownArgs): Promise<void> {
  await db.execute(sql`
    ALTER TABLE public.tmc DROP COLUMN IF EXISTS user_source;
    ALTER TABLE public.prescription DROP COLUMN IF EXISTS user_source;
  `)
}
