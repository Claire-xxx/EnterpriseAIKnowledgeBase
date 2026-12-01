# 数据库设计 V1.1（设计稿，未执行迁移）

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
