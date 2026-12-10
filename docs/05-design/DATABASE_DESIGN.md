# 数据库设计 V1.1（全量数据字典补充，设计稿）

关联：[实施基线](IMPLEMENTATION_BASELINE.md)。PostgreSQL为唯一业务事实源。下列为逻辑数据字典，可据此编写迁移；不是已存在数据库。所有表主键id为uuid、created_at/updated_at为timestamptz非空、默认UTC。除特别标注外列非空，?表示可空，JSON默认{}，状态采用text+CHECK，不用任意字符串。tenant本身id即租户键；全局user/session/platform_role/provider_profile不携带tenant_id。租户表均有tenant_id及UNIQUE(tenant_id,id)，跨业务FK均包含tenant_id，禁止只按裸UUID关联。UUID由服务端生成。

## 1. 身份与授权字典

| 表 | 列及类型（公共列之外） | 约束/索引 |
|---|---|---|
| app_user | email_norm text, display_name varchar(100), password_hash text, status text, password_changed_at timestamptz | email_norm唯一；status ACTIVE/DISABLED；邮箱规范化，不擅自去掉加号别名 |
| session | user_id uuid, token_hash bytea, csrf_hash bytea, expires_at/idle_expires_at timestamptz, revoked_at timestamptz? | 全局；FK user RESTRICT；token_hash唯一；索引user/expires |
| platform_role | user_id uuid, role text, mfa_secret_ref text? | 全局；role PLATFORM_ADMIN/OPERATOR/SECURITY_APPROVER；用户/角色唯一 |
| tenant | name varchar(200), status text, auth_revision bigint | ACTIVE/DISABLED；revision≥0 |
| membership | user_id uuid, role text, status text | tenant/user唯一；role ADMIN/MEMBER；status ACTIVE/DISABLED；FK user RESTRICT |
| invitation | email_norm text, role text, token_hash bytea, expires_at timestamptz, accepted_at timestamptz?, purpose text, issuer_id uuid? | token_hash唯一；purpose JOIN/RESET；reset另绑定user_id uuid?；索引tenant/email；一次性条件消费 |
| department | name varchar(200), status text | ACTIVE/DELETED；同租户ACTIVE名称唯一 |
| department_member | department_id uuid, membership_id uuid | 同租户组合FK RESTRICT；组合唯一 |
| knowledge_base | name varchar(200), description text, management_department_id uuid?, state text, permission_version bigint | ACTIVE/DELETING/CLEANUP_FAILED/DELETED；管理部门同租户FK；索引tenant/state/created_at/id |
| member_grant | kb_id uuid, membership_id uuid, capability text | 同租户FK；tenant/kb/member/capability唯一 |
| department_grant | kb_id uuid, department_id uuid, capability text | 同租户FK；tenant/kb/department/capability唯一；capability READ/WRITE/MANAGE |

租户外键均RESTRICT，禁止账号删除级联清空租户内容。最后管理员、最后库管理者及活跃成员条件属于事务不变量：锁tenant、再锁kb后检查，不能只靠前端或不加锁COUNT。禁用成员不删除其历史记录。tenant禁用影响所有业务鉴权。

## 2. 文档和任务字典

| 表 | 列及类型 | 约束/索引 |
|---|---|---|
| upload_receipt | owner_member_id uuid, object_key text, sha256 bytea, size_bytes bigint, media_type text, state text, bound_version_id uuid? | object_key全局唯一；size 0..50000000；hash长度32；TEMP/BOUND/DELETED；TEMP年龄索引 |
| document | kb_id uuid, name text?, sha256 bytea, lifecycle text, effective_version_id uuid?, deleted_at timestamptz? | ACTIVE/DELETING/CLEANUP_FAILED/DELETED；ACTIVE时tenant/kb/sha256部分唯一；同租户库FK |
| document_version | document_id uuid, version_no int, receipt_id uuid?, process_state text, model_profile_id uuid?, extraction_status text, content_digest bytea? | tenant/document/version_no唯一；process PENDING/PROCESSING/READY/FAILED；extraction FULL/PARTIAL/NONE/UNKNOWN |
| chunk | version_id uuid, ordinal int, text_content text, locator jsonb, token_count int | tenant/version/ordinal唯一；ordinal/token_count≥0；locator记录page或heading或sheet/range |
| embedding | chunk_id uuid, profile_id uuid, vector vector(D), digest bytea | tenant/chunk/profile唯一；D由模型profile锁定；不同维度分物理索引表 |
| job | resource_type text, resource_id uuid, version_id uuid?, kind text, round int, state text, attempts int, available_at timestamptz, lease_until timestamptz?, fencing_token bigint, attempt_id uuid?, error_code text? | 稳定业务键tenant/resource/type/version/kind/round唯一，NULL用确定性规范化键business_key text唯一；按state/available_at索引 |
| job_attempt | job_id uuid, attempt_id uuid, token bigint, state text, manifest jsonb, heartbeat_at timestamptz | tenant/job/attempt唯一；仅当前token可提交；manifest含每步摘要和对象键 |
| staging_chunk | job_id uuid, attempt_id uuid, ordinal int, text_content text, locator jsonb, vector_payload bytea?, profile_id uuid? | tenant/attempt/ordinal/profile规范化键唯一；永不直接参与检索 |
| outbox | job_id uuid, event_type text, payload jsonb, published_at timestamptz?, claim_until timestamptz?, attempts int | event_key text唯一；未发送可执行时间索引；payload仅标识符不存正文 |
| cleanup_step | job_id uuid, step text, state text, cursor text?, last_error text? | tenant/job/step唯一；OBJECT/VECTOR/CHUNK/STAGING/CACHE；PENDING/RUNNING/DONE/FAILED |
| deletion_ledger | resource_type text, resource_id uuid, committed_at timestamptz, reason_code text | tenant/resource/type唯一；无正文及文件名；备份恢复重放来源 |
| idempotency_record | member_id uuid, route text, key text, request_digest bytea, state text, result_code int?, result_resource_id uuid?, expires_at timestamptz | tenant/member/route/key唯一；IN_PROGRESS/DONE；只存结果标识不存敏感响应 |

