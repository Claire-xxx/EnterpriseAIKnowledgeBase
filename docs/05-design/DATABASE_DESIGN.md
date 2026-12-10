# EnterpriseAIKnowledgeBase 数据库设计说明书

## 资料完整性判断、关键假设与待确认问题

**结论：资料足以形成可评审候选方案，不足以批准生产实施。** 本说明书梳理现有数据库设计，不宣称39表已实现。第7章按业务域拆分，属于本说明书的组成部分，每张表都有字段、约束、索引和候选DDL。

- **已确认事实**：源码基线5534fd4；Compose使用`pgvector/pgvector:pg17`、数据库名/用户均为eakb；迁移001启用vector、002定义app_user/tenant/membership、003定义session。现有FastAPI代码使用psycopg直接SQL；登录密码验证仍返回501。上述事实来自仓库文件，不是运行环境核验。
- **设计建议**：Vue 3 + FastAPI模块化单体 + Celery Worker；共享数据库共享表多租户；PostgreSQL是业务事实源；文件在S3兼容对象存储。SQLAlchemy/Alembic在TECH_STACK中只是建议，未在当前代码落实。
- **关键假设**：候选SQL针对PostgreSQL 17及支持无固定维度vector的pgvector；采用public schema以贴近现有未限定schema的SQL；不提前分区、分库或读写分离。均需架构评审。
- **关键待确认**：精确数据库/扩展版本与镜像摘要、排序规则、Embedding模型与维度、租户与授权范围、真实规模/峰值/增长、保留周期、恢复目标、备份存储和生产角色权限。责任及实施阻断见第14章。
- 实施基线中的20在线用户、10万片段、检索p95≤1秒、RPO≤24小时/RTO≤4小时、90天会话和180天审计均为**未批准建议值**，不是当前规模、服务承诺或验证结果。本次不将其转成硬编码数据库默认值。

## 1. 文档控制

| 项目 | 内容 |
|---|---|
| 文档名称 | 数据库设计说明书 |
| 项目 | EnterpriseAIKnowledgeBase |
| 版本 / 状态 | V1.2 / 候选评审稿，未批准，候选DDL未执行 |
| 作者 | Codex，依据用户要求编写；无人工签署 |
| 评审角色 | 业务、架构、研发、测试、安全及运维负责人，人员待指定 |
| 更新时间 | 2026-12-10，Asia/Shanghai |
| 范围 | 现有资料梳理、39表候选逻辑/物理设计、现状差异、测试与运维交接要求 |
| 不包含 | 应用实现、真实数据库变更、生产参数审批、合规认证和性能承诺 |

| 版本 | 日期 | 修改人 | 修改摘要 |
|---|---|---|---|
| V1.1 | 2026-12-01 | 原资料未署名 | 原逻辑字典、实施补充；未批准 |
| V1.1补充 | 2026-12-10 | Codex | 5534fd4登记39表；字段、DDL及一致性不足 |
| V1.2 | 2026-12-10 | Codex | 重构14章说明书，分域完整字典、统一模型、候选DDL及差异清单 |

关联资料：本仓库[PRD](../03-product/PRD.md)、[实施基线](IMPLEMENTATION_BASELINE.md)、[API契约](API_CONTRACT.md)、[技术栈](../04-architecture/TECH_STACK.md)、[测试计划](../06-testing/TEST_PLAN.md)、[运维手册](../07-deployment/DEPLOYMENT_OPERATIONS.md)、[现有迁移](../../apps/server/migrations/)、[Compose](../../compose.yaml)、[登录代码](../../apps/server/routers/auth.py)。均按5534fd4快照核对，本次不虚构各文档已获审批。

### 1.1 来源冲突与处理

| 来源 | 差异 | 影响及处理 |
|---|---|---|
| TECH_STACK与requirements/代码 | SQLAlchemy/Alembic为建议；当前psycopg、手写SQL | 不宣称ORM已接入；迁移工具待研发选定 |
| TECH_STACK与README/实施基线 | 前者写“PoC假设通过”，后者明确无实测 | 没有报告，不能判定PoC通过；阻塞以实测为依据的决策 |
| 原字典与补充 | 所有表统一updated_at、JSON默认空对象 | 候选取消追加事实表updated_at，JSON必须显式提供，防止空快照冒充有效配置；属于建议变更 |
| 现有4表与候选SQL | 候选约束名和部分检查/索引增加 | 不直接重跑CREATE；必须写增量迁移并确认历史数据满足新约束 |
| 旧设计vector(D) | D未确定，不是可执行类型 | 候选用无固定维度vector+dimension检查，Worker检查模型维度；ANN和固定维度物理方案待评审 |
| API/原字典与任务DDL | 原资料未穷举job/attempt状态 | 候选新增明确状态集合，见第4章；应用映射需评审，不当作既有规则 |
| 旧限流、恢复码设计 | scope与恢复码撤销未定义 | 候选增加scope和revoked_at，必须纳入新迁移/认证验收 |

## 2. 业务背景与设计目标

企业成员在授权库内上传PDF/DOCX/DOC/TXT/MD/XLSX；API登记文件和任务，Worker解析、切片、生成向量并发布版本；提问时先确认企业及库授权，再检索、调用模型、持久化消息和引用。外部公开来源按企业策略可选启用。历史消息读取重新校验依赖权限。

数据库承担身份、组织、授权、文档元数据/正文片段/向量、任务事实、问答证据、策略和审计；原始文件不以bytea存入数据库。Redis仅代理/缓存，不能代替业务事务。

