# 项目目标目录与功能职责

更新时间：2026-12-10。状态：开发组织建议，未完成目录迁移。本文说明代码应放在哪里、负责什么、如何调用；不代表所列功能已经实现，不替代数据库、API或权限设计。

关联：[实施基线](IMPLEMENTATION_BASELINE.md)、[数据库说明书](DATABASE_DESIGN.md)、[API契约](API_CONTRACT.md)、[技术栈](../04-architecture/TECH_STACK.md)。

## 1. 当前结构与目标结构

当前已有`apps/web`的Vue/Vite骨架、`apps/server/main.py`、`apps/server/routers/auth.py`、开发账号脚本、requirements.txt和SQL迁移；登录仍未完成密码验证。根目录已有compose.yaml和docs。下文src包、业务模块、独立Worker及完整测试目录均为目标结构，应随功能创建，不批量建立空文件。

前端继续使用Vue 3 + TypeScript；FastAPI采用模块化单体；Celery作为独立进程执行后台任务。数据访问当前为psycopg；SQLAlchemy/Alembic尚待选择，不因目录设计视为已采用。

```text
EnterpriseAIKnowledgeBase/
├── apps/                           # 可运行应用与Python包
│   ├── web/                        # Vue前端
│   ├── server/                     # API入口和共享业务包eakb
│   └── worker/                     # Celery入口包eakb_worker（规划）
├── docs/                           # 需求、设计、测试、部署与交付资料
├── infrastructure/                 # 运行基础设施配置（规划）
│   ├── docker/                     # 各应用镜像构建配置
│   └── nginx/                      # 反向代理、静态资源、SSE转发配置
├── scripts/                        # 开发、迁移和部署操作入口（规划）
├── tests/
│   └── e2e/                        # 跨前后端业务流程测试（规划）
├── compose.yaml                    # 本地服务编排；当前仅数据库和Redis
├── .env.example                    # 配置变量与用途示例，不含真实秘密（规划）
├── .gitignore                      # 忽略秘密、依赖、构建和临时产物
├── START_HERE.md                   # 项目阅读入口
└── README.md                       # 项目介绍、真实进度和启动入口
```

保留现有`compose.yaml`名称，不同时新建功能重复的docker-compose.yml。各应用pyproject.toml规划为可安装包配置；Python依赖管理和锁文件方案确定后再迁移requirements.txt，避免长期双重维护。

## 2. 前端：apps/web

```text
apps/web/
├── public/                         # 原样发布的公开静态资源
├── src/
│   ├── main.ts                     # 初始化Vue、路由、Pinia和样式
│   ├── App.vue                     # 应用根组件，承载布局/路由出口
│   ├── api/
│   │   ├── client.ts               # HTTP配置、CSRF、统一错误转换
│   │   ├── auth.ts                 # 登录、当前账号、注销
│   │   ├── tenants.ts              # 可访问企业与切换所需数据
│   │   ├── knowledge-bases.ts      # 知识库CRUD与授权接口
│   │   ├── documents.ts            # 上传、列表、处理状态、删除
│   │   └── conversations.ts        # 对话历史与生成SSE连接
│   ├── router/
│   │   ├── index.ts                # 路由、懒加载与页面元信息
│   │   └── guards.ts               # 登录恢复与页面访问引导
│   ├── stores/
│   │   ├── auth.ts                 # 当前账号、会话状态、登录恢复
│   │   └── tenant.ts               # 当前企业及企业切换状态
│   ├── layouts/
│   │   └── MainLayout.vue          # 菜单、顶栏、企业切换、页面容器
│   ├── views/
│   │   ├── auth/LoginView.vue      # 登录输入与失败反馈
│   │   ├── knowledge-bases/
│   │   │   ├── KnowledgeBaseListView.vue    # 可访问库列表及创建
│   │   │   └── KnowledgeBaseDetailView.vue  # 库详情、文档与授权入口
│   │   ├── documents/DocumentDetailView.vue # 处理结果、来源、重试与删除
│   │   ├── chat/ChatView.vue        # 选择知识库、提问、流式回答和历史
│   │   └── settings/
│   │       ├── MembersView.vue     # 成员邀请、状态和企业角色管理
│   │       └── DepartmentsView.vue # 部门、部门成员及相关授权管理
│   ├── features/
│   │   ├── documents/
│   │   │   ├── DocumentUpload.vue           # 文件选择、上传与校验反馈
│   │   │   └── useDocumentProcessing.ts    # 处理状态轮询及取消订阅
│   │   └── chat/
│   │       ├── MessageList.vue             # 消息列表与生成状态
│   │       ├── CitationPanel.vue           # 引用位置和来源展示
│   │       └── useChatStream.ts            # SSE事件解析、断线和清理
│   ├── components/                 # 无特定业务归属的通用组件
│   ├── types/                      # 多模块共享的接口/领域类型
│   ├── utils/                      # 无业务状态的纯工具函数
│   ├── assets/                     # 构建工具管理的图片、字体
│   └── styles/                     # 全局样式、主题和布局变量
├── package.json                    # 前端依赖与命令
├── package-lock.json               # 当前npm依赖锁，不随意切换包管理器
├── vite.config.ts                  # 构建及开发代理
└── tsconfig*.json                  # TypeScript检查配置
```