document_version增加UNIQUE(tenant_id,document_id,id)，document的(tenant_id,id,effective_version_id)延迟外键引用该组合，确保有效版本属于本文件。receipt绑定同租户version；循环FK设DEFERRABLE并在同事务内完成。发布时检查ACTIVE父库/文档、版本READY、模型一致和有效租约；状态与指针同事务提交。仅READY不意味着可检索，须是effective_version_id。

job资源采用kind对应检查：INGEST必须有同租户version FK；CLEAN_DOCUMENT必须有document FK；CLEAN_KB必须有kb FK，迁移使用独立可空document_id/kb_id并CHECK恰好一种目标，resource_id仅作统一展示，不能以多态裸ID替代FK。租约领取和终态更新均使用条件UPDATE返回行数。attempt暂存与正式表分开，避免旧Worker覆盖新片段。

## 3. 会话、策略与运维字典

| 表 | 列及类型 | 约束/索引 |
|---|---|---|
| conversation | owner_member_id uuid, next_seq bigint, deleted_at timestamptz? | 同租户membership FK；owner/created_at/id索引 |
| message | conversation_id uuid, seq bigint, pair_id uuid, role text, state text, body text?, client_request_id uuid?, context_digest bytea?, prompt_version text?, policy_version bigint?, heartbeat_at timestamptz? | tenant/conversation/seq唯一；USER/ASSISTANT；助手PENDING/GENERATING/COMPLETED/FAILED/CANCELLED/REVOKED；每会话仅一条活跃助手部分唯一；客户端请求ID在会话内唯一，仅助手保存 |
| message_dependency | message_id uuid, version_id uuid | tenant/message/version唯一；同租户FK RESTRICT，指向保留墓碑；用户/助手pair使用相同依赖集合 |
| citation | message_id uuid, citation_key text, source_type text, version_id uuid?, external_source_id uuid?, locator jsonb | tenant/message/key唯一；INTERNAL/EXTERNAL恰好一种目标；locator不含未经授权正文 |
| external_source | message_id uuid, safe_url text, title text, fetched_at timestamptz, excerpt text?, digest bytea | 同租户消息FK；正文摘要按会话期限清理；引用先消息鉴权再返回 |
| provider_profile | kind text, name text, endpoint_id text, model text?, dimension int?, region text, retention text, secret_ref text, approved_at timestamptz? | 全局运维注册，kind LLM/EMBEDDING/SEARCH；不存明文secret；模型配置不可原地改变维度 |
| tenant_policy | revision bigint, llm_profile_id uuid?, embedding_profile_id uuid?, search_profile_id uuid?, search_enabled bool, rules jsonb, approved_by uuid?, approved_at timestamptz? | 每tenant一行；provider全局FK；无批准默认禁用；规则变更保留policy_history |
| policy_history | revision bigint, snapshot jsonb, actor_id uuid, approved_at timestamptz? | tenant/revision唯一；secret排除 |
| quota_bucket | scope_key text, period_start timestamptz, limit_units bigint, reserved_units bigint, consumed_units bigint | tenant/scope/period唯一；非负；原子预留不超限 |
| usage_event | operation_id uuid, member_id uuid?, message_id uuid?, job_id uuid?, provider_id uuid, input_tokens bigint, output_tokens bigint, estimated bool, price_version text?, cost numeric(18,6)?, currency text? | tenant/operation_id唯一；不明用量标estimated；金额不能用浮点；无价格则cost NULL |
| audit_event | actor_id uuid?, action text, target_type text, target_id uuid?, result text, request_id uuid, details jsonb | tenant/created_at索引；追加写；details字段白名单，无正文/令牌 |

平台操作审计写独立platform_audit（与audit_event同字段但无tenant必填约束、target_tenant_id可空），不能以伪租户混入业务隔离。

## 4. 查询、事务与删除规则

检索必须同时JOIN当前启用membership、READ有效授权、ACTIVE库/文档、有效version和同模型embedding后排序；不先全库top-k再过滤。权限查询使用服务端user及tenant上下文。初期精确检索；索引(tenant_id,kb_id,lifecycle)、chunk(version_id)、embedding(chunk_id,profile_id)、grant主体均建立。是否RLS由安全设计复核；若采用用事务级SET LOCAL及非BYPASSRLS角色，连接池归还后验证清理，不把RLS当作唯一授权。

业务写默认READ COMMITTED加明确行锁；需要版本冲突时WHERE version=expected。禁止跨网络长事务。删除内容表时embedding可随chunk级联、chunk随version的“内容清理”显式删除，但document/version墓碑不物理删除。dependency不可随内容清理级联；消息/会话到期清理可级联依赖和引用。上线迁移使用expand→回填校验→切换→后续contract，保留可回退应用版本。具体SQL迁移实现需通过约束、死锁、并发及恢复测试，不能因存在本字典声称已验证。