一致性目标：租户关联不串用、同库活动文档去重、任务重复执行不重复发布、删除先不可见后清理、引用可追溯。性能和可用性阈值待真实规模评审后批准；当前没有执行计划、压测、恢复或安全验收结果。

## 3. 数据库架构

| 项目 | 当前证据 | 候选设计 / 待确认 |
|---|---|---|
| 产品版本 | Compose的pg17标签 | PostgreSQL 17语法；补丁、pgvector版本、镜像摘要待锁定 |
| 字符编码 | 仓库未声明初始化编码 | 建议UTF8；部署SELECT核验 |
| 排序规则 | 未声明 | 待运维选择并记录collation provider/版本；邮箱规范化由应用处理，不依赖排序规则忽略大小写 |
| 时区 | timestamptz字段已存在 | 连接TimeZone=UTC，展示转用户时区；数据库不能称为内部“以UTC字符串存储” |
| 实例/数据库/schema | Compose一个db、库eakb | 首期单主实例、eakb/public，API和Worker访问同库，不承诺HA |
| 多租户 | membership设计含tenant_id | 共享表；租户内复合FK+每次查询授权；RLS另评审，候选不启用RLS |
| 主从/分区/分库 | 无实现证据 | 不引入；实际容量、VACUUM压力或恢复窗口证明需要时重评 |

统一SQL在隔离空库执行，先创建39表与候选键，再添加所有外键。schema显式限定public；运行角色不得具有schema CREATE或数据库所有者权限。API负责业务写，Worker只领取/更新所属任务及内容；不是两个服务各自拥有一套重复主数据。

取舍：共享库降低首期运维成本，但隔离依赖应用鉴权、复合关联和测试；独库隔离更强、运维成本更高，待客户硬隔离需求明确后评估。先精确向量检索便于核验授权集合和召回，暂不创建HNSW/IVFFlat索引。无固定维度vector可运行候选DDL，但向量合法维度和同模型约束仍由Worker校验，不宣称支持无限模型无成本混存。

