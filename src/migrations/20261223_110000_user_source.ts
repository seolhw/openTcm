import { MigrateUpArgs, MigrateDownArgs, sql } from '@payloadcms/db-vercel-postgres'

export async function up({ db }: MigrateUpArgs): Promise<void> {
  await db.execute(sql`
    ALTER TYPE public.enum_tmc_source ADD VALUE IF NOT EXISTS '3';
    ALTER TYPE public.enum_prescription_source ADD VALUE IF NOT EXISTS '3';
    ALTER TYPE public.enum_search_source ADD VALUE IF NOT EXISTS '3';
  `)
}

export async function down(_args: MigrateDownArgs): Promise<void> {
  // Keep the enum value so existing user-created records remain readable.
}