```mermaid
erDiagram
  TENANT ||--o{ MEMBERSHIP : contains
  APP_USER ||--o{ MEMBERSHIP : joins
  MEMBERSHIP ||--o{ DEPARTMENT_MEMBER : joins
  DEPARTMENT ||--o{ DEPARTMENT_MEMBER : groups
  KNOWLEDGE_BASE ||--o{ MEMBER_GRANT : grants
  KNOWLEDGE_BASE ||--o{ DEPARTMENT_GRANT : grants
  TENANT ||--o{ KNOWLEDGE_BASE : owns
  KNOWLEDGE_BASE ||--o{ DOCUMENT : contains
  DOCUMENT ||--o{ DOCUMENT_VERSION : retains
  DOCUMENT_VERSION ||--o{ CHUNK : materializes
  CHUNK ||--o{ EMBEDDING : embeds
  DOCUMENT_VERSION ||--o{ JOB : ingests
  JOB ||--o{ JOB_ATTEMPT : fences
  JOB ||--o{ OUTBOX : dispatches
  MEMBERSHIP ||--o{ CONVERSATION : owns
  CONVERSATION ||--o{ MESSAGE : orders
  MESSAGE ||--o{ MESSAGE_DEPENDENCY : depends
  DOCUMENT_VERSION ||--o{ MESSAGE_DEPENDENCY : tombstone
  MESSAGE ||--o{ CITATION : cites
  MESSAGE ||--o{ EXTERNAL_SOURCE : records
```

## 5. 审批、恢复日志与认证补充约束

policy_change_request保存tenant_id、revision bigint、state(PENDING_APPROVAL/APPROVED/REJECTED)、snapshot jsonb、requested_by成员FK、approved_by全局user FK?、approval_reference text?、decided_at timestamptz?；tenant/revision唯一。批准时锁tenant，检查expected active revision，将批准快照写tenant_policy与policy_history并更新修订号。请求者与批准者不能是同一账号；撤回或过期申请不得再次生效。扩大出站、地域/供应商/留存变化均须审批；收紧或关闭可立即生效并审计。

security_change_ledger保存event_id、tenant_id、revision、kind(DELETION/MEMBER_DISABLED/GRANT_CHANGED/TENANT_DISABLED)、target_id、最小变更快照、committed_at及exported_at?；与业务变更同事务写入。独立出口进程复制到追加备份日志，使用event_id去重，记录连续水位并监测延迟。快照不存正文或秘密；恢复按revision顺序重放，不能只有删除记录而遗漏撤权。deletion_ledger为资源墓碑，security_change_ledger为恢复增量，两者职责不同。

platform_role的MFA秘密通过secret_ref存储；mfa_recovery_code全局表保存user_id、code_hash唯一、consumed_at?，事务单次消费；auth_rate_limit保存账号摘要/来源摘要、窗口、失败数及blocked_until（不得明文存密码）；Redis可加速但故障不能绕过限流。invitation的issuer_id引用同租户membership；平台开通邀请issuer_id可空，另记录platform_issuer_user_id，全局FK，两者恰有一个；RESET须绑定user_id且不得变更邮箱身份。


## 6. 全量表目录与实施状态（2026-12-10补齐）

本节统一收录39张逻辑表，补齐此前只在段落中出现的5张表。第1～5节的业务约束继续适用；本节不是已执行DDL或测试报告。仓库迁移001启用pgvector、002定义app_user/tenant/membership、003定义session；存在迁移文件不代表目标数据库已执行。

### 6.1 公共字段与字段记法

每张表均有 `id uuid PRIMARY KEY`（服务端生成，无数据库默认生成承诺）、`created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP`、`updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP`。updated_at由写入方在更新时设置，不依赖默认值自动刷新。追加写表不更新已有事件。逻辑时间用UTC保存。

除全局表和tenant本身外，所有表含 `tenant_id uuid NOT NULL REFERENCES tenant(id) ON DELETE RESTRICT` 及 `UNIQUE(tenant_id,id)`。全局表为app_user、session、platform_role、provider_profile、platform_audit、mfa_recovery_code、auth_rate_limit；platform_audit以可空target_tenant_id记录目标企业。

下列字段规格中的 `?` 表示NULL可用，其他为NOT NULL；可空字段未指定值时为NULL。JSON字段默认 `{}`，但snapshot/manifest等业务内容必须由业务校验，不能把空对象视作完整配置。除公共时间与JSON外，没有明确列出的字段均无数据库默认值，插入方须显式传入；枚举状态按各表CHECK限制。字段规格中的斜线表示分别创建同类型字段，不是一个含斜线的列名。

所有同租户业务外键使用 `(tenant_id,目标id)` 引用目标 `(tenant_id,id)`；全局用户、供应商例外。除本节明确允许的内容清理/到期清理外，默认ON DELETE RESTRICT。索引按所列字段顺序建立，避免为已由唯一约束覆盖的字段重复建索引。

### 6.2 分阶段实施口径

- **基础迁移已有**：4张身份表，尚未据此宣称登录功能完成。
- **核心链路设计待实现**：授权、文档、任务和问答相关表，随对应功能成组落地；不能因为分期而省略租户校验、幂等及删除不可见规则。
- **扩展能力设计待实现**：平台治理、外部搜索、策略审批、配额等随功能启用；若首期启用对应功能，其安全控制也必须同时实现。真实数据接入及上线准入仍按实施基线，不因本节分期而放宽。

### 6.3 逐表说明

#### 01. `app_user` — 用户账号

- **用途**：保存全局账号身份；一个账号可以加入多个企业。
- **范围与状态**：全局；已有SQL迁移，未确认执行。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`email_norm text, display_name varchar(100), password_hash text, status text, password_changed_at timestamptz`。
- **约束与索引**：email_norm唯一；status ACTIVE/DISABLED；邮箱规范化，不擅自去掉加号别名。
- **关联、事务与生命周期**：账号禁用不物理删除；邮箱唯一。密码修改与会话撤销须处于受控事务流程。

#### 02. `session` — 登录会话

- **用途**：保存一次登录及其有效期；注销撤销会话，密码重设撤销该用户全部会话。
- **范围与状态**：全局；已有SQL迁移，未确认执行。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`user_id uuid, token_hash bytea, csrf_hash bytea, expires_at/idle_expires_at timestamptz, revoked_at timestamptz?`。
- **约束与索引**：全局；FK user RESTRICT；token_hash唯一；索引user/expires。
- **关联、事务与生命周期**：闲置和绝对期限均须检查；撤销即失效。索引(user_id,expires_at)，过期记录按安全保留规则批量清理。

