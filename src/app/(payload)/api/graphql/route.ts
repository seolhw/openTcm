/* THIS FILE WAS GENERATED AUTOMATICALLY BY PAYLOAD. */
/* DO NOT MODIFY IT BECAUSE IT COULD BE REWRITTEN AT ANY TIME. */
import config from '@payload-config'
import { GRAPHQL_POST, REST_OPTIONS } from '@payloadcms/next/routes'

export const POST = GRAPHQL_POST(config)

// This static route has no catch-all slug in Next.js 15.5.
const options = REST_OPTIONS(config)
export const OPTIONS = (request: Request) =>
  options(request, { params: Promise.resolve({ slug: ['graphql'] }) })
