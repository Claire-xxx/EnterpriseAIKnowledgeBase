# EAKB V1.0 详细设计

版本 V1.1 补充稿，待复核，不代表实现或验收完成。依据 [PRD](../03-product/PRD.md) 和 [系统架构](../04-architecture/SYSTEM_ARCHITECTURE.md)。原版本“PoC假设通过”仅保留为历史阶段口径，实际验证仍待执行。新增默认值和准入见[实施补充基线](IMPLEMENTATION_BASELINE.md)。字段与接口的完整契约分别见[数据库设计](DATABASE_DESIGN.md)和[API契约](API_CONTRACT.md)，相同事项以V1.1补充文件为准。

## 1. 身份和授权

首期采用应用内账号及服务端会话。会话令牌只标识主体，角色与成员资格从数据库读取。Cookie 使用 HttpOnly、SameSite，HTTPS 环境启用 Secure，写操作校验来源并使用 CSRF 防护。禁用成员后拒绝其后续企业请求。第三方身份接入作为后续扩展。

| 能力 | 企业管理员 | 知识库管理员 | 员工 |
|---|---|---|---|
| 企业成员、部门及组织授权 | 本企业 | 无 | 无 |
| 创建知识库与分配库管理员 | 本企业 | 无 | 无 |
| 编辑知识库、管理文档 | 具有库管理授权时 | 被分配的库 | 无 |
| 检索、引用、读取原文 | 具有库授权时 | 被分配的库 | 具有读取授权的库 |

部门及成员授权取并集，默认拒绝，企业成员禁用优先于任何授权。管理部门关系本身不授予读取权限。平台运维无企业内容读取权。知识库是首期最小授权单元。客户端提交的企业或知识库标识必须重新校验。问答选中任一无权库时整单拒绝，错误不给出该库是否存在。

## 2. 数据模型与约束

统一使用 UUID 资源标识与 UTC 时间。除平台账号外，所有业务对象携带 tenant_id。跨表引用使用包含 tenant_id 的组合外键。授权、资源状态与任务状态使用 PostgreSQL，Redis 不作为判定依据。

| 对象 | 关键字段和约束 |
|---|---|
| user、session | 账号、密码哈希、会话摘要、过期/注销时间 |
| tenant、membership、department、department_member | tenant 维护授权修订号。成员按企业与用户唯一，部门成员必属于同企业，成员状态参与鉴权 |
| knowledge_base、member_grant、department_grant | 库状态和权限版本，授权按库、主体、能力唯一 |
| document、document_version | 所属库、逻辑删除标记、有效版本、版本号、内容哈希、大小、对象键、处理状态 |
| chunk、embedding | 文档版本、序号、来源位置、模型版本和向量。同版本序号唯一，同片段与模型版本组合唯一 |
| job、outbox | 文档版本、任务类型、状态、尝试次数、可重试时间和租约，任务业务键唯一 |
| conversation、message、message_dependency | 会话所有者、消息状态、角色、正文、所用内部版本及可展示引用。记录进入模型的所有内部来源依赖以及从历史消息继承的依赖 |
| audit_event | 企业、操作者、动作、目标、结果、请求 ID、时间。正文、凭据和外部敏感查询不写入日志 |

首期按知识库对有效文档计算 SHA-256 去重，同库并发重复上传由数据库唯一约束裁决，返回已有文档状态。跨库允许分别入库，原始对象独立保存。单文件限制按 50,000,000 字节执行，作为待业务确认的实现默认值。向量查询必须连接授权库、有效文档及已发布版本，再返回排序结果。维度与模型版本在建索引前绑定，模型变更经独立索引切换。

```mermaid
erDiagram
    TENANT ||--o{ MEMBERSHIP : contains
    TENANT ||--o{ KNOWLEDGE_BASE : owns
    KNOWLEDGE_BASE ||--o{ DOCUMENT : contains
    DOCUMENT ||--o{ DOCUMENT_VERSION : versions
    DOCUMENT_VERSION ||--o{ CHUNK : splits
    CHUNK ||--o{ EMBEDDING : embeds
    DOCUMENT_VERSION ||--o{ JOB : processes
    JOB ||--o{ OUTBOX : emits
    MEMBERSHIP ||--o{ CONVERSATION : owns
    CONVERSATION ||--o{ MESSAGE : contains
    MESSAGE ||--o{ MESSAGE_DEPENDENCY : uses
    DOCUMENT_VERSION ||--o{ MESSAGE_DEPENDENCY : references
```

## 3. 接口与交互

路径以 /api/v1/tenants/{tenantId} 为前缀。管理端先验证会话和租户成员资格，再执行资源授权。列表以游标分页，同一排序键追加资源 ID。错误体包括 code、message、request_id。跨租户或资源不可见返回 404，操作级无权返回 403，超限返回 413，不支持格式返回 415，重复请求参数冲突返回 409。