#### 03. `platform_role` — 平台角色

- **用途**：保存平台级职责，与企业ADMIN和知识库授权分离；不自动授予租户正文访问权限。
- **范围与状态**：全局；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`user_id uuid, role text, mfa_secret_ref text?`。
- **约束与索引**：全局；role PLATFORM_ADMIN/OPERATOR/SECURITY_APPROVER；用户/角色唯一。
- **关联、事务与生命周期**：同用户可有多角色；删除角色立即影响平台鉴权，敏感操作重新检查MFA状态。

#### 04. `tenant` — 企业

- **用途**：保存企业隔离边界；禁用后拒绝该企业的所有业务内容访问。
- **范围与状态**：租户根实体；已有SQL迁移，未确认执行。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`name varchar(200), status text, auth_revision bigint`。
- **约束与索引**：ACTIVE/DISABLED；revision≥0。
- **关联、事务与生命周期**：auth_revision非负；授权相关变更事务内推进修订号。企业禁用不级联清空数据。

#### 05. `membership` — 企业成员

- **用途**：连接账号与企业；同一账号在不同企业可以有不同角色和启用状态。
- **范围与状态**：租户内；已有SQL迁移，未确认执行。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`user_id uuid, role text, status text`。
- **约束与索引**：tenant/user唯一；role ADMIN/MEMBER；status ACTIVE/DISABLED；FK user RESTRICT。
- **关联、事务与生命周期**：最后有效ADMIN不可直接移除；锁tenant检查。禁用不删除历史消息、任务及审计。

#### 06. `invitation` — 邀请及密码重设凭证

- **用途**：支持邀请入企与密码重设；令牌只存摘要、限时且单次消费。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`email_norm text, role text, token_hash bytea, expires_at timestamptz, accepted_at timestamptz?, purpose text, issuer_id uuid?, reset另绑定user_id uuid?, platform_issuer_user_id uuid?`。
- **约束与索引**：token_hash唯一；purpose JOIN/RESET；reset另绑定user_id uuid?；索引tenant/email；一次性条件消费。
- **关联、事务与生命周期**：JOIN创建成员与消费凭证同事务；RESET绑定用户且不修改邮箱。已有账号须先登录且邮箱匹配。过期默认24小时，重发撤销旧凭证。

#### 07. `department` — 部门

- **用途**：组织成员的授权分组；首期为平面部门，不隐含父子继承权限。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`name varchar(200), status text`。
- **约束与索引**：ACTIVE/DELETED；同租户ACTIVE名称唯一。
- **关联、事务与生命周期**：删除部门时删除授权和成员关系、解除知识库管理部门关联，并在同事务推进修订号。

#### 08. `department_member` — 部门成员关系

- **用途**：表达成员与部门的多对多关系；部门关系本身不直接授予知识库权限。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`department_id uuid, membership_id uuid`。
- **约束与索引**：同租户组合FK RESTRICT；组合唯一。
- **关联、事务与生命周期**：成员与部门均同租户；按membership_id和department_id建立反向查询索引，重复加入不得重复记录。

#### 09. `knowledge_base` — 知识库

- **用途**：组织文档并作为READ/WRITE/MANAGE授权单位；创建时须指定有效管理者。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`name varchar(200), description text, management_department_id uuid?, state text, permission_version bigint`。
- **约束与索引**：ACTIVE/DELETING/CLEANUP_FAILED/DELETED；管理部门同租户FK；索引tenant/state/created_at/id。
- **关联、事务与生命周期**：删除先置DELETING并撤销读取，再后台分页清理；最后有效管理者检查须锁tenant→kb。

#### 10. `member_grant` — 成员知识库授权

- **用途**：表达直接授予企业成员的知识库能力；与有效部门授权取并集。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`kb_id uuid, membership_id uuid, capability text`。
- **约束与索引**：同租户FK；tenant/kb/member/capability唯一。
- **关联、事务与生命周期**：capability CHECK READ/WRITE/MANAGE；授权主体必须是同租户成员；授权修改推进修订号。

#### 11. `department_grant` — 部门知识库授权

- **用途**：表达授予部门的知识库能力；查询时关联当前有效成员及部门关系。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`kb_id uuid, department_id uuid, capability text`。
- **约束与索引**：同租户FK；tenant/kb/department/capability唯一；capability READ/WRITE/MANAGE。
- **关联、事务与生命周期**：capability CHECK READ/WRITE/MANAGE；授权不能跨租户；部门停用/删除使授权不再有效。

#### 12. `upload_receipt` — 文件上传凭证

- **用途**：跟踪对象存储上传与版本绑定；解决对象成功而数据库提交失败产生的孤儿对象。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`owner_member_id uuid, object_key text, sha256 bytea, size_bytes bigint, media_type text, state text, bound_version_id uuid?`。
- **约束与索引**：object_key全局唯一；size 0..50000000；hash长度32；TEMP/BOUND/DELETED；TEMP年龄索引。
- **关联、事务与生命周期**：owner_member_id同租户FK；bound_version_id同租户FK，可延迟约束。TEMP超过24小时且未绑定才回收，不能仅按对象年龄删除。

#### 13. `document` — 文档

- **用途**：保存文档长期身份和生效版本指针；不是原始文件二进制存储。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`kb_id uuid, name text?, sha256 bytea, lifecycle text, effective_version_id uuid?, deleted_at timestamptz?`。
- **约束与索引**：ACTIVE/DELETING/CLEANUP_FAILED/DELETED；ACTIVE时tenant/kb/sha256部分唯一；同租户库FK。
- **关联、事务与生命周期**：effective_version_id必须属于本document：使用(tenant_id,id,effective_version_id)延迟外键。删除后保留最小墓碑、清空名称等内容元数据。

