# 第7章详细表设计：策略与运维

[返回说明书](../DATABASE_DESIGN.md)。字段、约束、索引与候选SQL由同一模型生成。全部属于待评审候选设计；只有4张身份表有现有迁移。SQL分块按表归属展示，完整执行顺序见[schema-review.sql](schema-review.sql)，不得按本页块顺序逐段执行。

## 7.29 表名：`provider_profile`

**基本信息**

- 中文名称：模型及服务配置。
- 所属业务域与服务：策略与运维；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：注册经批准的LLM、Embedding或搜索端点；凭据只存secret_ref，不存明文。
- 一条记录代表：一份不可变的模型或搜索端点配置；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | provider_profile_pk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `kind` | 任务或服务类型 | `text` | 否 | 无数据库默认值；应用显式提供 | provider_profile_kind_ck、provider_profile_dimension_ck | CHECK (kind IN ('LLM', 'EMBEDDING', 'SEARCH'))；CHECK ((kind = 'EMBEDDING' AND dimension IS NOT NULL AND dimension > 0 AND model IS NOT NULL) OR (kind <> 'EMBEDDING' AND dimension IS NULL)) | 内部；最小权限，日志只允许白名单 |
| `name` | 显示名称 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `endpoint_id` | 受控端点注册标识 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `model` | 供应商模型标识；NULL表示搜索服务不指定模型 | `text` | 是 | 无数据库默认值；应用显式提供或NULL | provider_profile_dimension_ck | CHECK ((kind = 'EMBEDDING' AND dimension IS NOT NULL AND dimension > 0 AND model IS NOT NULL) OR (kind <> 'EMBEDDING' AND dimension IS NULL)) | 内部；最小权限，日志只允许白名单 |
| `dimension` | 向量维度，正整数；NULL表示不是Embedding服务 | `int` | 是 | 无数据库默认值；应用显式提供或NULL | provider_profile_dimension_ck | CHECK ((kind = 'EMBEDDING' AND dimension IS NOT NULL AND dimension > 0 AND model IS NOT NULL) OR (kind <> 'EMBEDDING' AND dimension IS NULL)) | 内部；最小权限，日志只允许白名单 |
| `region` | 经登记的数据处理地域 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `retention` | 供应商数据留存说明 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `secret_ref` | 密钥存储引用，不是明文密钥 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 高敏；仅受控认证/运维代码访问，禁止日志与导出 |
| `approved_at` | 批准时间；NULL表示尚未批准 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `provider_profile_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `provider_profile_kind_ck` | CHECK | kind | `CHECK (kind IN ('LLM', 'EMBEDDING', 'SEARCH'))` | 拒绝非法值或不一致字段组合 |
| `provider_profile_dimension_ck` | CHECK | kind, dimension, model | `CHECK ((kind = 'EMBEDDING' AND dimension IS NOT NULL AND dimension > 0 AND model IS NOT NULL) OR (kind <> 'EMBEDDING' AND dimension IS NULL))` | 拒绝非法值或不一致字段组合 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `provider_profile_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |

**关联与生命周期**