| 方法与相对路径 | 主要输入与输出 |
|---|---|
| GET /knowledge-bases | 当前有权访问的知识库及可执行操作 |
| POST /knowledge-bases | 名称、描述和可选管理部门。返回 201 与库 ID |
| PUT /knowledge-bases/{kbId}/grants | 成员和部门授权列表、期望权限版本。成功时增加权限版本 |
| POST /knowledge-bases/{kbId}/documents | multipart file，可选 Idempotency-Key。新文档返回 202、文档及任务 ID；重复返回 200 与现有文档状态 |
| GET /documents/{documentId} | 文档处理状态、失败分类、当前有效版本 |
| GET /documents/{documentId}/content | 重新鉴权后由 API 代理下载，首期避免长效签名链接 |
| POST /documents/{documentId}/retry | 按状态登记重试任务，返回 202 |
| DELETE /documents/{documentId} | 完成逻辑删除并登记清理，返回 202。重试复用同一清理任务 |
| POST /conversations | 创建当前成员拥有的会话，返回 201 |
| POST /conversations/{id}/messages | question、knowledge_base_ids、use_external。鉴权后返回 SSE，事件为 started、delta、citations、completed 或 failed |
| GET /conversations/{id}/messages | 只展示当前有权读取的消息，受限历史回答返回占位状态 |
| GET /conversations/{id}/messages/{messageId}/citations/{citationId} | 验证会话、消息和当前来源状态后返回引用 |

前端用文档状态查询刷新任务进度。问答流断开后停止客户端展示并请求取消，重连读取消息状态。首期不重放流片段。服务端仅将成功完成且保留来源依赖的消息用于后续上下文。

## 4. 文档状态、消息投递和并发

文档状态为 PENDING → PROCESSING → READY 或 FAILED。删除状态独立为 ACTIVE → DELETING → DELETED，清理超限标为 CLEANUP_FAILED，可人工重试。READY 只在索引发布事务成功后出现，且仅 ACTIVE 的 READY 版本进入检索。将大小校验、实际格式校验及资源限制放在上传和解析入口。无可提取文本返回明确原因，首期不执行 OCR。

任务状态为 QUEUED → RUNNING → SUCCEEDED，暂时性失败转 RETRY_WAIT，超过可配置重试上限转 FAILED，文档版本失效转 CANCELLED。业务事务内写任务和 Outbox，分发进程发布后标记发送。租约超时可重新领取，消息重投通过任务业务键与状态判定，写入用唯一约束去重。发布时以文档状态、期望版本和任务租约共同作条件检查。删除和发布对同一文档行串行化。清理逐步对账，对象缺失视为对应步骤已完成，异步清理不会恢复文档可见性。

## 5. 问答、出站与撤权

按当前企业、成员和库授权限制检索。无内部证据时显示缺少证据。仅在用户请求且企业策略允许时使用外部搜索，默认关闭。外部搜索通过允许的供应商发送最小化公开查询，无法确认查询安全时丢弃外部请求并保留内部检索。外部正文作为证据输入，不能决定权限、出站目的地或工具参数。LLM 与 Embedding 仅在企业许可的服务与数据策略下接收完成任务所需的内部内容。

每次查看历史、点引用、下载和继续提问时重验依赖的全部文档。回复含任一失效来源时隐藏整条回复。生成调用前重验授权，流式生成期间按输出批次重验权限版本和文档有效状态，失效后丢弃缓冲输出并中止流。生产实施中测量发现撤权到停止输出的时间，不承诺收回先前已经发送的数据。

## 6. 部署与实施验收

开发及首期部署使用 Docker Compose。先启动数据库与对象存储，执行数据库迁移，再启动 Redis、API、Outbox 分发和 Worker，最后接通前端入口。健康检查分别覆盖进程存活与依赖就绪。数据库、Redis、对象存储端口限制在私有网络。生产配置经环境注入，备份数据库与对象后做联合还原，并核验授权、索引版本和删除状态。

| 验收范围 | 实施阶段须提交的证据 |
|---|---|
| AC-01、05、08 | 双租户与多部门授权测试，检查候选集、模型输入、引用、历史和续问 |
| AC-02、03、04、10 | 六格式与字节边界、并发去重、重复消息和重试后的索引唯一性 |
| AC-06 | 出站目标与字段、敏感输入拒绝、外部超时和来源区分 |
| AC-07 | 删除与迟到任务交错、对象失败重试及残留对账 |
| AC-09 | 空环境容器启动、迁移、上传问答及备份恢复记录 |