#### 14. `document_version` — 文档版本

- **用途**：保存一次不可变内容版本及处理结果；处理完成且被切换为有效版本后才可检索。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`document_id uuid, version_no int, receipt_id uuid?, process_state text, model_profile_id uuid?, extraction_status text, content_digest bytea?`。
- **约束与索引**：tenant/document/version_no唯一；process PENDING/PROCESSING/READY/FAILED；extraction FULL/PARTIAL/NONE/UNKNOWN。
- **关联、事务与生命周期**：document_id、receipt_id同租户FK；model_profile_id引用全局provider_profile。发布前完整校验；已被历史依赖引用的版本保留墓碑。

#### 15. `chunk` — 文本片段

- **用途**：保存文档切片正文和可定位出处；只对当前有效版本开放检索。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`version_id uuid, ordinal int, text_content text, locator jsonb, token_count int`。
- **约束与索引**：tenant/version/ordinal唯一；ordinal/token_count≥0；locator记录page或heading或sheet/range。
- **关联、事务与生命周期**：version_id同租户FK；locator必须保留真实页码/标题/sheet范围，不能虚构DOCX页码。版本内容清理时显式删除片段。

#### 16. `embedding` — 片段向量

- **用途**：保存片段在指定模型下的向量；模型、维度及索引策略必须一致。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`chunk_id uuid, profile_id uuid, vector vector(D), digest bytea`。
- **约束与索引**：tenant/chunk/profile唯一；D由模型profile锁定；不同维度分物理索引表。
- **关联、事务与生命周期**：chunk_id同租户FK，profile_id全局FK；删除chunk可级联删除embedding。vector(D)是设计占位，迁移前锁定实际D；不同D拆物理表可能增加物理表数量。

#### 17. `job` — 后台任务

- **用途**：作为后台处理事实源，记录入库和删除任务状态；Redis不是唯一任务事实源。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`resource_type text, resource_id uuid, version_id uuid?, kind text, round int, state text, attempts int, available_at timestamptz, lease_until timestamptz?, fencing_token bigint, attempt_id uuid?, error_code text?, business_key text, document_id uuid?, kb_id uuid?`。
- **约束与索引**：稳定业务键tenant/resource/type/version/kind/round唯一，NULL用确定性规范化键business_key text唯一；按state/available_at索引。
- **关联、事务与生命周期**：迁移增加document_id/kb_id同租户FK；INGEST另有version_id，CHECK与kind对应目标。resource_id只展示，不能替代FK。终态提交校验fencing_token与有效租约。

#### 18. `job_attempt` — 任务执行尝试

- **用途**：保留每次领取执行的令牌、心跳与产物清单；隔离重试和过期执行者。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`job_id uuid, attempt_id uuid, token bigint, state text, manifest jsonb, heartbeat_at timestamptz`。
- **约束与索引**：tenant/job/attempt唯一；仅当前token可提交；manifest含每步摘要和对象键。
- **关联、事务与生命周期**：job_id同租户FK；attempt_id全局唯一或建立(tenant_id,attempt_id)唯一供暂存表引用。心跳和提交条件检查当前job令牌。

#### 19. `staging_chunk` — 片段暂存

- **用途**：保存attempt专属未发布产物；不得直接参与用户检索。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`job_id uuid, attempt_id uuid, ordinal int, text_content text, locator jsonb, vector_payload bytea?, profile_id uuid?, normalized_key text`。
- **约束与索引**：tenant/attempt/ordinal/profile规范化键唯一；永不直接参与检索。
- **关联、事务与生命周期**：(tenant_id,attempt_id)关联job_attempt；job_id也须对应同一次尝试，采用复合候选键校验。失效attempt产物24小时后回收。

#### 20. `outbox` — 待投递事件

- **用途**：在业务事务中记录待投递任务事件；至少一次投递，消费者必须幂等。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`job_id uuid, event_type text, payload jsonb, published_at timestamptz?, claim_until timestamptz?, attempts int, event_key text`。
- **约束与索引**：event_key text唯一；未发送可执行时间索引；payload仅标识符不存正文。
- **关联、事务与生命周期**：job_id同租户FK；发布后才写published_at，允许重复投递；领取使用短租约，不能跨网络调用持有业务长事务。

#### 21. `cleanup_step` — 清理步骤

- **用途**：逐步骤记录删除进度，允许失败后续跑；不是恢复删除入口。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`job_id uuid, step text, state text, cursor text?, last_error text?`。
- **约束与索引**：tenant/job/step唯一；OBJECT/VECTOR/CHUNK/STAGING/CACHE；PENDING/RUNNING/DONE/FAILED。
- **关联、事务与生命周期**：job_id同租户FK；清理失败不恢复资源可见性；对象404按已清理处理；cursor用于分页恢复。

#### 22. `deletion_ledger` — 资源删除台账

- **用途**：保留资源删除事实和最小墓碑标识；不保存文件名或正文。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`resource_type text, resource_id uuid, committed_at timestamptz, reason_code text`。
- **约束与索引**：tenant/resource/type唯一；无正文及文件名；备份恢复重放来源。
- **关联、事务与生命周期**：资源类型/ID是墓碑目标，不外键依赖会被清理的内容行；追加写，由安全变更恢复流程引用删除事实。

#### 23. `idempotency_record` — 请求幂等记录

- **用途**：把同一客户端请求映射到既有业务结果；同键异参拒绝，重放前重新鉴权。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`member_id uuid, route text, key text, request_digest bytea, state text, result_code int?, result_resource_id uuid?, expires_at timestamptz`。
- **约束与索引**：tenant/member/route/key唯一；IN_PROGRESS/DONE；只存结果标识不存敏感响应。
- **关联、事务与生命周期**：member_id同租户FK；request_digest使用规范化请求计算。默认保留24小时；result_resource_id为多类型结果标识，读取须重新查业务对象并鉴权。