kind CHECK LLM/EMBEDDING/SEARCH；dimension仅向量模型需要且>0。被引用配置不物理删除，更换模型/维度创建新配置。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.provider_profile (
  id uuid NOT NULL,
  kind text NOT NULL,
  name text NOT NULL,
  endpoint_id text NOT NULL,
  model text,
  dimension int,
  region text NOT NULL,
  retention text NOT NULL,
  secret_ref text NOT NULL,
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT provider_profile_pk PRIMARY KEY (id),
  CONSTRAINT provider_profile_kind_ck CHECK (kind IN ('LLM', 'EMBEDDING', 'SEARCH')),
  CONSTRAINT provider_profile_dimension_ck CHECK ((kind = 'EMBEDDING' AND dimension IS NOT NULL AND dimension > 0 AND model IS NOT NULL) OR (kind <> 'EMBEDDING' AND dimension IS NULL))
);
COMMENT ON TABLE public.provider_profile IS '模型及服务配置；注册经批准的LLM、Embedding或搜索端点；凭据只存secret_ref，不存明文。';
COMMENT ON COLUMN public.provider_profile.id IS '记录主键';
COMMENT ON COLUMN public.provider_profile.kind IS '任务或服务类型';
COMMENT ON COLUMN public.provider_profile.name IS '显示名称';
COMMENT ON COLUMN public.provider_profile.endpoint_id IS '受控端点注册标识';
COMMENT ON COLUMN public.provider_profile.model IS '供应商模型标识';
COMMENT ON COLUMN public.provider_profile.dimension IS '向量维度，正整数';
COMMENT ON COLUMN public.provider_profile.region IS '经登记的数据处理地域';
COMMENT ON COLUMN public.provider_profile.retention IS '供应商数据留存说明';
COMMENT ON COLUMN public.provider_profile.secret_ref IS '密钥存储引用，不是明文密钥';
COMMENT ON COLUMN public.provider_profile.approved_at IS '批准时间';
COMMENT ON COLUMN public.provider_profile.created_at IS '记录创建时间';
COMMENT ON COLUMN public.provider_profile.updated_at IS '最近修改时间，由应用维护';


