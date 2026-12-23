# Open TCM · Flutter

Flutter 客户端与专用同步服务都在本目录中，可以独立于 Next.js 启动。首次使用需要联网完成同步。应用不包含 CSV、预置数据或数据库密码。

## 远程连接

在 flutter_app 目录运行以下命令。配置脚本仅从上一级 .env 提取 APP_BASE_URL，生成 lib/public_config.dart。更换域名后重新执行并重启 Flutter。不要把整个 .env 交给 Flutter。

```powershell
node tool/configure.mjs
flutter run -d chrome
```

默认请求 APP_BASE_URL 下的 /sync/status、/sync/full、/sync/changes、/sync/map、/sync/import。可使用 --dart-define=APP_BASE_URL=https://example.org 临时指定域名，或通过更高优先级的 TCM_SYNC_URL 指定完整同步前缀。不会自动切回本机。Next.js 的 /prescription 页面和 Payload 的 /api/prescription 不提供同步版本和删除日志。

推荐直接部署仓库根目录的 Next.js 应用。它已提供全部 /sync/* 接口，环境变量和定时任务见[根目录说明](../README.md)。部署后先检查 /sync/status 返回两张表的 JSON 版本信息。Next.js 读取项目根目录或 Vercel 的环境变量，不读取 sync_server/.env。

## 可选的独立服务部署

可在远程主机从 flutter_app 目录构建容器。下例中的环境文件位于服务器，需包含 POSTGRES_URL、DEEPSEEK_API_KEY 和允许的前端 WEB_ORIGIN。容器端口仅绑定服务器本机，由 HTTPS 网关对外提供服务。

```sh
docker build -t open-tcm-sync ./sync_server
docker run -d --restart unless-stopped --name open-tcm-sync --env-file /etc/open-tcm/sync.env -p 127.0.0.1:8787:8787 open-tcm-sync
```

## 本机同步服务联调

在 flutter_app 目录打开两个 PowerShell 终端。第一个终端启动同步服务，使用 Node.js 22+。默认读取仓库根目录 .env 的 POSTGRES_URL，也可以由部署环境注入同名变量。当前数据库已安装同步表与触发器。首次部署到另一套 PostgreSQL 时，在安装 npm 依赖后执行一次 `node sync_server/install.mjs`。安装账号需具备创建 schema 和业务表触发器的权限。运行账号需要业务表读取权限、open_tcm_sync 的 USAGE 和同步表读取权限，以及清理日志所需的 sync_changes DELETE 和 sync_versions UPDATE 权限。

```powershell
npm --prefix sync_server ci
npm --prefix sync_server start
```

第二个终端运行 Flutter。若 Scoop 安装的 Flutter 不在 PATH，可先执行 `$env:Path = "$HOME\scoop\apps\flutter\current\bin;$env:Path"`。

```powershell
flutter pub get
flutter run -d chrome --dart-define=TCM_SYNC_URL=http://127.0.0.1:8787/sync
```

真机上的回环地址指向手机自身。部署时请将同步服务放在 HTTPS 反向代理后，向 Flutter 提供设备可访问的完整地址。

```powershell
flutter run --dart-define=TCM_SYNC_URL=https://example.org/sync
```

服务监听地址和端口由 SYNC_HOST 和 SYNC_PORT 设置，默认仅监听本机。浏览器默认允许本机开发来源，远程 Web 站点需设置 WEB_ORIGIN 为完整来源（含协议和非默认端口）。读取接口没有内置鉴权，能访问它的客户端可以下载两张表的全部知识库记录。如需限制访问，请在部署时配置访问控制。不要将 POSTGRES_URL 传入 Flutter 或打包 .env。

## 数据流

- 启动或回到前台立即检查，随后每次成功结束 5 秒后请求 GET /sync/status。进入后台暂停定时检查，正在进行的同步可以完成。失败后间隔依次为 10、20、40、60 秒，成功后恢复 5 秒。同步在后台自动进行，界面不显示同步状态，也不提供手动同步入口。
- 服务端只读取 open_tcm_sync.sync_versions 中的两行，合并并发请求并缓存 1.5 秒。没有变化时不下载记录。版本号从安装时的 0 开始，表示变更序号，与记录条数无关。
- 首次使用或老版本升级时，GET /sync/full 按 collection 和 after 游标每批最多拉取 500 行。断点和暂存数据一起提交。整张表下载完成后切换本地数据，原有本地记录在切换前仍可用。下载期间的变更从第一页的版本开始补拉。
- GET /sync/changes 按 collection 和 since 读取变更，按主键合并同批记录。每批新增、修改、删除与本地版本在同一事务中提交。失败后从已提交的版本继续。
- PostgreSQL 触发器与业务写入同事务执行，同一张表的版本更新通过行锁串行化。启动及每小时清理一次超过 30 天的日志，每轮最多 10,000 条。游标过期、表被清空、主键变更或同步库重新安装会触发对应集合的全量同步。若恢复旧备份，请为两条版本记录重新生成 epoch 以通知客户端重建。
- 服务和客户端需一起升级。旧客户端的 /snapshot 路由已移除。新客户端兼容旧地址配置并自动转换为 /sync。
- 原生端使用应用支持目录中的 Sembast 文件 open_tcm.db，Web 使用 IndexedDB。启动先读取本地首页，显示后再检查远程版本。调试默认固定为 http://localhost:8186。请保持相同的浏览器配置、协议、主机和端口。Flutter 调试窗口正常关闭时会尝试保存浏览器数据，清除站点数据、清理 .dart_tool 或更换来源可能需要重新下载。长期测试可用 flutter run -d web-server，在普通浏览器中访问同一固定地址。
- 搜索、筛选、数量统计和分页只访问本地数据库。离线时仍支持已同步数据的查询。

## DeepSeek 导入助手

1. 在服务端环境中设置 DEEPSEEK_API_KEY，可用 DEEPSEEK_MODEL 指定模型。导入无需口令，部署前请在网关限制 /sync/map 和 /sync/import 仅允许公司网络访问，避免他人消耗模型额度或写入数据。
2. 从菜单打开「导入助手」，直接输入或粘贴一条或多条资料，或选择 UTF-8 文本文件（TXT、MD、TSV、JSON、LOG）。每次只发一类，最多 12000 字、100 条。DeepSeek 会收到原文、说明、最近四轮对话及上次识别结果，请勿包含个人隐私。缺少必填字段时可对话补充。点击「新一批」可重新开始。带表头的 UTF-8 CSV（最大 10 MB、100 列）仍仅发送表头、说明、对话及字段映射，可手动调整列。
3. 方剂支持名称、药物组成、主治和可选功效，中药支持名称、性味、归经。字段按当前数据库结构固定配置。转换在本地执行，保留原文并去除首尾空白。预览会跳过缺少必填值、列数错误及字段超过 50,000 字符的记录。重复记录保留第一条。未映射字段、来源和富文本不导入。
4. 确认后，数据按每批最多 500 条写入本地 outbox 并上传。每批独立提交。网络失败可在导入助手里继续上传。服务端按名称加组成或名称加性味跳过已有记录，不覆盖旧数据。导入账号需具备两张业务表 INSERT 和相应序列 USAGE 权限。PostgreSQL 触发器会让其他 Flutter 客户端同步变更。直接插入不会执行 Payload 的搜索索引钩子，Next.js 搜索如需显示新记录，需另行重建索引。
5. 服务端验证命令为 `node --test sync_server/import.test.mjs`，使用模拟模型和临时测试 schema 验证多轮映射、免口令提交及去重，不写入正式业务表。

## 验证

`node sync_server/verify.mjs` 会在所配置数据库中创建随机命名的测试 schema，验证并发写入、增删改、分页、日志清理与重置，结束后删除该测试 schema。只使用业务表的列定义，不修改业务记录。

```powershell
flutter analyze
flutter test
flutter build web
```

同步服务运行期间，可执行以下只读联调测试。测试用临时数据库验证真实拉取、版本检查、关闭后重开和离线查询，结束后清理临时库。

```powershell
flutter test --dart-define=LIVE_SYNC=true
```
