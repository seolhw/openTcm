import { MigrateUpArgs, MigrateDownArgs, sql } from '@payloadcms/db-vercel-postgres'

export async function up({ db }: MigrateUpArgs): Promise<void> {
  await db.execute(sql`
    ALTER TABLE public.tmc ALTER COLUMN source SET DEFAULT '3';
    ALTER TABLE public.prescription ALTER COLUMN source SET DEFAULT '3';
  `)
}

export async function down({ db }: MigrateDownArgs): Promise<void> {
  await db.execute(sql`
    ALTER TABLE public.tmc ALTER COLUMN source DROP DEFAULT;
    ALTER TABLE public.prescription ALTER COLUMN source DROP DEFAULT;
  `)
}