```

## 7.30 表名：`tenant_policy`

**基本信息**

- 中文名称：企业当前策略。
- 所属业务域与服务：策略与运维；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：每企业保存一份当前生效策略；未批准的供应商和出站默认拒绝。
- 一条记录代表：企业唯一一份当前策略；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | tenant_policy_pk、tenant_policy_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | tenant_policy_tenant_id_uk、tenant_policy_uk、tenant_policy_tenant_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `revision` | 策略或安全修订号 | `bigint` | 否 | 无数据库默认值；应用显式提供 | tenant_policy_revision_nonnegative | CHECK (revision >= 0) | 内部；最小权限，日志只允许白名单 |
| `llm_profile_id` | 生成模型配置；NULL表示未配置生成服务 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | tenant_policy_llm_profile_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `embedding_profile_id` | 向量模型配置；NULL表示未配置向量服务 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | tenant_policy_embedding_profile_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `search_profile_id` | 搜索服务配置；NULL表示未配置搜索服务 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | tenant_policy_search_profile_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `search_enabled` | 是否启用外部搜索 | `bool` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `rules` | 企业出站及使用规则 | `jsonb` | 否 | 无数据库默认值；应用显式提供 | tenant_policy_rules_object_ck | CHECK (jsonb_typeof(rules) = 'object') | 内部；最小权限，日志只允许白名单 |
| `approved_by` | 全局审批账号；NULL表示尚未决定或尚未批准 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | tenant_policy_approved_by_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `approved_at` | 批准时间；NULL表示尚未批准 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `tenant_policy_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `tenant_policy_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `tenant_policy_rules_object_ck` | CHECK | rules | `CHECK (jsonb_typeof(rules) = 'object')` | 仅允许JSON对象，详细schema由应用校验 |
| `tenant_policy_uk` | UNIQUE | tenant_id | `UNIQUE (tenant_id)` | 防止同一业务身份重复 |
| `tenant_policy_revision_nonnegative` | CHECK | revision | `CHECK (revision >= 0)` | 拒绝非法值或不一致字段组合 |
| `tenant_policy_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `tenant_policy_llm_profile_id_fk` | FOREIGN KEY | llm_profile_id | 引用 `provider_profile(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `tenant_policy_embedding_profile_id_fk` | FOREIGN KEY | embedding_profile_id | 引用 `provider_profile(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `tenant_policy_search_profile_id_fk` | FOREIGN KEY | search_profile_id | 引用 `provider_profile(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `tenant_policy_approved_by_fk` | FOREIGN KEY | approved_by | 引用 `app_user(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `tenant_policy_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `tenant_policy_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `tenant_policy_uk` | B-tree（约束自动建立） | tenant_id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `tenant_policy_llm_profile_id_idx` | B-tree | llm_profile_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `tenant_policy_embedding_profile_id_idx` | B-tree | embedding_profile_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `tenant_policy_search_profile_id_idx` | B-tree | search_profile_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `tenant_policy_approved_by_idx` | B-tree | approved_by | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

tenant_id唯一；provider FK引用全局配置并校验kind。revision非负；批准策略变更须与policy_history及tenant修订更新同事务。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。
- `rules`结构示例：`{"external_search": false}`。示例为结构说明，不是默认值；DB仅校验object，应用按版本化Pydantic schema校验键、类型和必填项，禁止未知秘密字段。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.tenant_policy (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  revision bigint NOT NULL,
  llm_profile_id uuid,
  embedding_profile_id uuid,
  search_profile_id uuid,
  search_enabled bool NOT NULL,
  rules jsonb NOT NULL,
  approved_by uuid,
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT tenant_policy_pk PRIMARY KEY (id),
  CONSTRAINT tenant_policy_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT tenant_policy_rules_object_ck CHECK (jsonb_typeof(rules) = 'object'),
  CONSTRAINT tenant_policy_uk UNIQUE (tenant_id),
  CONSTRAINT tenant_policy_revision_nonnegative CHECK (revision >= 0)
);
COMMENT ON TABLE public.tenant_policy IS '企业当前策略；每企业保存一份当前生效策略；未批准的供应商和出站默认拒绝。';
COMMENT ON COLUMN public.tenant_policy.id IS '记录主键';
COMMENT ON COLUMN public.tenant_policy.tenant_id IS '所属企业';
COMMENT ON COLUMN public.tenant_policy.revision IS '策略或安全修订号';
COMMENT ON COLUMN public.tenant_policy.llm_profile_id IS '生成模型配置';
COMMENT ON COLUMN public.tenant_policy.embedding_profile_id IS '向量模型配置';
COMMENT ON COLUMN public.tenant_policy.search_profile_id IS '搜索服务配置';
COMMENT ON COLUMN public.tenant_policy.search_enabled IS '是否启用外部搜索';
COMMENT ON COLUMN public.tenant_policy.rules IS '企业出站及使用规则';
COMMENT ON COLUMN public.tenant_policy.approved_by IS '全局审批账号';
COMMENT ON COLUMN public.tenant_policy.approved_at IS '批准时间';
COMMENT ON COLUMN public.tenant_policy.created_at IS '记录创建时间';
COMMENT ON COLUMN public.tenant_policy.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX tenant_policy_llm_profile_id_idx ON public.tenant_policy USING btree (llm_profile_id);
CREATE INDEX tenant_policy_embedding_profile_id_idx ON public.tenant_policy USING btree (embedding_profile_id);
CREATE INDEX tenant_policy_search_profile_id_idx ON public.tenant_policy USING btree (search_profile_id);
CREATE INDEX tenant_policy_approved_by_idx ON public.tenant_policy USING btree (approved_by);

ALTER TABLE public.tenant_policy ADD CONSTRAINT tenant_policy_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.tenant_policy ADD CONSTRAINT tenant_policy_llm_profile_id_fk FOREIGN KEY (llm_profile_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.tenant_policy ADD CONSTRAINT tenant_policy_embedding_profile_id_fk FOREIGN KEY (embedding_profile_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.tenant_policy ADD CONSTRAINT tenant_policy_search_profile_id_fk FOREIGN KEY (search_profile_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.tenant_policy ADD CONSTRAINT tenant_policy_approved_by_fk FOREIGN KEY (approved_by) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.31 表名：`policy_history`

**基本信息**

- 中文名称：企业策略历史。
- 所属业务域与服务：策略与运维；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存已生效策略的不可变历史快照；不能用当前策略代替历史追溯。
- 一条记录代表：企业一个已生效策略版本的快照；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | policy_history_pk、policy_history_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | policy_history_tenant_id_uk、policy_history_uk、policy_history_tenant_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `revision` | 策略或安全修订号 | `bigint` | 否 | 无数据库默认值；应用显式提供 | policy_history_uk、policy_history_revision_nonnegative | CHECK (revision >= 0) | 内部；最小权限，日志只允许白名单 |
| `snapshot` | 去除秘密的不可变配置或安全变更快照 | `jsonb` | 否 | 无数据库默认值；应用显式提供 | policy_history_snapshot_object_ck | CHECK (jsonb_typeof(snapshot) = 'object') | 内部；最小权限，日志只允许白名单 |
| `actor_id` | 操作账号，系统事件可空 | `uuid` | 否 | 无数据库默认值；应用显式提供 | policy_history_actor_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `approved_at` | 批准时间；NULL表示尚未批准 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `policy_history_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `policy_history_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `policy_history_snapshot_object_ck` | CHECK | snapshot | `CHECK (jsonb_typeof(snapshot) = 'object')` | 仅允许JSON对象，详细schema由应用校验 |
| `policy_history_uk` | UNIQUE | tenant_id, revision | `UNIQUE (tenant_id, revision)` | 防止同一业务身份重复 |
| `policy_history_revision_nonnegative` | CHECK | revision | `CHECK (revision >= 0)` | 拒绝非法值或不一致字段组合 |
| `policy_history_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `policy_history_actor_id_fk` | FOREIGN KEY | actor_id | 引用 `app_user(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `policy_history_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `policy_history_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `policy_history_uk` | B-tree（约束自动建立） | tenant_id, revision | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `policy_history_actor_id_idx` | B-tree | actor_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

actor_id引用全局app_user；snapshot只存规则及配置标识，不含密钥；已生效历史追加写。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。本表为追加写事实；仅按经确认保留策略执行受控批量归档/清理，不设置通用updated_at。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。
- `snapshot`结构示例：`{"revision": 1}`。示例为结构说明，不是默认值；DB仅校验object，应用按版本化Pydantic schema校验键、类型和必填项，禁止未知秘密字段。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.policy_history (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  revision bigint NOT NULL,
  snapshot jsonb NOT NULL,
  actor_id uuid NOT NULL,
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT policy_history_pk PRIMARY KEY (id),
  CONSTRAINT policy_history_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT policy_history_snapshot_object_ck CHECK (jsonb_typeof(snapshot) = 'object'),
  CONSTRAINT policy_history_uk UNIQUE (tenant_id, revision),
  CONSTRAINT policy_history_revision_nonnegative CHECK (revision >= 0)
);
COMMENT ON TABLE public.policy_history IS '企业策略历史；保存已生效策略的不可变历史快照；不能用当前策略代替历史追溯。';
COMMENT ON COLUMN public.policy_history.id IS '记录主键';
COMMENT ON COLUMN public.policy_history.tenant_id IS '所属企业';
COMMENT ON COLUMN public.policy_history.revision IS '策略或安全修订号';
COMMENT ON COLUMN public.policy_history.snapshot IS '去除秘密的不可变配置或安全变更快照';
COMMENT ON COLUMN public.policy_history.actor_id IS '操作账号，系统事件可空';
COMMENT ON COLUMN public.policy_history.approved_at IS '批准时间';
COMMENT ON COLUMN public.policy_history.created_at IS '记录创建时间';
CREATE INDEX policy_history_actor_id_idx ON public.policy_history USING btree (actor_id);

ALTER TABLE public.policy_history ADD CONSTRAINT policy_history_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.policy_history ADD CONSTRAINT policy_history_actor_id_fk FOREIGN KEY (actor_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.32 表名：`quota_bucket`

**基本信息**

- 中文名称：配额计数。
- 所属业务域与服务：策略与运维；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：按企业、范围和周期预留及结算配额，防止并发超额。
- 一条记录代表：一个额度范围及周期的计数桶；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | quota_bucket_pk、quota_bucket_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | quota_bucket_tenant_id_uk、quota_bucket_uk、quota_bucket_tenant_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `scope_key` | 额度范围与计量单位的规范化键 | `text` | 否 | 无数据库默认值；应用显式提供 | quota_bucket_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `period_start` | 额度周期起始时间点 | `timestamptz` | 否 | 无数据库默认值；应用显式提供 | quota_bucket_uk | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `limit_units` | 该周期额度上限，单位由scope_key定义 | `bigint` | 否 | 无数据库默认值；应用显式提供 | quota_bucket_limit_units_nonnegative、quota_bucket_budget_ck | CHECK (limit_units >= 0)；CHECK (reserved_units <= limit_units AND consumed_units <= limit_units - reserved_units) | 内部；最小权限，日志只允许白名单 |
| `reserved_units` | 已预留额度 | `bigint` | 否 | 无数据库默认值；应用显式提供 | quota_bucket_reserved_units_nonnegative、quota_bucket_budget_ck | CHECK (reserved_units >= 0)；CHECK (reserved_units <= limit_units AND consumed_units <= limit_units - reserved_units) | 内部；最小权限，日志只允许白名单 |
| `consumed_units` | 已消耗额度 | `bigint` | 否 | 无数据库默认值；应用显式提供 | quota_bucket_consumed_units_nonnegative、quota_bucket_budget_ck | CHECK (consumed_units >= 0)；CHECK (reserved_units <= limit_units AND consumed_units <= limit_units - reserved_units) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `quota_bucket_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `quota_bucket_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `quota_bucket_uk` | UNIQUE | tenant_id, scope_key, period_start | `UNIQUE (tenant_id, scope_key, period_start)` | 防止同一业务身份重复 |
| `quota_bucket_limit_units_nonnegative` | CHECK | limit_units | `CHECK (limit_units >= 0)` | 拒绝非法值或不一致字段组合 |
| `quota_bucket_reserved_units_nonnegative` | CHECK | reserved_units | `CHECK (reserved_units >= 0)` | 拒绝非法值或不一致字段组合 |
| `quota_bucket_consumed_units_nonnegative` | CHECK | consumed_units | `CHECK (consumed_units >= 0)` | 拒绝非法值或不一致字段组合 |
| `quota_bucket_budget_ck` | CHECK | limit_units, reserved_units, consumed_units | `CHECK (reserved_units <= limit_units AND consumed_units <= limit_units - reserved_units)` | 拒绝非法值或不一致字段组合 |
| `quota_bucket_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `quota_bucket_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `quota_bucket_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `quota_bucket_uk` | B-tree（约束自动建立） | tenant_id, scope_key, period_start | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |

**关联与生命周期**

limit_units/reserved_units/consumed_units均>=0；预留采用条件UPDATE，确保reserved+consumed不超过limit。周期和scope_key规范化。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.quota_bucket (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  scope_key text NOT NULL,
  period_start timestamptz NOT NULL,
  limit_units bigint NOT NULL,
  reserved_units bigint NOT NULL,
  consumed_units bigint NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT quota_bucket_pk PRIMARY KEY (id),
  CONSTRAINT quota_bucket_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT quota_bucket_uk UNIQUE (tenant_id, scope_key, period_start),
  CONSTRAINT quota_bucket_limit_units_nonnegative CHECK (limit_units >= 0),
  CONSTRAINT quota_bucket_reserved_units_nonnegative CHECK (reserved_units >= 0),
  CONSTRAINT quota_bucket_consumed_units_nonnegative CHECK (consumed_units >= 0),
  CONSTRAINT quota_bucket_budget_ck CHECK (reserved_units <= limit_units AND consumed_units <= limit_units - reserved_units)
);
COMMENT ON TABLE public.quota_bucket IS '配额计数；按企业、范围和周期预留及结算配额，防止并发超额。';
COMMENT ON COLUMN public.quota_bucket.id IS '记录主键';
COMMENT ON COLUMN public.quota_bucket.tenant_id IS '所属企业';
COMMENT ON COLUMN public.quota_bucket.scope_key IS '额度范围与计量单位的规范化键';
COMMENT ON COLUMN public.quota_bucket.period_start IS '额度周期起始时间点';
COMMENT ON COLUMN public.quota_bucket.limit_units IS '该周期额度上限，单位由scope_key定义';
COMMENT ON COLUMN public.quota_bucket.reserved_units IS '已预留额度';
COMMENT ON COLUMN public.quota_bucket.consumed_units IS '已消耗额度';
COMMENT ON COLUMN public.quota_bucket.created_at IS '记录创建时间';
COMMENT ON COLUMN public.quota_bucket.updated_at IS '最近修改时间，由应用维护';

ALTER TABLE public.quota_bucket ADD CONSTRAINT quota_bucket_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.33 表名：`usage_event`

**基本信息**

- 中文名称：模型用量明细。
- 所属业务域与服务：策略与运维；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存模型调用用量和可选费用明细，用于统计和对账；不存正文。
- 一条记录代表：一次实际模型调用的用量事实；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | usage_event_pk、usage_event_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | usage_event_tenant_id_uk、usage_event_uk、usage_event_tenant_id_fk、usage_event_member_id_fk、usage_event_message_id_fk、usage_event_job_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `operation_id` | 一次实际模型调用的稳定UUID | `uuid` | 否 | 无数据库默认值；应用显式提供 | usage_event_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `member_id` | 企业成员；NULL表示系统后台操作 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | usage_event_member_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `message_id` | 消息；NULL表示非问答调用或消息已按保留规则清理 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | usage_event_message_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `job_id` | 后台任务；NULL表示非任务调用 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | usage_event_job_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `provider_id` | 供应商模型配置 | `uuid` | 否 | 无数据库默认值；应用显式提供 | usage_event_provider_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `input_tokens` | 输入Token数 | `bigint` | 否 | 无数据库默认值；应用显式提供 | usage_event_input_tokens_nonnegative | CHECK (input_tokens >= 0) | 内部；最小权限，日志只允许白名单 |
| `output_tokens` | 输出Token数 | `bigint` | 否 | 无数据库默认值；应用显式提供 | usage_event_output_tokens_nonnegative | CHECK (output_tokens >= 0) | 内部；最小权限，日志只允许白名单 |
| `estimated` | 用量是否为估算 | `bool` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `price_version` | 计价版本；NULL表示未配置价格 | `text` | 是 | 无数据库默认值；应用显式提供或NULL | usage_event_cost_ck | CHECK ((cost IS NULL AND currency IS NULL AND price_version IS NULL) OR (cost IS NOT NULL AND cost >= 0 AND currency ~ '^[A-Z]{3}$' AND currency IS NOT NULL AND price_version IS NOT NULL)) | 内部；最小权限，日志只允许白名单 |
| `cost` | 货币主单位金额，最多6位小数；NULL表示无法据已批准价格计算费用 | `numeric(18,6)` | 是 | 无数据库默认值；应用显式提供或NULL | usage_event_cost_ck | CHECK ((cost IS NULL AND currency IS NULL AND price_version IS NULL) OR (cost IS NOT NULL AND cost >= 0 AND currency ~ '^[A-Z]{3}$' AND currency IS NOT NULL AND price_version IS NOT NULL)) | 内部；最小权限，日志只允许白名单 |
| `currency` | 三位大写币种代码，允许币种待业务确认；NULL表示无金额 | `text` | 是 | 无数据库默认值；应用显式提供或NULL | usage_event_cost_ck | CHECK ((cost IS NULL AND currency IS NULL AND price_version IS NULL) OR (cost IS NOT NULL AND cost >= 0 AND currency ~ '^[A-Z]{3}$' AND currency IS NOT NULL AND price_version IS NOT NULL)) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `usage_event_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `usage_event_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `usage_event_uk` | UNIQUE | tenant_id, operation_id | `UNIQUE (tenant_id, operation_id)` | 防止同一业务身份重复 |
| `usage_event_input_tokens_nonnegative` | CHECK | input_tokens | `CHECK (input_tokens >= 0)` | 拒绝非法值或不一致字段组合 |
| `usage_event_output_tokens_nonnegative` | CHECK | output_tokens | `CHECK (output_tokens >= 0)` | 拒绝非法值或不一致字段组合 |
| `usage_event_cost_ck` | CHECK | cost, currency, price_version | `CHECK ((cost IS NULL AND currency IS NULL AND price_version IS NULL) OR (cost IS NOT NULL AND cost >= 0 AND currency ~ '^[A-Z]{3}$' AND currency IS NOT NULL AND price_version IS NOT NULL))` | 拒绝非法值或不一致字段组合 |
| `usage_event_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `usage_event_member_id_fk` | FOREIGN KEY | tenant_id, member_id | 引用 `membership(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `usage_event_message_id_fk` | FOREIGN KEY | tenant_id, message_id | 引用 `message(tenant_id, id)`；DELETE SET NULL (message_id) / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `usage_event_job_id_fk` | FOREIGN KEY | tenant_id, job_id | 引用 `job(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `usage_event_provider_id_fk` | FOREIGN KEY | provider_id | 引用 `provider_profile(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `usage_event_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `usage_event_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `usage_event_uk` | B-tree（约束自动建立） | tenant_id, operation_id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `usage_event_lookup_idx` | B-tree | tenant_id, created_at, id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `usage_event_member_id_idx` | B-tree | tenant_id, member_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `usage_event_message_id_idx` | B-tree | tenant_id, message_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `usage_event_job_id_idx` | B-tree | tenant_id, job_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `usage_event_provider_id_idx` | B-tree | provider_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

member/message/job均同租户FK；provider_id全局FK。token计数非负；cost非负且与currency/price_version联动；无价格则cost为NULL，估算量须标记。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。本表为追加写事实；仅按经确认保留策略执行受控批量归档/清理，不设置通用updated_at。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.usage_event (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  operation_id uuid NOT NULL,
  member_id uuid,
  message_id uuid,
  job_id uuid,
  provider_id uuid NOT NULL,
  input_tokens bigint NOT NULL,
  output_tokens bigint NOT NULL,
  estimated bool NOT NULL,
  price_version text,
  cost numeric(18,6),
  currency text,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT usage_event_pk PRIMARY KEY (id),
  CONSTRAINT usage_event_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT usage_event_uk UNIQUE (tenant_id, operation_id),
  CONSTRAINT usage_event_input_tokens_nonnegative CHECK (input_tokens >= 0),
  CONSTRAINT usage_event_output_tokens_nonnegative CHECK (output_tokens >= 0),
  CONSTRAINT usage_event_cost_ck CHECK ((cost IS NULL AND currency IS NULL AND price_version IS NULL) OR (cost IS NOT NULL AND cost >= 0 AND currency ~ '^[A-Z]{3}$' AND currency IS NOT NULL AND price_version IS NOT NULL))
);
COMMENT ON TABLE public.usage_event IS '模型用量明细；保存模型调用用量和可选费用明细，用于统计和对账；不存正文。';
COMMENT ON COLUMN public.usage_event.id IS '记录主键';
COMMENT ON COLUMN public.usage_event.tenant_id IS '所属企业';
COMMENT ON COLUMN public.usage_event.operation_id IS '一次实际模型调用的稳定UUID';
COMMENT ON COLUMN public.usage_event.member_id IS '企业成员';
COMMENT ON COLUMN public.usage_event.message_id IS '消息';
COMMENT ON COLUMN public.usage_event.job_id IS '后台任务';
COMMENT ON COLUMN public.usage_event.provider_id IS '供应商模型配置';
COMMENT ON COLUMN public.usage_event.input_tokens IS '输入Token数';
COMMENT ON COLUMN public.usage_event.output_tokens IS '输出Token数';
COMMENT ON COLUMN public.usage_event.estimated IS '用量是否为估算';
COMMENT ON COLUMN public.usage_event.price_version IS '计价版本';
COMMENT ON COLUMN public.usage_event.cost IS '货币主单位金额，最多6位小数';
COMMENT ON COLUMN public.usage_event.currency IS '三位大写币种代码，允许币种待业务确认';
COMMENT ON COLUMN public.usage_event.created_at IS '记录创建时间';
CREATE INDEX usage_event_lookup_idx ON public.usage_event USING btree (tenant_id, created_at, id);
CREATE INDEX usage_event_member_id_idx ON public.usage_event USING btree (tenant_id, member_id);
CREATE INDEX usage_event_message_id_idx ON public.usage_event USING btree (tenant_id, message_id);
CREATE INDEX usage_event_job_id_idx ON public.usage_event USING btree (tenant_id, job_id);
CREATE INDEX usage_event_provider_id_idx ON public.usage_event USING btree (provider_id);

ALTER TABLE public.usage_event ADD CONSTRAINT usage_event_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.usage_event ADD CONSTRAINT usage_event_member_id_fk FOREIGN KEY (tenant_id, member_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.usage_event ADD CONSTRAINT usage_event_message_id_fk FOREIGN KEY (tenant_id, message_id) REFERENCES public.message (tenant_id, id) ON DELETE SET NULL (message_id) ON UPDATE RESTRICT;
ALTER TABLE public.usage_event ADD CONSTRAINT usage_event_job_id_fk FOREIGN KEY (tenant_id, job_id) REFERENCES public.job (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.usage_event ADD CONSTRAINT usage_event_provider_id_fk FOREIGN KEY (provider_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.34 表名：`audit_event`

**基本信息**

- 中文名称：企业业务审计。
- 所属业务域与服务：策略与运维；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存企业关键操作的最小审计证据；不是业务正文日志。
- 一条记录代表：一次企业业务审计事件；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | audit_event_pk、audit_event_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | audit_event_tenant_id_uk、audit_event_tenant_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `actor_id` | 操作账号，系统事件可空；NULL表示系统操作或无法关联账号 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | audit_event_actor_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `action` | 审计动作码 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `target_type` | 审计目标类型 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `target_id` | 逻辑目标UUID，不是多态实体外键；NULL表示不针对单个资源 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `result` | 操作结果码 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `request_id` | 请求或后台关联UUID | `uuid` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `details` | 白名单审计元数据 | `jsonb` | 否 | 无数据库默认值；应用显式提供 | audit_event_details_object_ck | CHECK (jsonb_typeof(details) = 'object') | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `audit_event_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `audit_event_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `audit_event_details_object_ck` | CHECK | details | `CHECK (jsonb_typeof(details) = 'object')` | 仅允许JSON对象，详细schema由应用校验 |
| `audit_event_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `audit_event_actor_id_fk` | FOREIGN KEY | actor_id | 引用 `app_user(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `audit_event_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `audit_event_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `audit_event_lookup_idx` | B-tree | tenant_id, created_at, id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `audit_event_actor_id_idx` | B-tree | actor_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

actor_id可空，引用全局app_user表示账号；target_id是多类型逻辑标识，不冒充实体FK。只允许追加写，默认保留180天。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。本表为追加写事实；仅按经确认保留策略执行受控批量归档/清理，不设置通用updated_at。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。
- `details`结构示例：`{"reason_code": "POLICY_DENIED"}`。示例为结构说明，不是默认值；DB仅校验object，应用按版本化Pydantic schema校验键、类型和必填项，禁止未知秘密字段。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.audit_event (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  actor_id uuid,
  action text NOT NULL,
  target_type text NOT NULL,
  target_id uuid,
  result text NOT NULL,
  request_id uuid NOT NULL,
  details jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT audit_event_pk PRIMARY KEY (id),
  CONSTRAINT audit_event_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT audit_event_details_object_ck CHECK (jsonb_typeof(details) = 'object')
);
COMMENT ON TABLE public.audit_event IS '企业业务审计；保存企业关键操作的最小审计证据；不是业务正文日志。';
COMMENT ON COLUMN public.audit_event.id IS '记录主键';
COMMENT ON COLUMN public.audit_event.tenant_id IS '所属企业';
COMMENT ON COLUMN public.audit_event.actor_id IS '操作账号，系统事件可空';
COMMENT ON COLUMN public.audit_event.action IS '审计动作码';
COMMENT ON COLUMN public.audit_event.target_type IS '审计目标类型';
COMMENT ON COLUMN public.audit_event.target_id IS '逻辑目标UUID，不是多态实体外键';
COMMENT ON COLUMN public.audit_event.result IS '操作结果码';
COMMENT ON COLUMN public.audit_event.request_id IS '请求或后台关联UUID';
COMMENT ON COLUMN public.audit_event.details IS '白名单审计元数据';
COMMENT ON COLUMN public.audit_event.created_at IS '记录创建时间';
CREATE INDEX audit_event_lookup_idx ON public.audit_event USING btree (tenant_id, created_at, id);
CREATE INDEX audit_event_actor_id_idx ON public.audit_event USING btree (actor_id);

ALTER TABLE public.audit_event ADD CONSTRAINT audit_event_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.audit_event ADD CONSTRAINT audit_event_actor_id_fk FOREIGN KEY (actor_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

