# EAKB 技术栈建议

版本：V1.0  
状态：推荐基线，待技术验证与 ADR 决策

## 1. 选型原则

成熟可维护、权限边界清晰、降低首期复杂度、业务与 AI 能力分层、以验证结果而非流行度决策。

## 2. 推荐组合

| 层次 | 推荐技术 | 用途 | 状态 |
|---|---|---|---|
| 前端 | Vue 3、TypeScript、Vite | 企业后台与问答界面 | Proposed |
| 前端配套 | Vue Router、Pinia、Element Plus、Axios、ECharts | 路由、状态、UI、请求、图表 | 建议，待细化 |
| 后端 | Python、FastAPI、Pydantic | API、校验、业务与 AI 集成 | Proposed |
| 数据访问 | SQLAlchemy、Alembic | ORM 与迁移 | 建议，待细化 |
| 数据库 | PostgreSQL | 业务关系与事务数据 | Proposed |
| 向量 | pgvector | 文档向量存储与检索 | Proposed |
| 缓存/代理 | Redis | 缓存、Celery Broker | Proposed |
| 异步任务 | Celery、独立 Worker | 解析、向量化、清理 | Proposed |
| 文件 | MinIO 或 S3 兼容对象存储 | 原始文件 | Proposed（具体实现待环境确认） |
| RAG | 自定义核心检索流程 | 权限过滤、召回、上下文、引用 | Proposed |
| Agent | LangGraph | 后续复杂流程编排 | 可选，不纳入首期核心 |
| RAG 框架 | LlamaIndex | 数据连接/组件对比 | 可选，PoC 后决定 |
| 部署 | Docker、Docker Compose | 容器与初期编排 | Docker 为需求；Compose 为 Proposed |
| 网关/观测 | Nginx、结构化日志；Prometheus/Grafana/OpenTelemetry | 转发与可观测性 | 建议，待架构阶段确认 |

具体版本应在工程初始化前依据官方支持矩阵、安全维护状态和 PoC 结果锁定；当前不编造版本号。

## 3. 架构模式

采用“Vue 前端 + FastAPI 模块化单体 + 独立 Celery Worker”。模块化单体应保留企业/身份、授权、知识库、文档、检索、对话、外部工具和审计等清晰边界，但不提前拆成网络微服务。

## 4. 关键职责边界

- FastAPI：认证接入、授权、业务事务、任务登记、问答入口。
- PostgreSQL：业务事实、权限关系、任务状态和向量元数据。
- pgvector：在明确租户/知识库约束下检索向量。
- Redis/Celery：传递和执行可重试任务；数据库是业务状态真相来源。
- 对象存储：原始文件；数据库仅保存元数据和对象定位信息。
- 自定义 RAG：权限前置、检索、重排（若采用）、上下文和引用。
- LangGraph：只在多步骤、条件分支、工具调用或恢复需求成立时引入。

## 5. 当前不引入

Kubernetes、早期微服务、Kafka、独立 Milvus/Qdrant 集群、复杂多 Agent 系统。未来只有在容量、并发、隔离或流程复杂度出现数据证据后重新评估。

## 6. 决策索引

最终理由与替代方案见 [ADR 目录](ADR/)。所有 ADR 当前均为 Proposed；技术 PoC 尚未通过。

## 7. 运行依赖与故障边界（建议）

| 依赖 | 所持有的数据或职责 | 不可用时的预期 |
|---|---|---|
| PostgreSQL／pgvector | 授权、文档与任务状态、向量和引用元数据 | 受保护操作关闭或返回暂不可用，避免依赖过期权限 |
| Redis／Celery | 任务投递、执行与部分缓存 | 任务状态保留在数据库，恢复后按验证方案补发 |
| S3 兼容对象存储 | 原始文档 | 上传与原文读取反馈失败，清理任务进入可重试状态 |
| LLM 与 Embedding 服务 | 回答生成和向量化 | 超时和限流可区分，向量化可重试，回答来源保持真实 |
| 外部搜索 | 可选的公开资料 | 按产品策略保留内部问答或明确提示外部检索不可用 |

## 8. 依赖引入与升级（建议）

引入前记录用途、替代方案、兼容矩阵、许可证、维护状态及升级责任。使用可重现构建记录运行时和依赖版本，验证数据库扩展、备份还原、索引重建及接口兼容。发布前验证迁移和回退路径。模型或向量维度变更时，先验证并行索引与质量对照，再决定切换。

选型执行证据见 [技术可行性](TECHNICAL_FEASIBILITY.md)，风险处置见 [技术风险登记册](TECHNICAL_RISK_REGISTER.md)。