版本特性参考：[PostgreSQL 17约束](https://www.postgresql.org/docs/17/ddl-constraints.html)、[pgvector官方说明](https://github.com/pgvector/pgvector)。目标镜像实际扩展版本仍待确认。

## 4. 统一设计规范

- 表/字段snake_case；主键`表_pk`、唯一约束`表_uk`、检查`表_说明_ck`、外键`表_关联_fk`、索引`表_说明_idx`，具体名称以第7章为准，长度不超过63字节。部分唯一索引是索引，不伪装成可被FK引用的唯一约束。
- UUID由应用生成且无数据库默认值；id为记录全局候选身份，租户内另有UNIQUE(tenant_id,id)。禁止接受客户端指定操作者身份。全局账号与企业成员分开。
- varchar仅在已有明确限制时使用；text并非业务无限长，邮箱、问题和正文限制继承API契约，未批准限制不冒充DB CHECK。计数用int/bigint、非负检查；金额numeric(18,6)，使用货币主单位，currency三位大写码，允许币种待确认；布尔不使用0/1字符串。
- 时间点timestamptz；限流/配额窗口起点同为时间点。若未来增加本地业务日期使用date，不用午夜时间点替代。created_at数据库默认CURRENT_TIMESTAMP；可修改表updated_at由应用实际写入。追加事实policy_history/audit_event/platform_audit/deletion_ledger/usage_event不带updated_at。
- NULL表示未知、尚未产生或不适用，须结合状态解释；空字符串不能代替缺失关系。候选不为所有JSON写`{}`默认；只校验jsonb对象类型，结构由版本化Pydantic模型验证。租户键、权限目标、金额、状态、检索条件不能藏在JSON中。
- 外键ON UPDATE RESTRICT，默认ON DELETE RESTRICT；明确的消息到期和向量内容清理可CASCADE，详见逐表DDL。逻辑删除只用于有状态撤销/异步清理需要的资源，不给每表增加deleted字段。软删除的唯一性用部分唯一索引表达。
- CHECK约束只保证当前行，不跨表查权限或状态；唯一键不能保证“最后一位管理员”事务不变量。

### 4.1 候选状态机与责任

所有状态集合见字段CHECK；状态迁移由业务服务以带旧状态条件的UPDATE负责，数据库CHECK不验证迁移边。以下从原设计整理；新增任务状态命名为建议，待研发/API评审。

状态含义：ACTIVE启用/有效、DISABLED禁用、DELETED已完成删除、DELETING正在删除、CLEANUP_FAILED清理失败、TEMP未绑定临时上传、BOUND已绑定版本、PENDING待执行、PROCESSING处理中、READY版本处理就绪、FAILED失败、RUNNING执行中、SUCCEEDED任务成功、EXPIRED执行租约过期、DONE步骤完成、IN_PROGRESS请求执行中、GENERATING生成中、COMPLETED消息完成、CANCELLED生成取消、REVOKED消息撤销、PENDING_APPROVAL待审批、APPROVED通过、REJECTED拒绝、FULL完整提取、PARTIAL部分提取、NONE无文本、UNKNOWN尚未判断。其他类型值：JOIN入企、RESET重设；INTERNAL内部、EXTERNAL外部；ADMIN企业管理员、MEMBER普通成员；READ读取、WRITE写入、MANAGE管理。平台角色、清理步骤和模型类型的中文含义见字段用途及第7章。

| 对象 | 候选转换 | 实施要求 |
|---|---|---|
| 用户/企业/成员 | ACTIVE ↔ DISABLED | 撤权立即生效，恢复不自动恢复已删除资源 |
| 部门 | ACTIVE → DELETED | 同事务清理关系和授权，不恢复 |
| 知识库/文档 | ACTIVE → DELETING → DELETED；清理失败DELETING → CLEANUP_FAILED → DELETING | 后三态不可读，不提供撤销删除 |
| 上传凭证 | TEMP → BOUND；未绑定TEMP → DELETED；清理BOUND → DELETED | 同事务清空绑定指针，不能只按年龄删BOUND |
| 文档版本 | PENDING → PROCESSING → READY/FAILED | 重试新任务轮次，不原地篡改已发布内容 |
| job（建议） | PENDING → RUNNING → SUCCEEDED/FAILED；可重试RUNNING → PENDING | 过期租约扫描负责恢复；人工重试新round |
| job_attempt（建议） | RUNNING → SUCCEEDED/FAILED/EXPIRED | 终态不再提交；心跳不延续旧token权限 |
| 清理步骤 | PENDING → RUNNING → DONE/FAILED；FAILED → RUNNING | 可重复，已无对象按成功 |
| 消息 | 用户COMPLETED；助手PENDING → GENERATING → COMPLETED/FAILED/CANCELLED；依赖撤权可REVOKED | 断线不等于取消计费；重新鉴权 |
| 策略申请 | PENDING_APPROVAL → APPROVED/REJECTED | 原资料提及撤回/过期但无状态，首期不实现，若要支持需变更设计 |

## 5. 概念模型与实体关系

总览：账号—成员—企业形成用户多企业关系；成员—部门为多对多；成员/部门通过授权关联知识库；知识库—文档—版本—片段—向量逐级归属；成员—对话—消息—引用/依赖记录证据；任务—执行尝试—暂存产物支撑异步发布；平台配置供企业策略引用。

```mermaid
erDiagram
  app_user ||--o{ membership : joins
  tenant ||--o{ membership : contains
  tenant ||--o{ knowledge_base : owns
  knowledge_base ||--o{ document : contains
  document ||--o{ document_version : versions
  document_version ||--o{ chunk : splits
  chunk ||--o{ embedding : embeds
  membership ||--o{ conversation : owns
  conversation ||--o{ message : contains
  message ||--o{ message_dependency : depends
  document_version ||--o{ message_dependency : supports
```

完整39表及PK/FK、可空关系、业务域分图见[实体关系图](database-spec/ER_DIAGRAMS.md)。一条记录的业务粒度与候选唯一键见第6、7章；可空关系不表示可以越过租户鉴权。document有效版本和上传绑定形成循环，通过延迟复合FK检查。

## 6. 表清单

| 序号 | 业务域 | 表名 | 中文名称 | 单行数据含义 | 所属服务 | 数据敏感级别 | 预估规模及依据 |
|---|---|---|---|---|---|---|---|
| 1 | 身份与授权 | `app_user` | 用户账号 | 保存全局账号身份；一个账号可以加入多个企业。 | FastAPI模块化单体 | 高敏 | 待确认；以业务量×保留期和样本行大小估算 |
| 2 | 身份与授权 | `session` | 登录会话 | 保存一次登录及其有效期；注销撤销会话，密码重设撤销该用户全部会话。 | FastAPI模块化单体 | 高敏 | 待确认；以业务量×保留期和样本行大小估算 |
| 3 | 身份与授权 | `platform_role` | 平台角色 | 保存平台级职责，与企业ADMIN和知识库授权分离；不自动授予租户正文访问权限。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 4 | 身份与授权 | `tenant` | 企业 | 保存企业隔离边界；禁用后拒绝该企业的所有业务内容访问。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 5 | 身份与授权 | `membership` | 企业成员 | 连接账号与企业；同一账号在不同企业可以有不同角色和启用状态。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 6 | 身份与授权 | `invitation` | 邀请及密码重设凭证 | 支持邀请入企与密码重设；令牌只存摘要、限时且单次消费。 | FastAPI模块化单体 | 高敏 | 待确认；以业务量×保留期和样本行大小估算 |
| 7 | 身份与授权 | `department` | 部门 | 组织成员的授权分组；首期为平面部门，不隐含父子继承权限。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 8 | 身份与授权 | `department_member` | 部门成员关系 | 表达成员与部门的多对多关系；部门关系本身不直接授予知识库权限。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 9 | 身份与授权 | `knowledge_base` | 知识库 | 组织文档并作为READ/WRITE/MANAGE授权单位；创建时须指定有效管理者。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 10 | 身份与授权 | `member_grant` | 成员知识库授权 | 表达直接授予企业成员的知识库能力；与有效部门授权取并集。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 11 | 身份与授权 | `department_grant` | 部门知识库授权 | 表达授予部门的知识库能力；查询时关联当前有效成员及部门关系。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 12 | 文档与任务 | `upload_receipt` | 文件上传凭证 | 跟踪对象存储上传与版本绑定；解决对象成功而数据库提交失败产生的孤儿对象。 | FastAPI模块化单体/Worker | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 13 | 文档与任务 | `document` | 文档 | 保存文档长期身份和生效版本指针；不是原始文件二进制存储。 | FastAPI模块化单体/Worker | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 14 | 文档与任务 | `document_version` | 文档版本 | 保存一次不可变内容版本及处理结果；处理完成且被切换为有效版本后才可检索。 | FastAPI模块化单体/Worker | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 15 | 文档与任务 | `chunk` | 文本片段 | 保存文档切片正文和可定位出处；只对当前有效版本开放检索。 | FastAPI模块化单体/Worker | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 16 | 文档与任务 | `embedding` | 片段向量 | 保存片段在指定模型下的向量；模型、维度及索引策略必须一致。 | FastAPI模块化单体/Worker | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 17 | 文档与任务 | `job` | 后台任务 | 作为后台处理事实源，记录入库和删除任务状态；Redis不是唯一任务事实源。 | FastAPI模块化单体/Worker | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 18 | 文档与任务 | `job_attempt` | 任务执行尝试 | 保留每次领取执行的令牌、心跳与产物清单；隔离重试和过期执行者。 | FastAPI模块化单体/Worker | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 19 | 文档与任务 | `staging_chunk` | 片段暂存 | 保存attempt专属未发布产物；不得直接参与用户检索。 | FastAPI模块化单体/Worker | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 20 | 文档与任务 | `outbox` | 待投递事件 | 在业务事务中记录待投递任务事件；至少一次投递，消费者必须幂等。 | FastAPI模块化单体/Worker | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 21 | 文档与任务 | `cleanup_step` | 清理步骤 | 逐步骤记录删除进度，允许失败后续跑；不是恢复删除入口。 | FastAPI模块化单体/Worker | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 22 | 文档与任务 | `deletion_ledger` | 资源删除台账 | 保留资源删除事实和最小墓碑标识；不保存文件名或正文。 | FastAPI模块化单体/Worker | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 23 | 文档与任务 | `idempotency_record` | 请求幂等记录 | 把同一客户端请求映射到既有业务结果；同键异参拒绝，重放前重新鉴权。 | FastAPI模块化单体/Worker | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 24 | 对话与引用 | `conversation` | 对话 | 表示成员拥有的一次对话；租户间不共享，删除后停止普通读取。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 25 | 对话与引用 | `message` | 消息 | 保存有序用户消息与助手消息，以及生成状态和配置版本。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 26 | 对话与引用 | `message_dependency` | 消息文档依赖 | 记录实际入模文档版本依赖；引用之外的证据也须记录，权限失效时限制整条消息。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 27 | 对话与引用 | `citation` | 回答引用 | 保存服务端分配引用ID和出处；内部版本与外部来源恰好选择一种。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 28 | 对话与引用 | `external_source` | 外部公开来源 | 保存本条消息使用的外部公开证据；标题和摘要仍按不可信内容处理。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 29 | 策略与运维 | `provider_profile` | 模型及服务配置 | 注册经批准的LLM、Embedding或搜索端点；凭据只存secret_ref，不存明文。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 30 | 策略与运维 | `tenant_policy` | 企业当前策略 | 每企业保存一份当前生效策略；未批准的供应商和出站默认拒绝。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 31 | 策略与运维 | `policy_history` | 企业策略历史 | 保存已生效策略的不可变历史快照；不能用当前策略代替历史追溯。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 32 | 策略与运维 | `quota_bucket` | 配额计数 | 按企业、范围和周期预留及结算配额，防止并发超额。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 33 | 策略与运维 | `usage_event` | 模型用量明细 | 保存模型调用用量和可选费用明细，用于统计和对账；不存正文。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 34 | 策略与运维 | `audit_event` | 企业业务审计 | 保存企业关键操作的最小审计证据；不是业务正文日志。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 35 | 补充安全 | `platform_audit` | 平台操作审计 | 保存跨租户平台操作审计；不创建伪租户容纳平台日志。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 36 | 补充安全 | `policy_change_request` | 策略变更申请 | 审批扩大出站等策略变更；审批通过才原子更新当前策略和历史。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 37 | 补充安全 | `security_change_ledger` | 安全变更恢复日志 | 保存撤权、禁用、删除等安全变更，备份恢复后按修订号重放。 | FastAPI模块化单体 | 内部/含敏感字段，按字段定义 | 待确认；以业务量×保留期和样本行大小估算 |
| 38 | 补充安全 | `mfa_recovery_code` | 多因素认证恢复码 | 提供第二因素丢失时的一次性恢复凭证；验证成功后必须原子消费。 | FastAPI模块化单体 | 高敏 | 待确认；以业务量×保留期和样本行大小估算 |
| 39 | 补充安全 | `auth_rate_limit` | 认证限流 | 限制暴力登录；对账号和来源使用摘要，Redis故障不能绕过限制。 | FastAPI模块化单体 | 高敏 | 待确认；以业务量×保留期和样本行大小估算 |


## 7. 详细表设计

以下五份文件均为本说明书正式组成部分，字段定义不在此重复维护：

1. [7.1～7.11 身份与授权](database-spec/01-tables.md)
2. [7.12～7.23 文档与任务](database-spec/02-tables.md)
3. [7.24～7.28 对话与引用](database-spec/03-tables.md)
4. [7.29～7.34 策略与运维](database-spec/04-tables.md)
5. [7.35～7.39 补充安全](database-spec/05-tables.md)

[完整候选SQL](database-spec/schema-review.sql)用于**全新隔离空库**，不属于apps/server/migrations，不得在现有库直接执行。它包含表、字段注释、命名约束、索引及外键；所有DDL块由同一模型生成，运行[生成器](build_database_spec.py)可同步重建。模型输入为[database_model.json](database_model.json)，设计补充约束由生成器中的显式声明统一管理。

### 7.1 候选设计的重要补充与未决边界

- 无固定维度vector+dimension是本版候选选择，不是已批准模型方案；Worker必须检查profile.kind、profile.dimension与向量长度一致并排除零向量。ANN索引需另行固定维度和操作符类设计。
- job/version归属、当前attempt归属、staging attempt归属、citation外部来源必须属于同一消息，均以复合外键表达；发布、模型类型和审批者不同账号仍由事务检查。
- auth_rate_limit新增scope（ACCOUNT/SOURCE/ACCOUNT_SOURCE），单维缺省摘要用零长度bytea，实际摘要32字节HMAC；三类限制均检查，防止更换来源绕过账号限制。窗口长度/计数阈值待安全确认。
- mfa_recovery_code新增revoked_at；消费要求consumed_at与revoked_at均NULL。重新生成时先撤销旧码再插入新码，同事务完成。
- 追加写事实表不机械配置updated_at；涉及补偿记录的可修改表仍保留updated_at。数据库不设置万能JSON默认值。
- usage_event保留用量事实，但消息到期时通过列级ON DELETE SET NULL(message_id)解除关联，tenant_id不变；这是受控去关联例外，不更改计费事实。引用/依赖/外部来源按消息清理；清理命令先删citation，再删external_source及依赖，最后删消息，避免立即RESTRICT外键的顺序冲突。
- JSON示例只是结构草图：locator按PDF页码、DOCX标题路径、XLSX工作表/范围采用互斥分支；manifest按步骤记录产物键与摘要；payload仅事件资源标识；rules/snapshot按策略版本验证；details按动作白名单验证。完整Pydantic schema尚未实现，启用对应功能前须补齐必填键、最大长度/深度及版本兼容测试，不能把jsonb_typeof当成完整JSON Schema验证。

## 8. 典型查询与性能设计

以下均是代表性SQL，不是已验证执行计划。参数由服务端身份上下文绑定；索引不保证规划器一定选择。预期请求量、租户倾斜和返回量分布待确认。

### 8.1 授权集合内精确检索

```sql
WITH allowed_kb AS (
  SELECT kb.id
  FROM knowledge_base kb
  JOIN tenant t ON t.id = kb.tenant_id AND t.status = 'ACTIVE'
  JOIN membership m ON m.tenant_id = t.id AND m.user_id = %(user_id)s
    AND m.status = 'ACTIVE'
  JOIN app_user u ON u.id = m.user_id AND u.status = 'ACTIVE'
  WHERE kb.tenant_id = %(tenant_id)s AND kb.state = 'ACTIVE'
    AND kb.id = ANY(%(requested_kbs)s::uuid[])
    AND (EXISTS (
      SELECT 1 FROM member_grant g
      WHERE g.tenant_id = kb.tenant_id AND g.kb_id = kb.id
        AND g.membership_id = m.id AND g.capability IN ('READ','WRITE','MANAGE')
    ) OR EXISTS (
      SELECT 1 FROM department_member dm
      JOIN department dep ON dep.tenant_id = dm.tenant_id
        AND dep.id = dm.department_id AND dep.status = 'ACTIVE'
      JOIN department_grant dg ON dg.tenant_id = dep.tenant_id
        AND dg.department_id = dep.id AND dg.kb_id = kb.id
      WHERE dm.tenant_id = kb.tenant_id AND dm.membership_id = m.id
        AND dg.capability IN ('READ','WRITE','MANAGE')
    ))
)
SELECT c.id, c.text_content, c.locator,
       e.vector <=> %(query_vector)s::vector AS distance
FROM document d
JOIN allowed_kb a ON a.id = d.kb_id
JOIN document_version v ON v.tenant_id = d.tenant_id
  AND v.document_id = d.id AND v.id = d.effective_version_id
JOIN chunk c ON c.tenant_id = v.tenant_id AND c.version_id = v.id
JOIN embedding e ON e.tenant_id = c.tenant_id AND e.chunk_id = c.id
WHERE d.tenant_id = %(tenant_id)s AND d.lifecycle = 'ACTIVE'
  AND v.process_state = 'READY' AND e.profile_id = %(profile_id)s
  AND e.dimension = %(dimension)s
ORDER BY distance, c.id LIMIT %(top_k)s;
```

调用前验证query_vector维度、非零以及profile已批准。权限必须在top-k前过滤。授权主体索引、文档tenant/kb/lifecycle、片段tenant/version/ordinal与向量tenant/chunk/profile支持连接；距离排序为精确计算，不宣称B-tree能加速向量距离。

### 8.2 文档稳定分页

```sql
SELECT id, name, created_at FROM document
WHERE tenant_id = %(tenant_id)s AND kb_id = %(kb_id)s AND lifecycle = 'ACTIVE'
  AND (created_at, id) < (%(cursor_time)s, %(cursor_id)s)
ORDER BY created_at DESC, id DESC LIMIT %(limit)s;
```

首次请求省略游标条件；之前必须检查READ。document_lookup_idx字段顺序先等值过滤再排序；limit按API上限校验，游标签名绑定企业、过滤条件和用户可访问范围。

### 8.3 任务领取

```sql
SELECT id FROM job
WHERE state = 'PENDING' AND available_at <= CURRENT_TIMESTAMP
ORDER BY available_at, id FOR UPDATE SKIP LOCKED LIMIT %(batch_size)s;
```

同一短事务更新state、attempts、fencing_token、lease_until并插入job_attempt；job_lookup_idx服务于状态和时间排序。网络模型调用在提交后执行。过期RUNNING恢复另按租约查询评估索引，不能假设available_at索引覆盖所有恢复扫描。

性能验证：准备经批准规模及租户倾斜样本，在隔离环境执行EXPLAIN (ANALYZE, BUFFERS)，记录版本、参数、行数估计误差、排序/临时文件、命中/读取页和p50/p95/p99。查询样本不含真实正文；慢查询采样与pg_stat_statements启用由运维评审。尚未执行这些验证。

## 9. 事务、并发与一致性

默认READ COMMITTED加明确行锁；不把全库SERIALIZABLE作为通用解决方案。统一锁顺序tenant→knowledge_base→document→job，同级多对象按UUID排序。

| 业务 | 短事务边界 | 并发/失败处理 |
|---|---|---|
| 邀请接受 | 锁凭证，验证未接受/未过期，创建用户或绑定现有账号、membership、消费凭证 | 唯一键防重复；失败全部回滚；RESET不能改变邮箱 |
| 授权撤销 | 锁tenant及kb，验证最后管理员/管理者，修改grant并推进修订、写审计和安全日志 | 管理接口expected revision冲突409；所有读取/流输出重新鉴权 |
| 上传登记 | 对象上传在事务外；事务内复核WRITE、锁资源、插入document/version/job/outbox并绑定receipt | 同库摘要部分唯一；响应丢失按幂等键重放；未绑定TEMP对账回收 |
| Worker发布 | 锁job及父资源，比较当前attempt/token/lease、状态、模型和manifest，写正式chunk/embedding、切换有效版本、任务终态 | 旧执行者只能留下隔离暂存；发布失败不暴露半成品；锁顺序统一 |
| 删除 | 先设不可见状态、墓碑、outbox和安全事件再提交；后续清理步骤各自提交 | 清理失败保持不可见；物理清理不删除历史依赖墓碑 |
| 生成消息 | 锁conversation分配seq、创建消息及依赖/配额预留后提交；模型调用在事务外 | 部分唯一限制活跃生成；断线依然结算；生成前后与流批次校验修订 |
| 配额 | 条件UPDATE预留，结果按usage_event operation_id结算 | 禁止读后无锁写；结果未知保守保留并对账，不默默免计费 |
| 审批 | 锁tenant，比对策略版本和请求账号，插入history、更新policy、申请终态及审计 | 审批人全局账号必须不同于requested_by对应user；同revision事件可能多条 |
| 恢复码 | UPDATE设置consumed_at，WHERE未消费/未撤销，RETURNING检测1行 | 并发只允许一次成功；认证失败回滚/拒绝 |

死锁40P01、序列化40001只对可幂等的完整短事务有限重试，指数退避加抖动；次数及lock_timeout/statement_timeout待目标环境测试后配置。唯一冲突按业务解释，不无限重试；外部模型调用不随DB事务重试盲目重复计费。Outbox至少一次投递，稳定事件键和任务业务键去重；对象存储失败与DB失败由TEMP、清理步骤和对账器修复，不伪称分布式原子提交。

## 10. 安全、权限与隐私

敏感级别为本项目设计分类，不是法定密级：正文/向量/邮箱为敏感，认证摘要及秘密引用为高敏，资源状态为内部。数据库外键只能保证关联完整性，不能阻止合法账号执行未授权SELECT。

- 数据库所有者/迁移账号、API角色、Worker角色、只读监控、备份账号分离；当前Compose的eakb可能为初始化超级用户，必须核验，禁止直接作生产运行身份。
- 建议撤销PUBLIC对public schema CREATE权限；运行角色只授予所需表动作。Worker权限不足以单靠GRANT限制attempt级发布，必须受控发布函数或受审查条件更新；采用哪种方案待安全评审，不能宣称DB已隔离旧执行者。
- 密码Argon2id参数经环境校准；会话/邀请仅存摘要；恢复码不可逆；来源及账号限流键用HMAC。模型密钥在外部安全存储，数据库只存引用。摘要和秘密引用也不公开。
- TLS连接、加密备份及静态存储保护由部署配置落实；当前本地Compose未展示TLS，不称已启用。数据/备份地域和合规适用范围待确认，不虚构认证要求。
- 授权导出和下载必须重新查企业/成员/库状态；平台角色不自动读租户内容。日志禁止正文、令牌、密码、密钥、原始敏感URL；审计details白名单。
- 正文删除后，保留最小document/version墓碑支撑依赖。备份中旧数据按批准保留策略处理；恢复必须重放安全变更再开放业务，不能声称逻辑删除同时清除了历史备份。

## 11. 容量、运维与恢复

### 11.1 容量与连接

所有实际输入待确认。容量估算：片段数≈文档数×每文档平均片段数；向量数据≈片段数×每片段模型数×(4×维度+类型开销)；正文≈片段数×平均UTF8字节数；总存储还需关系行头/TOAST、B-tree、WAL、暂存、膨胀、安全日志、备份及恢复临时空间。原始文件另计对象存储。不得把理论向量长度当成实际磁盘占用；用pg_total_relation_size测样本并外推。

连接预算：API进程数×每进程池上限 + Worker进程数×池上限 + 迁移/备份/监控连接 + 运维预留 < max_connections。当前代码每请求psycopg.connect，无连接池证据；池大小、队列等待、连接超时按压测决定。

### 11.2 监控与维护

监测连接占用、事务时长/idle in transaction、锁等待/死锁、磁盘与WAL增长、复制延迟（若引入）、autovacuum进度、dead tuples、临时文件、任务队列年龄、租约过期、清理残留、备份年龄和安全日志导出水位。阈值按容量余量、正常基线和恢复目标批准；原实施基线的时间阈值只是建议。安排ANALYZE/autovacuum检查、过期会话/限流/幂等清理、TEMP对账及失败任务扫描；不例行全库VACUUM FULL或无依据重建所有索引。

### 11.3 备份恢复交接

备份频率、保留、RPO/RTO和异地位置待运维/业务批准。候选：小规模先验证pg_dump自定义格式+全局角色配置受控备份+对象存储一致性清单；如需更小RPO，采用物理基础备份+WAL归档/PITR，另做设计，不假装逻辑备份支持任意时点恢复。

恢复步骤：停止业务并隔离网络→确认目标版本/扩展→准备空实例和角色→恢复DB与对应对象清单→校验迁移、行数、FK、有效版本和对象存在性→从独立追加日志重放撤权/禁用/删除事件→撤销旧会话并复核供应商秘密→执行授权及问答冒烟→经批准开放。记录备份点、实际数据损失窗口和总恢复耗时，与批准RPO/RTO比较。

安全事件连续水位、导出中断和同revision多事件完整性必须演练；如果无法证明重放完整，保持受保护内容关闭，不能先放行后修复。恢复演练周期待确认，目前无演练证据。

## 12. 数据迁移与发布

- **新建验证库**：记录PostgreSQL/pgvector精确版本、UTF8/collation/TimeZone及角色→在空库执行候选SQL→运行第13章反例→完成业务验证后再转为版本化正式迁移。候选脚本非幂等部署脚本，不使用IF NOT EXISTS掩盖不一致结构。
- **现有环境**：先查询迁移记录和pg_catalog实际schema，核实001/002/003是否执行；不可依据文件存在跳过检查。既有4表不得重建，候选命名变化应显式RENAME/增量ADD约束。
- **执行顺序**：身份和租户→授权→文档/任务→对话/策略→延迟循环FK→索引→校验。正式004及后续迁移命名、工具和拆分待研发选定，本文不伪造已存在迁移。
- **兼容与回填**：expand新增可空字段/表，部署兼容双读或旧写处理，批量回填并记录游标与校验摘要，验证无NULL/孤儿/重复再加NOT NULL或切换；最后单独contract。新增恢复码撤销和限流scope需迁移旧数据或使旧记录受控失效。
- **锁与资源**：ADD CHECK/FK可评估NOT VALID后VALIDATE，UNIQUE必须先清重复；大表索引评估CREATE INDEX CONCURRENTLY（不得在普通事务块中），与本候选空库事务脚本分开。设置锁等待预算、监测WAL/磁盘，失败按检查点修复。
- **前置条件**：已批准模型/版本/保留和权限；备份可恢复；回填脚本重复执行不重复写；预演时间满足窗口；新旧应用兼容验证通过。
- **上线检查**：版本、约束有效性、索引状态、任务租约、授权负例、引用归属、典型计划、备份/日志导出监控。
- **回退**：优先回退应用并保留新增兼容表/列；停止新写后对账，不能用DROP TABLE回退已产生业务数据。删列、清正文、模型向量重建、收紧约束均可能不可逆；按独立备份与恢复计划处理并说明数据丢失窗口。禁止宣称无风险回退。

## 13. 测试与验收

以下全部为待执行用例；合成数据、隔离数据库。预期是验收标准，不是实测结论。

| 编号 | 场景 | 前置条件 | 操作 | 预期结果 | 验证方式 |
|---|---|---|---|---|---|
| DB-01 | 字段边界 | 空候选库 | 插入负计数、超50MB、错误摘要长度、数组JSON | CHECK拒绝，合法边界成功 | SQLSTATE/回查 |
| DB-02 | NULL及组合 | 准备来源/消息 | 引用双填/都空、BOUND无版本 | CHECK拒绝 | 23514及事务回滚 |
| DB-03 | 业务唯一 | 同企业成员/库 | 重复成员、活动文档摘要、活跃生成 | 拒绝重复；删除后按部分索引允许新文档 | 23505/行数 |
| DB-04 | 租户关联 | 两企业 | 跨租户片段、授权、消息依赖关联 | 复合FK拒绝 | 23503 |
| DB-05 | 版本归属 | 两文档 | 将A有效版本指向B版本、错误receipt绑定 | 提交失败；正确循环同事务成功 | 延迟FK COMMIT |
| DB-06 | 消息归属 | 两消息 | 引用另一消息external_source | FK拒绝 | SQLSTATE |
| DB-07 | 状态机 | 各状态样本 | 绕过合法迁移边调用业务接口 | 应用拒绝；合法边成功 | API+DB状态 |
| DB-08 | 最后管理员 | 两并发连接 | 同时移除最后管理者 | 至少保留有效管理者 | 并发事务记录 |
| DB-09 | 任务过期 | 两Worker尝试 | 旧attempt在新attempt发布后提交 | 无有效指针覆盖；旧暂存可回收 | 条件更新行数/产物清单 |
| DB-10 | 幂等和投递 | 请求键固定 | 同键重放、异参、outbox重复投递 | 单任务；异参409；不重复结果 | API+业务唯一键 |
| DB-11 | 单次凭证 | 未消费邀请/恢复码 | 两并发接受/消费 | 仅一次消费；撤销码拒绝 | RETURNING/状态 |
| DB-12 | 配额 | 剩余额度受限 | 并发预留及失败结算 | 不超额、不负数、调用明细不丢 | 计数及事件对账 |
| DB-13 | 事务回滚 | 已上传TEMP对象 | DB登记中注入失败 | 无半条文档；TEMP留待对账回收 | 行数+对象清单 |
| DB-14 | 授权负例 | 两企业及库授权 | 伪造tenant、撤权后检索/历史/流输出 | 无越权内容；外键不是唯一防线 | API与审计检查 |
| DB-15 | 删除竞争 | Worker处理中 | 删除后再发布，清理部分失败 | 不可见，不复活；步骤可重试 | API+有效指针 |
| DB-16 | 向量一致性 | 两种维度/profile | 插错维度、错误kind及零向量 | 行内维度DB拒绝；模型一致性Worker拒绝 | SQL+Worker反例 |
| DB-17 | 迁移回填 | 现有4表样本 | 预演增量迁移和中断续跑 | 无身份丢失、无重复、兼容旧应用 | schema diff/校验摘要 |
| DB-18 | 典型查询 | 批准规模/倾斜样本 | 授权检索、分页、任务扫描 | 结果正确；性能对批准目标报告 | EXPLAIN与压测报告 |
| DB-19 | 最小权限 | 独立DB角色 | API执行DDL/Worker越界写/监控读正文 | DB权限或受控函数拒绝 | GRANT清单及负例 |
| DB-20 | 备份恢复 | 完整备份与独立安全日志 | 恢复旧备份、重放撤权/删除 | 撤权不复活；对象一致；实测损失/耗时满足批准目标 | 恢复演练报告 |
| DB-21 | 维护清理 | 到期消息和依赖 | 清理消息/引用/来源，保留文档墓碑 | FK不阻塞合法清理且无孤儿 | SQL行数/FK验证 |
| DB-22 | 排序编码 | 目标collation | 中文、邮箱别名、相同时间游标分页 | 字符正确、无重复漏项、邮箱规范一致 | SQL/API样本 |

## 14. 风险、待确认事项与评审清单

| 问题 | 影响 | 优先级 | 建议措施 | 责任角色 | 阻塞 |
|---|---|---|---|---|---|
| 精确PG/扩展版本、排序规则未锁 | SQL/备份/比较行为不确定 | P0 | 锁镜像摘要并空库执行验证 | 架构、运维 | 正式迁移与上线 |
| 模型维度及无固定维度方案未批准 | 检索及索引方案未定 | P0 | 批准模型并验证向量边界/精确检索 | AI研发、架构 | 向量链路发布 |
| 39表及安全范围未签署 | 开发范围膨胀 | P1 | 按功能分期，启用功能同时实现对应安全表 | 产品、架构 | 范围冻结 |
| 当前登录仅查询账号 | 无完整认证 | P0 | 密码、会话、限流和MFA按启用范围实现 | 后端、安全 | 真实数据接入 |
| ORM/迁移框架与源码不一致 | 双重schema来源 | P1 | 确定手写迁移或Alembic及唯一版本记录 | 研发 | 增量迁移 |
| 并发状态/Worker权限未经验证 | 半发布及越权 | P0 | 条件更新/受控函数、故障注入和双连接测试 | 后端、测试、安全 | 业务发布 |
| 规模/增长/峰值未知 | 索引、连接数、存储不能定标 | P1 | 提供负载输入并压测 | 业务、测试、运维 | 性能验收 |
| 保留、备份、RPO/RTO未批准 | 删除和恢复不可验收 | P0 | 明确保留和恢复目标，完成演练 | 业务、安全、运维 | 生产上线 |
| 安全日志导出水位未实现 | 旧备份可能复活授权 | P0 | 独立追加日志、连续水位及重放演练 | 后端、运维 | 恢复后开放 |
| DDL尚未在目标服务器执行 | 结构正确性未获运行验证 | P0 | 隔离环境执行全部候选SQL及反例 | 数据库、测试 | 迁移批准 |

评审逐项签署（人员、日期、结论均待提供）：需求覆盖及单行粒度；字段含义/NULL/单位/默认值；主外键类型与候选键；索引服务实际查询及成本；状态迁移/并发/幂等；权限/敏感字段/删除与备份；模型、字典、图、SQL一致；迁移及回填预演；备份恢复和验收证据。未通过项必须有责任角色、处置和复审记录，不能用本文“建议”替代审批。

### 14.1 一致性自检与验证边界

- 静态生成检查：39张表、字段说明完整、命名不超63字节、约束/索引名称不重复；外键列存在、类型匹配、引用完整主键/唯一键；每表字段、索引、外键及SQL从同一声明生成，分域ER由相同外键生成。
- 待验证：PostgreSQL/pgvector实际执行、Mermaid渲染、增量迁移、历史数据兼容、并发/故障注入、执行计划、性能、最小权限、备份恢复。环境无可用psql/docker命令，本次没有执行SQL或启动数据库。
- 结构自检不证明业务规则完善、安全或性能达标；JSON schema与跨表模型/权限/审批关系仍由业务实现与测试验证。说明书可进入评审，未获得实施批准。
