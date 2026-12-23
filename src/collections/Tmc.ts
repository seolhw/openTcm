import type { CollectionConfig } from 'payload'

// 中草药
export const Tmc: CollectionConfig = {
  slug: 'tmc',
  access: {
    create: () => true,
    read: () => true,
    update: () => true,
    delete: ({ req }) => req.user ? { source: { equals: '3' } } : false,
  },
  fields: [
    {
      name: 'name', // 药名
      type: 'text',
      required: true,
      index: true,
    },
    {
      name: 'taste', // 性味
      type: 'text',
      required: true,
    },
    {
      name: 'meridian', // 归经
      type: 'text',
      required: true,
    },
    {
      name: 'userSource',
      label: '用户来源',
      type: 'text',
    },
    {
      name: 'source', // 数据库来源
      access: { update: ({ req }) => Boolean(req.user) },
      defaultValue: '3',
      type: 'select',
      required: false,
      options: [
        {
          label: '国家数据库',
          value: '1',
        },
        {
          label: '经方一百首',
          value: '2',
        },
        {
          label: '用户自建',
          value: '3',
        },
      ],
    },
  ],
}