### 功能边界

- views负责路由级页面组合；features保存业务组件和composable；components仅存真正跨业务复用的组件，不建立另一套重复页面结构。
- api只封装请求与响应，不存页面状态；stores只存跨页面必要状态。当前输入、上传进度、分页等优先保留在局部组件/composable。
- client统一处理凭据、CSRF及错误，但业务重试不能通用自动执行，尤其上传、邀请和生成需要幂等语义。
- auth不把会话令牌放localStorage；Cookie由服务端设置。路由守卫与隐藏按钮不是权限边界，服务端仍逐请求授权。
- 切换企业时清理旧企业列表、消息缓存及SSE/轮询连接，避免旧响应覆盖新企业页面。
- SSE组件卸载时关闭连接；断线后从服务端查询消息状态，不能认定服务端生成已经取消。引用按权限读取，Markdown渲染禁原始HTML并净化链接。
- 单元/组件测试按工具确定后与功能相邻放置`*.spec.ts`；跨前后端测试统一在根tests/e2e。

## 3. 后端：apps/server

```text
apps/server/
├── pyproject.toml                  # 可安装eakb包、依赖和开发工具配置（规划）
├── migrations/                     # 正式SQL迁移；保留现有001～003
├── src/
│   └── eakb/
│       ├── __init__.py
│       ├── main.py                 # FastAPI实例、生命周期、路由注册
│       ├── core/
│       │   ├── config.py           # 配置加载、类型校验、缺失配置处理
│       │   ├── errors.py           # 领域异常、错误码及HTTP转换
│       │   ├── logging.py          # 关联ID、结构化日志与敏感字段过滤
│       │   └── security.py         # 哈希、随机令牌、摘要与安全比较
│       ├── db/
│       │   ├── connection.py       # 连接池生命周期和连接获取
│       │   └── transaction.py      # 事务上下文、超时与可重试事务边界
│       ├── api/
│       │   ├── router.py           # 注册业务路由及版本前缀
│       │   └── dependencies.py     # 当前会话、账号、企业成员依赖
│       ├── modules/
│       │   ├── auth/               # 密码验证、会话、邀请接受及重设
│       │   │   ├── router.py       # HTTP输入、依赖及响应
│       │   │   ├── schemas.py      # Pydantic请求/响应模型
│       │   │   ├── service.py      # 业务规则与事务编排
│       │   │   └── repository.py   # 参数化SQL及结果映射
│       │   ├── tenants/            # 企业开通、状态及平台操作边界
│       │   ├── memberships/       # 邀请发起、企业成员与角色状态
│       │   ├── departments/       # 部门与部门成员关系
│       │   ├── knowledge_bases/    # 知识库及成员/部门授权变更
│       │   ├── documents/         # 上传登记、文档版本和删除编排
│       │   ├── conversations/     # 消息顺序、生成状态、引用与历史
│       │   ├── jobs/              # 领取、租约、重试、发布和清理状态
│       │   └── audit/             # 企业/平台审计的受控追加与查询
│       ├── authorization/
│       │   ├── policy.py          # READ/WRITE/MANAGE规则与判定入口
│       │   └── queries.py         # 当前授权集合与检索范围查询
│       ├── rag/
│       │   ├── parsing/           # 各格式解析器，统一文本和位置输出
│       │   ├── chunking.py        # 按段落/标题切片并保留出处
│       │   ├── retrieval.py       # 授权范围内候选片段与距离排序
│       │   ├── generation.py      # 上下文预算、提示词和模型生成编排
│       │   └── citations.py       # 服务端引用ID及来源校验
│       ├── integrations/
│       │   ├── object_storage.py  # 私有对象上传、读取和删除适配
│       │   ├── embedding.py       # 向量供应商、维度及结果校验适配
│       │   └── llm.py             # 生成供应商、超时与流事件适配
│       └── cli/
│           ├── bootstrap.py       # 受控离线创建初始平台管理员
│           └── seed_dev.py        # 合成开发数据，禁止生产默认账号
└── tests/
    ├── unit/                       # 业务规则、权限、解析等不依赖真实服务的测试
    └── integration/                # 数据库、事务、API、对象适配集成测试
```

