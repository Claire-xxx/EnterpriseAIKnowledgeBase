# 第7章详细表设计：补充安全

[返回说明书](../DATABASE_DESIGN.md)。字段、约束、索引与候选SQL由同一模型生成。全部属于待评审候选设计；只有4张身份表有现有迁移。SQL分块按表归属展示，完整执行顺序见[schema-review.sql](schema-review.sql)，不得按本页块顺序逐段执行。

## 7.35 表名：`platform_audit`

**基本信息**

- 中文名称：平台操作审计。
- 所属业务域与服务：补充安全；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存跨租户平台操作审计；不创建伪租户容纳平台日志。
- 一条记录代表：一次平台级操作审计事件；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | platform_audit_pk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `actor_id` | 操作账号，系统事件可空；NULL表示系统操作或无法关联账号 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | platform_audit_actor_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `target_tenant_id` | 平台操作涉及企业，可空；NULL表示全局平台操作 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | platform_audit_target_tenant_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `action` | 审计动作码 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `target_type` | 审计目标类型 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `target_id` | 逻辑目标UUID，不是多态实体外键；NULL表示不针对单个资源 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `result` | 操作结果码 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `request_id` | 请求或后台关联UUID | `uuid` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `details` | 白名单审计元数据 | `jsonb` | 否 | 无数据库默认值；应用显式提供 | platform_audit_details_object_ck | CHECK (jsonb_typeof(details) = 'object') | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `platform_audit_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `platform_audit_details_object_ck` | CHECK | details | `CHECK (jsonb_typeof(details) = 'object')` | 仅允许JSON对象，详细schema由应用校验 |
| `platform_audit_actor_id_fk` | FOREIGN KEY | actor_id | 引用 `app_user(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `platform_audit_target_tenant_id_fk` | FOREIGN KEY | target_tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `platform_audit_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `platform_audit_lookup_idx` | B-tree | target_tenant_id, created_at, id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `platform_audit_actor_id_idx` | B-tree | actor_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

target_tenant_id可空以支持全局操作；actor_id可空代表系统进程。仅平台审计权限可读，默认保留180天，不向普通企业成员暴露跨租户记录。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。本表为追加写事实；仅按经确认保留策略执行受控批量归档/清理，不设置通用updated_at。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。
- `details`结构示例：`{"reason_code": "POLICY_DENIED"}`。示例为结构说明，不是默认值；DB仅校验object，应用按版本化Pydantic schema校验键、类型和必填项，禁止未知秘密字段。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.platform_audit (
  id uuid NOT NULL,
  actor_id uuid,
  target_tenant_id uuid,
  action text NOT NULL,
  target_type text NOT NULL,
  target_id uuid,
  result text NOT NULL,
  request_id uuid NOT NULL,
  details jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT platform_audit_pk PRIMARY KEY (id),
  CONSTRAINT platform_audit_details_object_ck CHECK (jsonb_typeof(details) = 'object')
);
COMMENT ON TABLE public.platform_audit IS '平台操作审计；保存跨租户平台操作审计；不创建伪租户容纳平台日志。';
COMMENT ON COLUMN public.platform_audit.id IS '记录主键';
COMMENT ON COLUMN public.platform_audit.actor_id IS '操作账号，系统事件可空';
COMMENT ON COLUMN public.platform_audit.target_tenant_id IS '平台操作涉及企业，可空';
COMMENT ON COLUMN public.platform_audit.action IS '审计动作码';
COMMENT ON COLUMN public.platform_audit.target_type IS '审计目标类型';
COMMENT ON COLUMN public.platform_audit.target_id IS '逻辑目标UUID，不是多态实体外键';
COMMENT ON COLUMN public.platform_audit.result IS '操作结果码';
COMMENT ON COLUMN public.platform_audit.request_id IS '请求或后台关联UUID';
COMMENT ON COLUMN public.platform_audit.details IS '白名单审计元数据';
COMMENT ON COLUMN public.platform_audit.created_at IS '记录创建时间';
CREATE INDEX platform_audit_lookup_idx ON public.platform_audit USING btree (target_tenant_id, created_at, id);
CREATE INDEX platform_audit_actor_id_idx ON public.platform_audit USING btree (actor_id);

ALTER TABLE public.platform_audit ADD CONSTRAINT platform_audit_actor_id_fk FOREIGN KEY (actor_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.platform_audit ADD CONSTRAINT platform_audit_target_tenant_id_fk FOREIGN KEY (target_tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.36 表名：`policy_change_request`

**基本信息**

- 中文名称：策略变更申请。
- 所属业务域与服务：补充安全；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：审批扩大出站等策略变更；审批通过才原子更新当前策略和历史。
- 一条记录代表：企业一个候选策略版本的审批申请；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | policy_change_request_pk、policy_change_request_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | policy_change_request_tenant_id_uk、policy_change_request_uk、policy_change_request_tenant_id_fk、policy_change_request_requested_by_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `revision` | 策略或安全修订号 | `bigint` | 否 | 无数据库默认值；应用显式提供 | policy_change_request_uk、policy_change_request_revision_nonnegative | CHECK (revision >= 0) | 内部；最小权限，日志只允许白名单 |
| `state` | 处理或生命周期状态 | `text` | 否 | 无数据库默认值；应用显式提供 | policy_change_request_state_ck、policy_change_request_decision_ck | CHECK (state IN ('PENDING_APPROVAL', 'APPROVED', 'REJECTED'))；CHECK ((state = 'PENDING_APPROVAL' AND approved_by IS NULL AND decided_at IS NULL) OR (state IN ('APPROVED','REJECTED') AND approved_by IS NOT NULL AND decided_at IS NOT NULL)) | 内部；最小权限，日志只允许白名单 |
| `snapshot` | 去除秘密的不可变配置或安全变更快照 | `jsonb` | 否 | 无数据库默认值；应用显式提供 | policy_change_request_snapshot_object_ck | CHECK (jsonb_typeof(snapshot) = 'object') | 内部；最小权限，日志只允许白名单 |
| `requested_by` | 发起申请的企业成员 | `uuid` | 否 | 无数据库默认值；应用显式提供 | policy_change_request_requested_by_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `approved_by` | 全局审批账号；NULL表示尚未决定或尚未批准 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | policy_change_request_decision_ck、policy_change_request_approved_by_fk | CHECK ((state = 'PENDING_APPROVAL' AND approved_by IS NULL AND decided_at IS NULL) OR (state IN ('APPROVED','REJECTED') AND approved_by IS NOT NULL AND decided_at IS NOT NULL)) | 内部；最小权限，日志只允许白名单 |
| `approval_reference` | 外部审批凭证引用；NULL表示未附外部审批记录 | `text` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `decided_at` | 审批决定时间；NULL表示等待审批 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | policy_change_request_decision_ck | CHECK ((state = 'PENDING_APPROVAL' AND approved_by IS NULL AND decided_at IS NULL) OR (state IN ('APPROVED','REJECTED') AND approved_by IS NOT NULL AND decided_at IS NOT NULL)) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `policy_change_request_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `policy_change_request_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `policy_change_request_snapshot_object_ck` | CHECK | snapshot | `CHECK (jsonb_typeof(snapshot) = 'object')` | 仅允许JSON对象，详细schema由应用校验 |
| `policy_change_request_uk` | UNIQUE | tenant_id, revision | `UNIQUE (tenant_id, revision)` | 防止同一业务身份重复 |
| `policy_change_request_state_ck` | CHECK | state | `CHECK (state IN ('PENDING_APPROVAL', 'APPROVED', 'REJECTED'))` | 拒绝非法值或不一致字段组合 |
| `policy_change_request_revision_nonnegative` | CHECK | revision | `CHECK (revision >= 0)` | 拒绝非法值或不一致字段组合 |
| `policy_change_request_decision_ck` | CHECK | state, approved_by, decided_at | `CHECK ((state = 'PENDING_APPROVAL' AND approved_by IS NULL AND decided_at IS NULL) OR (state IN ('APPROVED','REJECTED') AND approved_by IS NOT NULL AND decided_at IS NOT NULL))` | 拒绝非法值或不一致字段组合 |
| `policy_change_request_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `policy_change_request_requested_by_fk` | FOREIGN KEY | tenant_id, requested_by | 引用 `membership(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `policy_change_request_approved_by_fk` | FOREIGN KEY | approved_by | 引用 `app_user(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `policy_change_request_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `policy_change_request_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `policy_change_request_uk` | B-tree（约束自动建立） | tenant_id, revision | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `policy_change_request_lookup_idx` | B-tree | tenant_id, state, created_at, id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `policy_change_request_requested_by_idx` | B-tree | tenant_id, requested_by | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `policy_change_request_approved_by_idx` | B-tree | approved_by | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

snapshot不存秘密；批准时锁tenant并检查expected revision。首期状态不扩展撤回/过期；如后续支持须新增状态和迁移，不复用APPROVED。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。
- `snapshot`结构示例：`{"revision": 1}`。示例为结构说明，不是默认值；DB仅校验object，应用按版本化Pydantic schema校验键、类型和必填项，禁止未知秘密字段。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.policy_change_request (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  revision bigint NOT NULL,
  state text NOT NULL,
  snapshot jsonb NOT NULL,
  requested_by uuid NOT NULL,
  approved_by uuid,
  approval_reference text,
  decided_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT policy_change_request_pk PRIMARY KEY (id),
  CONSTRAINT policy_change_request_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT policy_change_request_snapshot_object_ck CHECK (jsonb_typeof(snapshot) = 'object'),
  CONSTRAINT policy_change_request_uk UNIQUE (tenant_id, revision),
  CONSTRAINT policy_change_request_state_ck CHECK (state IN ('PENDING_APPROVAL', 'APPROVED', 'REJECTED')),
  CONSTRAINT policy_change_request_revision_nonnegative CHECK (revision >= 0),
  CONSTRAINT policy_change_request_decision_ck CHECK ((state = 'PENDING_APPROVAL' AND approved_by IS NULL AND decided_at IS NULL) OR (state IN ('APPROVED','REJECTED') AND approved_by IS NOT NULL AND decided_at IS NOT NULL))
);
COMMENT ON TABLE public.policy_change_request IS '策略变更申请；审批扩大出站等策略变更；审批通过才原子更新当前策略和历史。';
COMMENT ON COLUMN public.policy_change_request.id IS '记录主键';
COMMENT ON COLUMN public.policy_change_request.tenant_id IS '所属企业';
COMMENT ON COLUMN public.policy_change_request.revision IS '策略或安全修订号';
COMMENT ON COLUMN public.policy_change_request.state IS '处理或生命周期状态';
COMMENT ON COLUMN public.policy_change_request.snapshot IS '去除秘密的不可变配置或安全变更快照';
COMMENT ON COLUMN public.policy_change_request.requested_by IS '发起申请的企业成员';
COMMENT ON COLUMN public.policy_change_request.approved_by IS '全局审批账号';
COMMENT ON COLUMN public.policy_change_request.approval_reference IS '外部审批凭证引用';
COMMENT ON COLUMN public.policy_change_request.decided_at IS '审批决定时间';
COMMENT ON COLUMN public.policy_change_request.created_at IS '记录创建时间';
COMMENT ON COLUMN public.policy_change_request.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX policy_change_request_lookup_idx ON public.policy_change_request USING btree (tenant_id, state, created_at, id);
CREATE INDEX policy_change_request_requested_by_idx ON public.policy_change_request USING btree (tenant_id, requested_by);
CREATE INDEX policy_change_request_approved_by_idx ON public.policy_change_request USING btree (approved_by);

ALTER TABLE public.policy_change_request ADD CONSTRAINT policy_change_request_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.policy_change_request ADD CONSTRAINT policy_change_request_requested_by_fk FOREIGN KEY (tenant_id, requested_by) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.policy_change_request ADD CONSTRAINT policy_change_request_approved_by_fk FOREIGN KEY (approved_by) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.37 表名：`security_change_ledger`

**基本信息**

- 中文名称：安全变更恢复日志。
- 所属业务域与服务：补充安全；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存撤权、禁用、删除等安全变更，备份恢复后按修订号重放。
- 一条记录代表：一次需要恢复重放的安全事件；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | security_change_ledger_pk、security_change_ledger_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | security_change_ledger_tenant_id_uk、security_change_ledger_tenant_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `event_id` | 安全事件全局去重UUID | `uuid` | 否 | 无数据库默认值；应用显式提供 | security_change_ledger_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `revision` | 策略或安全修订号 | `bigint` | 否 | 无数据库默认值；应用显式提供 | security_change_ledger_revision_nonnegative | CHECK (revision >= 0) | 内部；最小权限，日志只允许白名单 |
| `kind` | 任务或服务类型 | `text` | 否 | 无数据库默认值；应用显式提供 | security_change_ledger_kind_ck | CHECK (kind IN ('DELETION', 'MEMBER_DISABLED', 'GRANT_CHANGED', 'TENANT_DISABLED')) | 内部；最小权限，日志只允许白名单 |
| `target_id` | 逻辑目标UUID，不是多态实体外键 | `uuid` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `snapshot` | 去除秘密的不可变配置或安全变更快照 | `jsonb` | 否 | 无数据库默认值；应用显式提供 | security_change_ledger_snapshot_object_ck | CHECK (jsonb_typeof(snapshot) = 'object') | 内部；最小权限，日志只允许白名单 |
| `committed_at` | 业务变更提交逻辑时间 | `timestamptz` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `exported_at` | 已写入独立安全日志的时间；NULL表示尚未确认导出 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `security_change_ledger_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `security_change_ledger_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `security_change_ledger_snapshot_object_ck` | CHECK | snapshot | `CHECK (jsonb_typeof(snapshot) = 'object')` | 仅允许JSON对象，详细schema由应用校验 |
| `security_change_ledger_uk` | UNIQUE | event_id | `UNIQUE (event_id)` | 防止同一业务身份重复 |
| `security_change_ledger_kind_ck` | CHECK | kind | `CHECK (kind IN ('DELETION', 'MEMBER_DISABLED', 'GRANT_CHANGED', 'TENANT_DISABLED'))` | 拒绝非法值或不一致字段组合 |
| `security_change_ledger_revision_nonnegative` | CHECK | revision | `CHECK (revision >= 0)` | 拒绝非法值或不一致字段组合 |
| `security_change_ledger_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `security_change_ledger_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `security_change_ledger_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `security_change_ledger_uk` | B-tree（约束自动建立） | event_id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `security_change_ledger_lookup_idx` | B-tree | tenant_id, revision, event_id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

snapshot不存正文及秘密；同事务记录变更并推进tenant修订。独立追加备份按event_id去重、按revision恢复；同revision事件作为一组处理，不能只用revision唯一。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。
- `snapshot`结构示例：`{"revision": 1}`。示例为结构说明，不是默认值；DB仅校验object，应用按版本化Pydantic schema校验键、类型和必填项，禁止未知秘密字段。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.security_change_ledger (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  event_id uuid NOT NULL,
  revision bigint NOT NULL,
  kind text NOT NULL,
  target_id uuid NOT NULL,
  snapshot jsonb NOT NULL,
  committed_at timestamptz NOT NULL,
  exported_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT security_change_ledger_pk PRIMARY KEY (id),
  CONSTRAINT security_change_ledger_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT security_change_ledger_snapshot_object_ck CHECK (jsonb_typeof(snapshot) = 'object'),
  CONSTRAINT security_change_ledger_uk UNIQUE (event_id),
  CONSTRAINT security_change_ledger_kind_ck CHECK (kind IN ('DELETION', 'MEMBER_DISABLED', 'GRANT_CHANGED', 'TENANT_DISABLED')),
  CONSTRAINT security_change_ledger_revision_nonnegative CHECK (revision >= 0)
);
COMMENT ON TABLE public.security_change_ledger IS '安全变更恢复日志；保存撤权、禁用、删除等安全变更，备份恢复后按修订号重放。';
COMMENT ON COLUMN public.security_change_ledger.id IS '记录主键';
COMMENT ON COLUMN public.security_change_ledger.tenant_id IS '所属企业';
COMMENT ON COLUMN public.security_change_ledger.event_id IS '安全事件全局去重UUID';
COMMENT ON COLUMN public.security_change_ledger.revision IS '策略或安全修订号';
COMMENT ON COLUMN public.security_change_ledger.kind IS '任务或服务类型';
COMMENT ON COLUMN public.security_change_ledger.target_id IS '逻辑目标UUID，不是多态实体外键';
COMMENT ON COLUMN public.security_change_ledger.snapshot IS '去除秘密的不可变配置或安全变更快照';
COMMENT ON COLUMN public.security_change_ledger.committed_at IS '业务变更提交逻辑时间';
COMMENT ON COLUMN public.security_change_ledger.exported_at IS '已写入独立安全日志的时间';
COMMENT ON COLUMN public.security_change_ledger.created_at IS '记录创建时间';
COMMENT ON COLUMN public.security_change_ledger.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX security_change_ledger_lookup_idx ON public.security_change_ledger USING btree (tenant_id, revision, event_id);

ALTER TABLE public.security_change_ledger ADD CONSTRAINT security_change_ledger_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.38 表名：`mfa_recovery_code`

**基本信息**

- 中文名称：多因素认证恢复码。
- 所属业务域与服务：补充安全；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：提供第二因素丢失时的一次性恢复凭证；验证成功后必须原子消费。
- 一条记录代表：用户的一枚一次性恢复码；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | mfa_recovery_code_pk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `user_id` | 全局用户 | `uuid` | 否 | 无数据库默认值；应用显式提供 | mfa_recovery_code_user_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `code_hash` | 恢复码安全摘要 | `bytea` | 否 | 无数据库默认值；应用显式提供 | mfa_recovery_code_uk | 数据库类型范围；API额外校验长度与业务格式 | 高敏；仅受控认证/运维代码访问，禁止日志与导出 |
| `consumed_at` | 一次性凭证消费时间；NULL表示尚未消费 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `revoked_at` | 撤销时间，NULL表示未撤销 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `mfa_recovery_code_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `mfa_recovery_code_uk` | UNIQUE | code_hash | `UNIQUE (code_hash)` | 防止同一业务身份重复 |
| `mfa_recovery_code_user_id_fk` | FOREIGN KEY | user_id | 引用 `app_user(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `mfa_recovery_code_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `mfa_recovery_code_uk` | B-tree（约束自动建立） | code_hash | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `mfa_recovery_code_lookup_idx` | B-tree | user_id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

通过UPDATE ... WHERE consumed_at IS NULL RETURNING原子消费；重新生成整组恢复码时撤销旧组，禁止再次使用旧码。实现前明确撤销字段或受控删除策略。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.mfa_recovery_code (
  id uuid NOT NULL,
  user_id uuid NOT NULL,
  code_hash bytea NOT NULL,
  consumed_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT mfa_recovery_code_pk PRIMARY KEY (id),
  CONSTRAINT mfa_recovery_code_uk UNIQUE (code_hash)
);
COMMENT ON TABLE public.mfa_recovery_code IS '多因素认证恢复码；提供第二因素丢失时的一次性恢复凭证；验证成功后必须原子消费。';
COMMENT ON COLUMN public.mfa_recovery_code.id IS '记录主键';
COMMENT ON COLUMN public.mfa_recovery_code.user_id IS '全局用户';
COMMENT ON COLUMN public.mfa_recovery_code.code_hash IS '恢复码安全摘要';
COMMENT ON COLUMN public.mfa_recovery_code.consumed_at IS '一次性凭证消费时间';
COMMENT ON COLUMN public.mfa_recovery_code.revoked_at IS '撤销时间，NULL表示未撤销';
COMMENT ON COLUMN public.mfa_recovery_code.created_at IS '记录创建时间';
COMMENT ON COLUMN public.mfa_recovery_code.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX mfa_recovery_code_lookup_idx ON public.mfa_recovery_code USING btree (user_id);

ALTER TABLE public.mfa_recovery_code ADD CONSTRAINT mfa_recovery_code_user_id_fk FOREIGN KEY (user_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.39 表名：`auth_rate_limit`

**基本信息**

- 中文名称：认证限流。
- 所属业务域与服务：补充安全；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：限制暴力登录；对账号和来源使用摘要，Redis故障不能绕过限制。
- 一条记录代表：某种限流范围在一个窗口的计数；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | auth_rate_limit_pk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `account_digest` | 规范化账号的HMAC摘要 | `bytea` | 否 | 无数据库默认值；应用显式提供 | auth_rate_limit_uk、auth_rate_limit_scope_shape_ck | CHECK ((scope = 'ACCOUNT' AND octet_length(source_digest) = 0 AND octet_length(account_digest) = 32) OR (scope = 'SOURCE' AND octet_length(account_digest) = 0 AND octet_length(source_digest) = 32) OR (scope = 'ACCOUNT_SOURCE' AND octet_length(account_digest) = 32 AND octet_length(source_digest) = 32)) | 高敏；仅受控认证/运维代码访问，禁止日志与导出 |
| `source_digest` | 来源的HMAC摘要 | `bytea` | 否 | 无数据库默认值；应用显式提供 | auth_rate_limit_uk、auth_rate_limit_scope_shape_ck | CHECK ((scope = 'ACCOUNT' AND octet_length(source_digest) = 0 AND octet_length(account_digest) = 32) OR (scope = 'SOURCE' AND octet_length(account_digest) = 0 AND octet_length(source_digest) = 32) OR (scope = 'ACCOUNT_SOURCE' AND octet_length(account_digest) = 32 AND octet_length(source_digest) = 32)) | 高敏；仅受控认证/运维代码访问，禁止日志与导出 |
| `window_start` | 认证限流窗口起始时间 | `timestamptz` | 否 | 无数据库默认值；应用显式提供 | auth_rate_limit_uk | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `failure_count` | 失败次数 | `int` | 否 | 无数据库默认值；应用显式提供 | auth_rate_limit_failure_count_nonnegative | CHECK (failure_count >= 0) | 内部；最小权限，日志只允许白名单 |
| `blocked_until` | 临时阻断截止时间；NULL表示当前未设阻断 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `scope` | 账号、来源或组合限流范围 | `text` | 否 | 无数据库默认值；应用显式提供 | auth_rate_limit_uk、auth_rate_limit_scope_ck、auth_rate_limit_scope_shape_ck | CHECK (scope IN ('ACCOUNT', 'SOURCE', 'ACCOUNT_SOURCE'))；CHECK ((scope = 'ACCOUNT' AND octet_length(source_digest) = 0 AND octet_length(account_digest) = 32) OR (scope = 'SOURCE' AND octet_length(account_digest) = 0 AND octet_length(source_digest) = 32) OR (scope = 'ACCOUNT_SOURCE' AND octet_length(account_digest) = 32 AND octet_length(source_digest) = 32)) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `auth_rate_limit_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `auth_rate_limit_uk` | UNIQUE | scope, account_digest, source_digest, window_start | `UNIQUE (scope, account_digest, source_digest, window_start)` | 防止同一业务身份重复 |
| `auth_rate_limit_scope_ck` | CHECK | scope | `CHECK (scope IN ('ACCOUNT', 'SOURCE', 'ACCOUNT_SOURCE'))` | 拒绝非法值或不一致字段组合 |
| `auth_rate_limit_failure_count_nonnegative` | CHECK | failure_count | `CHECK (failure_count >= 0)` | 拒绝非法值或不一致字段组合 |
| `auth_rate_limit_scope_shape_ck` | CHECK | scope, account_digest, source_digest | `CHECK ((scope = 'ACCOUNT' AND octet_length(source_digest) = 0 AND octet_length(account_digest) = 32) OR (scope = 'SOURCE' AND octet_length(account_digest) = 0 AND octet_length(source_digest) = 32) OR (scope = 'ACCOUNT_SOURCE' AND octet_length(account_digest) = 32 AND octet_length(source_digest) = 32))` | 拒绝非法值或不一致字段组合 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `auth_rate_limit_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `auth_rate_limit_uk` | B-tree（约束自动建立） | scope, account_digest, source_digest, window_start | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `auth_rate_limit_lookup_idx` | B-tree | window_start | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

摘要采用带服务端秘密的HMAC，避免低熵邮箱可枚举；密钥轮换须兼顾有效窗口。计数及阻断原子更新，过期窗口按保留规则清理。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.auth_rate_limit (
  id uuid NOT NULL,
  account_digest bytea NOT NULL,
  source_digest bytea NOT NULL,
  window_start timestamptz NOT NULL,
  failure_count int NOT NULL,
  blocked_until timestamptz,
  scope text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT auth_rate_limit_pk PRIMARY KEY (id),
  CONSTRAINT auth_rate_limit_uk UNIQUE (scope, account_digest, source_digest, window_start),
  CONSTRAINT auth_rate_limit_scope_ck CHECK (scope IN ('ACCOUNT', 'SOURCE', 'ACCOUNT_SOURCE')),
  CONSTRAINT auth_rate_limit_failure_count_nonnegative CHECK (failure_count >= 0),
  CONSTRAINT auth_rate_limit_scope_shape_ck CHECK ((scope = 'ACCOUNT' AND octet_length(source_digest) = 0 AND octet_length(account_digest) = 32) OR (scope = 'SOURCE' AND octet_length(account_digest) = 0 AND octet_length(source_digest) = 32) OR (scope = 'ACCOUNT_SOURCE' AND octet_length(account_digest) = 32 AND octet_length(source_digest) = 32))
);
COMMENT ON TABLE public.auth_rate_limit IS '认证限流；限制暴力登录；对账号和来源使用摘要，Redis故障不能绕过限制。';
COMMENT ON COLUMN public.auth_rate_limit.id IS '记录主键';
COMMENT ON COLUMN public.auth_rate_limit.account_digest IS '规范化账号的HMAC摘要';
COMMENT ON COLUMN public.auth_rate_limit.source_digest IS '来源的HMAC摘要';
COMMENT ON COLUMN public.auth_rate_limit.window_start IS '认证限流窗口起始时间';
COMMENT ON COLUMN public.auth_rate_limit.failure_count IS '失败次数';
COMMENT ON COLUMN public.auth_rate_limit.blocked_until IS '临时阻断截止时间';
COMMENT ON COLUMN public.auth_rate_limit.scope IS '账号、来源或组合限流范围';
COMMENT ON COLUMN public.auth_rate_limit.created_at IS '记录创建时间';
COMMENT ON COLUMN public.auth_rate_limit.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX auth_rate_limit_lookup_idx ON public.auth_rate_limit USING btree (window_start);


```