#### 24. `conversation` — 对话

- **用途**：表示成员拥有的一次对话；租户间不共享，删除后停止普通读取。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`owner_member_id uuid, next_seq bigint, deleted_at timestamptz?`。
- **约束与索引**：同租户membership FK；owner/created_at/id索引。
- **关联、事务与生命周期**：owner_member_id同租户FK；next_seq非负；写消息时原子分配序号。会话默认90天保留，删除/到期清理消息、依赖和引用。

#### 25. `message` — 消息

- **用途**：保存有序用户消息与助手消息，以及生成状态和配置版本。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`conversation_id uuid, seq bigint, pair_id uuid, role text, state text, body text?, client_request_id uuid?, context_digest bytea?, prompt_version text?, policy_version bigint?, heartbeat_at timestamptz?`。
- **约束与索引**：tenant/conversation/seq唯一；USER/ASSISTANT；助手PENDING/GENERATING/COMPLETED/FAILED/CANCELLED/REVOKED；每会话仅一条活跃助手部分唯一；客户端请求ID在会话内唯一，仅助手保存。
- **关联、事务与生命周期**：conversation_id同租户FK；role/state CHECK；pair_id标识问答配对，不是无约束父消息外键。角色相关字段和活跃助手部分唯一约束在DDL中实现。

#### 26. `message_dependency` — 消息文档依赖

- **用途**：记录实际入模文档版本依赖；引用之外的证据也须记录，权限失效时限制整条消息。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`message_id uuid, version_id uuid`。
- **约束与索引**：tenant/message/version唯一；同租户FK RESTRICT，指向保留墓碑；用户/助手pair使用相同依赖集合。
- **关联、事务与生命周期**：message_id和version_id均同租户FK RESTRICT；文档正文清理不能级联删除依赖。消息到期清理可删除依赖。

#### 27. `citation` — 回答引用

- **用途**：保存服务端分配引用ID和出处；内部版本与外部来源恰好选择一种。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`message_id uuid, citation_key text, source_type text, version_id uuid?, external_source_id uuid?, locator jsonb`。
- **约束与索引**：tenant/message/key唯一；INTERNAL/EXTERNAL恰好一种目标；locator不含未经授权正文。
- **关联、事务与生命周期**：message_id同租户FK；内部version与external_source同租户FK；外部来源还须属于同一message，使用组合外键。消息删除时可级联清理。

#### 28. `external_source` — 外部公开来源

- **用途**：保存本条消息使用的外部公开证据；标题和摘要仍按不可信内容处理。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`message_id uuid, safe_url text, title text, fetched_at timestamptz, excerpt text?, digest bytea`。
- **约束与索引**：同租户消息FK；正文摘要按会话期限清理；引用先消息鉴权再返回。
- **关联、事务与生命周期**：message_id同租户FK；safe_url移除凭据和敏感参数，限制协议；摘要随消息到期清理，不当作可执行指令。

#### 29. `provider_profile` — 模型及服务配置

- **用途**：注册经批准的LLM、Embedding或搜索端点；凭据只存secret_ref，不存明文。
- **范围与状态**：全局；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`kind text, name text, endpoint_id text, model text?, dimension int?, region text, retention text, secret_ref text, approved_at timestamptz?`。
- **约束与索引**：全局运维注册，kind LLM/EMBEDDING/SEARCH；不存明文secret；模型配置不可原地改变维度。
- **关联、事务与生命周期**：kind CHECK LLM/EMBEDDING/SEARCH；dimension仅向量模型需要且>0。被引用配置不物理删除，更换模型/维度创建新配置。

#### 30. `tenant_policy` — 企业当前策略

- **用途**：每企业保存一份当前生效策略；未批准的供应商和出站默认拒绝。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`revision bigint, llm_profile_id uuid?, embedding_profile_id uuid?, search_profile_id uuid?, search_enabled bool, rules jsonb, approved_by uuid?, approved_at timestamptz?`。
- **约束与索引**：每tenant一行；provider全局FK；无批准默认禁用；规则变更保留policy_history。
- **关联、事务与生命周期**：tenant_id唯一；provider FK引用全局配置并校验kind。revision非负；批准策略变更须与policy_history及tenant修订更新同事务。

#### 31. `policy_history` — 企业策略历史

- **用途**：保存已生效策略的不可变历史快照；不能用当前策略代替历史追溯。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`revision bigint, snapshot jsonb, actor_id uuid, approved_at timestamptz?`。
- **约束与索引**：tenant/revision唯一；secret排除。
- **关联、事务与生命周期**：actor_id引用全局app_user；snapshot只存规则及配置标识，不含密钥；已生效历史追加写。

#### 32. `quota_bucket` — 配额计数

- **用途**：按企业、范围和周期预留及结算配额，防止并发超额。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`scope_key text, period_start timestamptz, limit_units bigint, reserved_units bigint, consumed_units bigint`。
- **约束与索引**：tenant/scope/period唯一；非负；原子预留不超限。
- **关联、事务与生命周期**：limit_units/reserved_units/consumed_units均>=0；预留采用条件UPDATE，确保reserved+consumed不超过limit。周期和scope_key规范化。

#### 33. `usage_event` — 模型用量明细

- **用途**：保存模型调用用量和可选费用明细，用于统计和对账；不存正文。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`operation_id uuid, member_id uuid?, message_id uuid?, job_id uuid?, provider_id uuid, input_tokens bigint, output_tokens bigint, estimated bool, price_version text?, cost numeric(18,6)?, currency text?`。
- **约束与索引**：tenant/operation_id唯一；不明用量标estimated；金额不能用浮点；无价格则cost NULL。
- **关联、事务与生命周期**：member/message/job均同租户FK；provider_id全局FK。token计数非负；cost非负且与currency/price_version联动；无价格则cost为NULL，估算量须标记。

