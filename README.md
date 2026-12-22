# Open TCM - 中医药知识库系统

> 毕业设计作品
> 河北工艺美术职业学院 计算机2208班 学号：221010502
> 作者：李运康

## 📖 项目简介

Open TCM 是一个开源的中医药知识库系统，旨在为中医药文化的传播和学习提供现代化的数字平台。本系统收录了大量中医方剂、中药材等信息，并提供便捷的搜索和查询功能。

## ✨ 主要特性

- 📚 丰富的中医方剂数据库
- 🌿 详细的中药材信息
- 🔍 强大的全文搜索功能
- 💻 现代化的用户界面
- 📱 响应式设计，支持多端访问

## 🛠️ 技术栈

- 前端：Next.js, React, Tailwind CSS
- 后端：Payload CMS
- 数据库：PostgreSQL
- 搜索引擎：内置搜索插件
- 部署：Vercel

## Flutter 同步与 Vercel 部署

把仓库根目录作为 Vercel 项目根目录，保留 `flutter_app/sync_server/import.mjs` 和 `queries.mjs`。Next.js 直接提供 `/sync/*`，无需额外启动 Node 服务或配置反向代理。推荐使用 Node.js 22 和仓库锁定的 pnpm 版本。

部署前核对目标数据库。Vercel 执行 `pnpm run build && pnpm run migrate:deploy`。后一步通过 pg 只读检查迁移历史，遇到服务关闭等临时连接错误时等待 2 秒和 4 秒后各重试一次。所有迁移已应用时直接完成。有待执行的迁移或新库没有迁移表时，只调用一次 Payload 迁移命令。写入失败会中止部署，不自动重试。可用 `node --test scripts/migration-check.test.mjs` 在不连接数据库的情况下验证检查逻辑。

在 Vercel 项目的 Production 环境配置以下变量，保存后重新部署。不要给密钥添加 NEXT_PUBLIC_ 前缀。

| 变量 | 用途 |
| --- | --- |
| POSTGRES_URL | 原有 PostgreSQL 连接，建议使用连接池地址 |
| PAYLOAD_SECRET | 保留原有 Payload 密钥 |
| IMPORT_TOKEN | DeepSeek 映射和批量写入使用的导入口令。可沿用本机同步服务的口令，未设置时两个接口关闭 |
| DEEPSEEK_API_KEY | 聊天映射需要，DEEPSEEK_MODEL 默认 deepseek-flash |
| CRON_SECRET | 单独生成的随机密钥，至少 16 位。Vercel 每天 UTC 03:15 请求 /sync/prune 清理过期日志 |
| WEB_ORIGIN | 可选。Flutter Web 使用其他域名时填写其完整来源，不含路径。本机 Chrome 调试来源已允许 |

当前数据库已安装 open_tcm_sync。新数据库需先完成 Payload 迁移，再用具备建表和触发器权限的账号从根目录执行一次 `node --env-file=.env flutter_app/sync_server/install.mjs`。部署不会自动修改同步表结构。

部署后访问 `/sync/status` 应看到 prescription、tmc 的版本信息。用 `/sync/full?collection=tmc&limit=1` 检查首条记录。读取接口公开，上传通过 Bearer 口令授权。上传沿用数据库直接插入方式，不会运行 Payload 搜索索引钩子。需要在原网站搜索新增内容时，另行重建 Payload 搜索索引。

Flutter 端的 APP_BASE_URL 填站点根地址。更新配置和启动步骤见 [Flutter 说明](flutter_app/README.md)。本地测试可在根目录运行 `pnpm dev`，然后在 flutter_app 下执行 `flutter run -d chrome --dart-define=APP_BASE_URL=http://localhost:3000`。

## 🚀 在线预览

访问 [https://opentcm.huiwang.fun](https://opentcm.huiwang.fun) 体验系统

## 📝 许可证

本项目采用 [MIT](LICENSE) 许可证