### 模块及依赖规则

1. router校验HTTP输入、注入当前身份并调用service，不直接拼SQL。schemas表达接口契约，不承担跨行事务校验。
2. service组织业务规则、授权和事务；repository只执行数据访问，不擅自commit。多repository参与同一业务时共用同一连接/事务。
3. 不为每张表机械建立模块；例如member_grant与department_grant由knowledge_bases管理，session由auth管理。
4. authorization统一判断和查询规则，供API与Worker复用；retrieval必须在top-k前限制授权集合，不允许查询后再过滤。
5. rag是内部能力层，不能通过直接调用绕过企业策略或授权；integrations负责外部协议，不创建成员、不授予权限、不修改文档生命周期。
6. core只存横向基础能力，不能成为业务service集合。错误处理须避免向客户端返回SQL、对象键和秘密。
7. auth负责凭证消费；memberships负责企业成员生命周期和邀请发起。跨模块通过明确service调用，避免双方重复管理同一规则。
8. 事务内不调用模型或对象存储；外部调用前后以短事务登记及复核，补偿和对账遵循数据库说明书。

建议调用路径：`router → service → authorization/repository/rag → integrations或数据库`。依赖单向组织，不让repository反向导入router；必要时抽取窄接口，不提前增加通用框架。

### 数据访问与迁移

当前使用psycopg时，repository存放参数化SQL；确定引入SQLAlchemy后再设计ORM models位置和会话管理。SQLAlchemy/Alembic与手写迁移的选择必须明确，不并行维护两套互不校验的DDL。

`apps/server/migrations/`保存正式版本化迁移；`docs/05-design/database-spec/schema-review.sql`只是隔离空库评审候选，不能复制当作现有库升级命令。迁移状态、前置版本和执行结果须记录。

## 4. 后台任务：apps/worker

```text
apps/worker/
├── pyproject.toml                  # eakb_worker包与Celery依赖（规划）
├── src/
│   └── eakb_worker/
│       ├── __init__.py
│       ├── celery_app.py           # Celery实例、序列化、队列和任务注册
│       ├── tasks/
│       │   ├── ingest.py           # 入库任务入口：领取任务并调用eakb业务服务
│       │   └── cleanup.py          # 文档/知识库清理任务入口
│       └── schedules/
│           ├── outbox.py           # 分发已提交业务事件，记录投递租约
│           ├── expired_jobs.py     # 扫描过期租约，按规则重新调度
│           └── temporary_files.py  # 对账和回收未绑定TEMP对象
└── tests/                          # 任务路由、重复投递和故障恢复测试
```

Worker仅包含Celery相关入口和调度适配；解析、权限、任务状态和发布规则放在eakb包，避免复制后端逻辑。调度程序可用Celery Beat或独立受控进程驱动，选型待工程验证；schedules目录本身不会自动执行任务。

API镜像安装eakb包；Worker镜像安装eakb和eakb_worker包。开发环境可使用可编辑安装，部署时按构建上下文安装锁定包；不得通过修改sys.path或依赖终端当前目录导入。两包暂在同仓库发布并验证兼容，不提前发布公共依赖包。

任务参数只传任务/资源标识，不传正文、API密钥或未经验证的客户端权限。Worker重新读取任务和租户上下文，并在发布时校验父资源、attempt、token及租约。Celery重试不代替数据库幂等，API和Worker应采用不同受限数据库账号。