#### 34. `audit_event` — 企业业务审计

- **用途**：保存企业关键操作的最小审计证据；不是业务正文日志。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`actor_id uuid?, action text, target_type text, target_id uuid?, result text, request_id uuid, details jsonb`。
- **约束与索引**：tenant/created_at索引；追加写；details字段白名单，无正文/令牌。
- **关联、事务与生命周期**：actor_id可空，引用全局app_user表示账号；target_id是多类型逻辑标识，不冒充实体FK。只允许追加写，默认保留180天。

#### 35. `platform_audit` — 平台操作审计

- **用途**：保存跨租户平台操作审计；不创建伪租户容纳平台日志。
- **范围与状态**：全局；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`actor_id uuid?, target_tenant_id uuid?, action text, target_type text, target_id uuid?, result text, request_id uuid, details jsonb`。
- **约束与索引**：无必填tenant_id；actor关联全局app_user，target_tenant关联tenant；追加写；索引target_tenant_id/created_at、request_id。
- **关联、事务与生命周期**：target_tenant_id可空以支持全局操作；actor_id可空代表系统进程。仅平台审计权限可读，默认保留180天，不向普通企业成员暴露跨租户记录。

#### 36. `policy_change_request` — 策略变更申请

- **用途**：审批扩大出站等策略变更；审批通过才原子更新当前策略和历史。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`tenant_id uuid, revision bigint, state text, snapshot jsonb, requested_by uuid, approved_by uuid?, approval_reference text?, decided_at timestamptz?`。
- **约束与索引**：tenant/revision唯一；state PENDING_APPROVAL/APPROVED/REJECTED；requested_by同租户membership FK；approved_by全局app_user FK；请求者与审批者对应账号必须不同。
- **关联、事务与生命周期**：snapshot不存秘密；批准时锁tenant并检查expected revision。首期状态不扩展撤回/过期；如后续支持须新增状态和迁移，不复用APPROVED。

#### 37. `security_change_ledger` — 安全变更恢复日志

- **用途**：保存撤权、禁用、删除等安全变更，备份恢复后按修订号重放。
- **范围与状态**：租户内；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`event_id uuid, tenant_id uuid, revision bigint, kind text, target_id uuid, snapshot jsonb, committed_at timestamptz, exported_at timestamptz?`。
- **约束与索引**：event_id全局唯一；kind DELETION/MEMBER_DISABLED/GRANT_CHANGED/TENANT_DISABLED；索引tenant/revision、未导出committed_at；revision为授权修订号，同修订可有多个事件。
- **关联、事务与生命周期**：snapshot不存正文及秘密；同事务记录变更并推进tenant修订。独立追加备份按event_id去重、按revision恢复；同revision事件作为一组处理，不能只用revision唯一。

#### 38. `mfa_recovery_code` — 多因素认证恢复码

- **用途**：提供第二因素丢失时的一次性恢复凭证；验证成功后必须原子消费。
- **范围与状态**：全局；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`user_id uuid, code_hash bytea, consumed_at timestamptz?`。
- **约束与索引**：全局表，无tenant_id；user关联app_user RESTRICT；code_hash唯一；索引user_id；恢复码仅存安全摘要。
- **关联、事务与生命周期**：通过UPDATE ... WHERE consumed_at IS NULL RETURNING原子消费；重新生成整组恢复码时撤销旧组，禁止再次使用旧码。实现前明确撤销字段或受控删除策略。

#### 39. `auth_rate_limit` — 认证限流

- **用途**：限制暴力登录；对账号和来源使用摘要，Redis故障不能绕过限制。
- **范围与状态**：全局；设计待实现。公共字段和租户字段按6.1节继承。
- **业务字段规格**：`account_digest bytea, source_digest bytea, window_start timestamptz, failure_count int, blocked_until timestamptz?`。
- **约束与索引**：全局表，无tenant_id；account_digest/source_digest/window_start组合唯一；failure_count非负；索引blocked_until、window_start；摘要不是用户外键，覆盖不存在账号的尝试。
- **关联、事务与生命周期**：摘要采用带服务端秘密的HMAC，避免低熵邮箱可枚举；密钥轮换须兼顾有效窗口。计数及阻断原子更新，过期窗口按保留规则清理。


### 6.4 补充字段和约束的实施解释

- invitation中的user_id仅RESET必填；JOIN不绑定重设用户。issuer_id为企业成员邀请者，platform_issuer_user_id为平台开通邀请者，两者恰好一个非空；分别引用同租户membership与全局app_user。
- job的business_key为NOT NULL UNIQUE，document_id/kb_id为实际目标外键；INGEST要求document_id和version_id非空、kb_id空，CLEAN_DOCUMENT要求仅document_id非空，CLEAN_KB要求仅kb_id非空；version须属于document。kind/resource_type值同步约束。
- outbox的event_key为NOT NULL UNIQUE，由业务事件身份稳定生成，不能每次重试生成新值。staging_chunk的normalized_key为NOT NULL UNIQUE，用于明确NULL profile的唯一语义，也可用目标PostgreSQL版本验证过的NULLS NOT DISTINCT复合唯一替代，二选一并在迁移说明登记。
- job_attempt增加UNIQUE(tenant_id,job_id,attempt_id)，staging_chunk以相同组合引用；attempt_id须标识唯一执行尝试。job当前attempt_id允许NULL，不表示每个job只有一个attempt。
- citation增加外部来源同消息组合FK所需的external_source UNIQUE(tenant_id,message_id,id)。内部引用要求version_id非空且external_source_id空；外部引用反之。
- usage_event的operation_id是同一模型调用的稳定标识；重试若产生新的实际计费调用，应产生新operation_id，不能吞掉真实用量。
- auth_rate_limit的账号/来源组合窗口是基础计数；账号全局与来源全局限制通过明确的scope策略实施，不能只限制二者组合而让攻击者更换来源绕过账号限制。scope字段或独立规范化摘要键须在认证实现评审时确定。
- 文档字段text的长度、JSON schema与状态转换须同时落实应用校验；CHECK用于枚举及确定性范围。参数上限继承API契约和实施基线，不以无限text代表无限输入。