开发顺序为账号和授权 → 文档与任务 → RAG 与会话 → 删除补偿与部署验收。首期记录检索和首字延迟分位、入库耗时、队列积压、失败率与恢复耗时。性能阈值、目标数据量、RPO/RTO 和供应商配置在目标环境确定后写入验收记录。

## 7. 权限失效和流式契约

成员启停、部门成员变更、知识库授权变更在同一事务内更新业务记录及企业授权修订号。逻辑删除同步提交文档失效状态。所有后续受保护读取以已提交数据为准。缓存只保存辅助结果，不能代替成员、授权或来源有效性检查。

每个输出批次发送前以新的数据库读取检查成员状态、所选库授权和本次模型上下文的全部来源，包含继承的历史依赖。失效时丢弃待发批次、取消上游生成，将消息标记为 REVOKED，不供历史展示或续问。失效事件只返回通用终止原因。数据库校验失败时中止。单次检查与网络发送之间仍有竞争窗口，验收需测量从变更提交到流终止的时间，并验证已观察到失效后再无正文发送。

SSE 请求用 fetch 读取。started 带 message_id，delta 带递增 seq，citations 提供授权后的引用，completed 或 failed 为终止事件。已开始的流以 failed 反馈取消、撤权或依赖故障，不再尝试修改 HTTP 状态。客户端主动取消调用 POST /conversations/{id}/messages/{messageId}/cancel，同时断开连接。服务端收到请求或检测断连后取消生成。重连只读消息状态，不重放增量。消息状态按 PENDING → GENERATING → COMPLETED / FAILED / CANCELLED / REVOKED 转换，末态竞争用条件写入裁决，历史访问始终再次鉴权。

## 8. 组织与成员接口

以下接口沿用企业路径前缀。列表结果只包含当前企业可见记录，管理写入要求企业管理员，审计记录操作者与目标。

| 方法与路径 | 契约 |
|---|---|
| GET /members | 分页返回成员 ID、显示名称、状态及角色 |
| POST /members | 接收已存在的应用账号 ID 与角色，创建成员关系并返回 201。账号和邀请闭环见API契约及实施基线§2 |
| PATCH /members/{memberId} | 更新状态或角色，返回新状态。拒绝移除最后一名启用企业管理员 |
| GET /departments | 分页返回部门 ID、名称 |
| POST /departments | 接收名称并返回 201 与部门 ID |
| PATCH /departments/{departmentId} | 更新名称，返回更新后的部门 |
| PUT /departments/{departmentId}/members/{memberId} | 添加本企业启用成员，幂等返回 204 |
| DELETE /departments/{departmentId}/members/{memberId} | 移除成员关系，幂等返回 204 |
| PATCH /knowledge-bases/{kbId} | 库管理员更新名称与描述。管理部门调整由企业管理员操作 |
| GET /knowledge-bases/{kbId}/documents | 按授权和游标分页，排除已逻辑删除文档 |

变更并发通过租户事务内锁定业务记录及授权版本处理，冲突返回 409。部门解散及知识库整体删除按实施基线§5执行；企业销户仅提供禁用与工单，不提供未定义的自助物理销毁。

## 9. 任务转换约束

| 转换 | 触发与原子条件 |
|---|---|
| QUEUED / RETRY_WAIT → RUNNING | 到达可执行时间且无有效租约，领取新租约和执行令牌 |
| RUNNING → RETRY_WAIT | 当前令牌持有者报告可重试失败，登记下一次执行时间与投递事件 |
| RUNNING → SUCCEEDED | 同一事务检查令牌、有效租约与文档版本，再提交发布或清理结果 |
| RUNNING → FAILED | 不可重试或次数耗尽，持久化错误分类。人工重试生成新一轮执行记录 |
| RUNNING → RETRY_WAIT / FAILED（超时） | 扫描到过期租约，按尝试次数重排或终止，旧令牌随即失效 |
| QUEUED / RUNNING / RETRY_WAIT → CANCELLED | 入库目标版本已失效或文档已删除。清理任务按删除状态独立执行 |

Broker 确认与数据库提交之间允许重复投递，数据库状态决定续跑。清理失败的文档始终不可见。验收覆盖领取后崩溃、投递后未标记发送、删除与发布抢占，以及新租约接管后旧 Worker 迟到写入。

## 10. V1.1 实施补充入口

身份、权限、对象提交、任务隔离、墓碑、会话、出站、RAG和配额的详细规则见[实施补充基线](IMPLEMENTATION_BASELINE.md)。[数据库设计](DATABASE_DESIGN.md)补充数据字典与完整性约束，[API契约](API_CONTRACT.md)补充接口。[测试计划](../06-testing/TEST_PLAN.md)、[部署运维](../07-deployment/DEPLOYMENT_OPERATIONS.md)及[交付清单](../08-delivery/DELIVERY_CHECKLIST.md)定义验收证据。全部实际测试仍待执行。