## 5. 共享目录与配置的职责

- docs：需求、设计、候选DDL和验证记录；文档中的“规划”不能作为上线证明。
- infrastructure/docker：API/Worker/前端构建配置；构建上下文应能安装eakb，不能把.env打入镜像。
- infrastructure/nginx：API代理、前端路由回退、上传大小和SSE超时/缓冲设置；具体值按已批准契约确定。
- scripts：可重复的开发启动、迁移及检查入口；脚本调用模块，不复制Python业务逻辑，不在命令行参数写秘密。
- tests/e2e：登录→授权→上传→处理→提问→引用→撤权/删除的跨应用验证；不与server单元测试重复堆叠。
- .env.example：列出配置项、用途、是否必填与开发示例；真实.env不提交。DB、对象存储和模型密钥从运行环境注入，不进入浏览器VITE_*变量。
- packages/shared-types等目录当前不创建；只有多个应用实际需要共享时再提取。前端类型优先根据已确认OpenAPI生成或核对，避免手工维护多份字段定义。

## 6. 三条核心流程与代码归属

### 6.1 登录

`LoginView → api/auth → modules/auth/router → auth/service → auth/repository + core/security → session Cookie`。

登录后由stores/auth保存非秘密用户状态，router/guards控制页面跳转；服务端每个受保护接口仍解析会话及当前企业成员。

### 6.2 文档入库

`DocumentUpload → api/documents → documents/service → object_storage + 文档/任务/outbox事务 → outbox分发 → worker/tasks/ingest → jobs服务 + rag解析/切片 + embedding适配 → 校验并发布有效版本`。

前端useDocumentProcessing查询处理状态；失败展示安全错误码，重试由后端判断是否允许。不能从浏览器直接将任务写入Redis。

### 6.3 知识问答

`ChatView → api/conversations → conversations/service → authorization → rag/retrieval → rag/generation + llm → citations校验 → 消息/依赖/用量持久化 → SSE → MessageList/CitationPanel`。

授权和企业策略贯穿检索、模型出站、历史读取与流输出；断线和撤权不由前端单独判定。按首期范围暂未启用的策略、用量等功能不得伪装为已经实现。

## 7. 分阶段建立目录与验收

1. **工程整理**：确认Python包/迁移工具，迁移启动入口和auth现有代码，验证导入不依赖cwd；保持现有迁移及账号数据。不要同时重写业务规则。
2. **登录闭环**：建立auth、core/security、db、前端auth API/store/LoginView/guards；验证密码、会话、注销、禁用及CSRF/限流。
3. **知识库授权**：建立knowledge_bases和authorization，按需要实现企业成员/部门；验证跨企业与无权限负例。
4. **文档入库**：建立documents、jobs、rag解析/切片、integrations及Worker；验证幂等、失败重试和删除竞争。
5. **问答引用**：建立conversations、retrieval/generation/citations和聊天组件；验证证据、历史权限与SSE结束状态。
6. **交付完善**：根据已批准范围补齐审计、策略、配额及运维；执行端到端、数据库负例、备份恢复和部署验证。

## 8. 现有文件迁移对应及注意事项

- `apps/server/main.py` → `apps/server/src/eakb/main.py`：调整启动模块与路由导入，保留health/ready行为。
- `apps/server/routers/auth.py` → `apps/server/src/eakb/modules/auth/`：逐步拆分输入模型、路由、业务、SQL；不把当前未完成密码校验描述为可用登录。
- `apps/server/seed_dev_account.py` → `apps/server/src/eakb/cli/seed_dev.py`：迁移前检查脚本行为，禁止将开发凭据用于生产。
- `apps/server/requirements.txt` → 候选pyproject及锁文件：由依赖工具决策后执行，迁移期间指定唯一权威来源。
- `apps/web/src/components/HelloWorld.vue`及模板图片：实际业务页面接入后再清理，避免先删除导致应用不可启动。
- `apps/server/migrations/001～003`：保留原路径和历史顺序，不改写已执行历史；新增表使用后续正式迁移。

本次只增加目录职责文档和阅读入口，没有移动现有代码、创建空骨架、改变启动命令或执行数据库迁移。实际迁移应作为后续可测试的小批改动实施。