## 7. 完整逻辑E-R图（39张表）

为便于阅读，分图展示；表名跨图一致。图中关系不代替复合外键和CHECK规格，平台审计目标、任务统一resource_id等多类型标识不画成实体外键。

### 身份与知识库授权

```mermaid
erDiagram
  AUTH_RATE_LIMIT {
    uuid id PK
  }
  APP_USER ||--o{ SESSION : relates
  APP_USER ||--o{ PLATFORM_ROLE : relates
  APP_USER ||--o{ MEMBERSHIP : relates
  TENANT ||--o{ MEMBERSHIP : relates
  TENANT ||--o{ DEPARTMENT : relates
  TENANT ||--o{ INVITATION : relates
  TENANT ||--o{ KNOWLEDGE_BASE : relates
  MEMBERSHIP ||--o{ DEPARTMENT_MEMBER : relates
  DEPARTMENT ||--o{ DEPARTMENT_MEMBER : relates
  MEMBERSHIP ||--o{ MEMBER_GRANT : relates
  KNOWLEDGE_BASE ||--o{ MEMBER_GRANT : relates
  DEPARTMENT ||--o{ DEPARTMENT_GRANT : relates
  KNOWLEDGE_BASE ||--o{ DEPARTMENT_GRANT : relates
  APP_USER ||--o{ MFA_RECOVERY_CODE : relates
```

### 文档、入库与清理

```mermaid
erDiagram
  MEMBERSHIP ||--o{ UPLOAD_RECEIPT : relates
  KNOWLEDGE_BASE ||--o{ DOCUMENT : relates
  DOCUMENT ||--o{ DOCUMENT_VERSION : relates
  DOCUMENT_VERSION ||--o{ CHUNK : relates
  CHUNK ||--o{ EMBEDDING : relates
  PROVIDER_PROFILE ||--o{ EMBEDDING : relates
  DOCUMENT_VERSION o|--o{ JOB : relates
  DOCUMENT o|--o{ JOB : relates
  KNOWLEDGE_BASE o|--o{ JOB : relates
  JOB ||--o{ JOB_ATTEMPT : relates
  JOB_ATTEMPT ||--o{ STAGING_CHUNK : relates
  JOB ||--o{ OUTBOX : relates
  JOB ||--o{ CLEANUP_STEP : relates
  TENANT ||--o{ DELETION_LEDGER : relates
  MEMBERSHIP ||--o{ IDEMPOTENCY_RECORD : relates
```

### 对话、策略、用量与审计

```mermaid
erDiagram
  MEMBERSHIP ||--o{ CONVERSATION : relates
  CONVERSATION ||--o{ MESSAGE : relates
  MESSAGE ||--o{ MESSAGE_DEPENDENCY : relates
  DOCUMENT_VERSION ||--o{ MESSAGE_DEPENDENCY : relates
  MESSAGE ||--o{ CITATION : relates
  DOCUMENT_VERSION o|--o{ CITATION : relates
  MESSAGE ||--o{ EXTERNAL_SOURCE : relates
  EXTERNAL_SOURCE o|--o{ CITATION : relates
  TENANT ||--o| TENANT_POLICY : relates
  PROVIDER_PROFILE o|--o{ TENANT_POLICY : relates
  TENANT ||--o{ POLICY_HISTORY : relates
  TENANT ||--o{ POLICY_CHANGE_REQUEST : relates
  TENANT ||--o{ QUOTA_BUCKET : relates
  TENANT ||--o{ USAGE_EVENT : relates
  PROVIDER_PROFILE ||--o{ USAGE_EVENT : relates
  TENANT ||--o{ AUDIT_EVENT : relates
  APP_USER o|--o{ PLATFORM_AUDIT : relates
  TENANT ||--o{ SECURITY_CHANGE_LEDGER : relates
```


图例：`||--o{`表示每个子记录有一个父记录、一个父记录可对应零到多条子记录；`o|--o{`表示子记录的该关联可空；`||--o|`表示零或一条配置。auth_rate_limit按摘要键计数，无用户外键，以覆盖不存在账号；图中独立实体不是遗漏关系。document.effective_version_id回指本document的一个可空版本，因循环关系不再重复绘线，必须按第2节复合延迟外键落实。其他可空关联以字段规格为准。

## 8. 迁移与验证检查清单

- 以39个唯一逻辑表名作为目录基线；向量不同维度的物理拆表、迁移版本表、数据库系统表不计入39张。
- 迁移顺序先全局身份和tenant，再成员/授权，再文档与任务，再对话依赖及策略运维；循环FK在目标表建立后ALTER TABLE添加并验证。
- 对现有4张表使用增量迁移，不删除重建，不把本次文档修改当作迁移已执行。先检查真实数据库schema与迁移记录。
- FK、CHECK、唯一键和部分索引须有反例验证：跨租户引用、重复成员、内部外部引用双填、错误任务目标、负配额和错误版本归属均应失败。
- 并发验证覆盖最后管理员、任务重复投递与旧执行者、上传幂等、配额预留、邀请/恢复码单次消费。
- 生命周期验证覆盖撤权后的历史消息、文档删除与Worker发布竞争、清理重试、备份恢复重放安全日志。
- 依照TEST_PLAN记录实测结果；本次仅做文档一致性检查，未执行数据库迁移、压测或真实恢复演练。
