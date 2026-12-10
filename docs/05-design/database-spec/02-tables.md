# 第7章详细表设计：文档与任务

[返回说明书](../DATABASE_DESIGN.md)。字段、约束、索引与候选SQL由同一模型生成。全部属于待评审候选设计；只有4张身份表有现有迁移。SQL分块按表归属展示，完整执行顺序见[schema-review.sql](schema-review.sql)，不得按本页块顺序逐段执行。

## 7.12 表名：`upload_receipt`

**基本信息**

- 中文名称：文件上传凭证。
- 所属业务域与服务：文档与任务；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：跟踪对象存储上传与版本绑定；解决对象成功而数据库提交失败产生的孤儿对象。
- 一条记录代表：一次对象上传及其版本绑定；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API写入；Worker仅执行所属任务的内容/任务更新；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | upload_receipt_pk、upload_receipt_tenant_id_uk、upload_receipt_bound_version_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | upload_receipt_tenant_id_uk、upload_receipt_tenant_id_fk、upload_receipt_owner_member_id_fk、upload_receipt_bound_version_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `owner_member_id` | 拥有者企业成员 | `uuid` | 否 | 无数据库默认值；应用显式提供 | upload_receipt_owner_member_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `object_key` | 私有对象存储键，不含原文件名 | `text` | 否 | 无数据库默认值；应用显式提供 | upload_receipt_uk | 数据库类型范围；API额外校验长度与业务格式 | 敏感；租户授权、传输保护及受控存储 |
| `sha256` | 原文件SHA-256摘要，32字节 | `bytea` | 否 | 无数据库默认值；应用显式提供 | upload_receipt_sha256_length_ck | CHECK (octet_length(sha256) = 32) | 内部；最小权限，日志只允许白名单 |
| `size_bytes` | 文件字节数 | `bigint` | 否 | 无数据库默认值；应用显式提供 | upload_receipt_size_ck | CHECK (size_bytes BETWEEN 0 AND 50000000) | 内部；最小权限，日志只允许白名单 |
| `media_type` | 服务端验证的媒体类型 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `state` | 处理或生命周期状态 | `text` | 否 | 无数据库默认值；应用显式提供 | upload_receipt_state_ck、upload_receipt_binding_ck | CHECK (state IN ('TEMP', 'BOUND', 'DELETED'))；CHECK ((state = 'BOUND' AND bound_version_id IS NOT NULL) OR (state <> 'BOUND' AND bound_version_id IS NULL)) | 内部；最小权限，日志只允许白名单 |
| `bound_version_id` | 绑定的文档版本；NULL表示尚未绑定或已经解除绑定 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | upload_receipt_binding_ck、upload_receipt_bound_version_fk | CHECK ((state = 'BOUND' AND bound_version_id IS NOT NULL) OR (state <> 'BOUND' AND bound_version_id IS NULL)) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `upload_receipt_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `upload_receipt_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `upload_receipt_uk` | UNIQUE | object_key | `UNIQUE (object_key)` | 防止同一业务身份重复 |
| `upload_receipt_state_ck` | CHECK | state | `CHECK (state IN ('TEMP', 'BOUND', 'DELETED'))` | 拒绝非法值或不一致字段组合 |
| `upload_receipt_size_ck` | CHECK | size_bytes | `CHECK (size_bytes BETWEEN 0 AND 50000000)` | 拒绝非法值或不一致字段组合 |
| `upload_receipt_sha256_length_ck` | CHECK | sha256 | `CHECK (octet_length(sha256) = 32)` | 拒绝非法值或不一致字段组合 |
| `upload_receipt_binding_ck` | CHECK | state, bound_version_id | `CHECK ((state = 'BOUND' AND bound_version_id IS NOT NULL) OR (state <> 'BOUND' AND bound_version_id IS NULL))` | 拒绝非法值或不一致字段组合 |
| `upload_receipt_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `upload_receipt_owner_member_id_fk` | FOREIGN KEY | tenant_id, owner_member_id | 引用 `membership(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `upload_receipt_bound_version_fk` | FOREIGN KEY | tenant_id, bound_version_id, id | 引用 `document_version(tenant_id, id, receipt_id)`；DELETE RESTRICT / UPDATE RESTRICT；延迟到事务结束检查 | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `upload_receipt_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `upload_receipt_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `upload_receipt_uk` | B-tree（约束自动建立） | object_key | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `upload_receipt_lookup_idx` | B-tree部分索引 | created_at；WHERE state = 'TEMP' | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `upload_receipt_owner_member_id_idx` | B-tree | tenant_id, owner_member_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `upload_receipt_bound_version_idx` | B-tree | tenant_id, bound_version_id, id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

owner_member_id同租户FK；bound_version_id同租户FK，可延迟约束。TEMP超过24小时且未绑定才回收，不能仅按对象年龄删除。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.upload_receipt (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  owner_member_id uuid NOT NULL,
  object_key text NOT NULL,
  sha256 bytea NOT NULL,
  size_bytes bigint NOT NULL,
  media_type text NOT NULL,
  state text NOT NULL,
  bound_version_id uuid,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT upload_receipt_pk PRIMARY KEY (id),
  CONSTRAINT upload_receipt_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT upload_receipt_uk UNIQUE (object_key),
  CONSTRAINT upload_receipt_state_ck CHECK (state IN ('TEMP', 'BOUND', 'DELETED')),
  CONSTRAINT upload_receipt_size_ck CHECK (size_bytes BETWEEN 0 AND 50000000),
  CONSTRAINT upload_receipt_sha256_length_ck CHECK (octet_length(sha256) = 32),
  CONSTRAINT upload_receipt_binding_ck CHECK ((state = 'BOUND' AND bound_version_id IS NOT NULL) OR (state <> 'BOUND' AND bound_version_id IS NULL))
);
COMMENT ON TABLE public.upload_receipt IS '文件上传凭证；跟踪对象存储上传与版本绑定；解决对象成功而数据库提交失败产生的孤儿对象。';
COMMENT ON COLUMN public.upload_receipt.id IS '记录主键';
COMMENT ON COLUMN public.upload_receipt.tenant_id IS '所属企业';
COMMENT ON COLUMN public.upload_receipt.owner_member_id IS '拥有者企业成员';
COMMENT ON COLUMN public.upload_receipt.object_key IS '私有对象存储键，不含原文件名';
COMMENT ON COLUMN public.upload_receipt.sha256 IS '原文件SHA-256摘要，32字节';
COMMENT ON COLUMN public.upload_receipt.size_bytes IS '文件字节数';
COMMENT ON COLUMN public.upload_receipt.media_type IS '服务端验证的媒体类型';
COMMENT ON COLUMN public.upload_receipt.state IS '处理或生命周期状态';
COMMENT ON COLUMN public.upload_receipt.bound_version_id IS '绑定的文档版本';
COMMENT ON COLUMN public.upload_receipt.created_at IS '记录创建时间';
COMMENT ON COLUMN public.upload_receipt.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX upload_receipt_lookup_idx ON public.upload_receipt USING btree (created_at) WHERE state = 'TEMP';
CREATE INDEX upload_receipt_owner_member_id_idx ON public.upload_receipt USING btree (tenant_id, owner_member_id);
CREATE INDEX upload_receipt_bound_version_idx ON public.upload_receipt USING btree (tenant_id, bound_version_id, id);

ALTER TABLE public.upload_receipt ADD CONSTRAINT upload_receipt_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.upload_receipt ADD CONSTRAINT upload_receipt_owner_member_id_fk FOREIGN KEY (tenant_id, owner_member_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.upload_receipt ADD CONSTRAINT upload_receipt_bound_version_fk FOREIGN KEY (tenant_id, bound_version_id, id) REFERENCES public.document_version (tenant_id, id, receipt_id) ON DELETE RESTRICT ON UPDATE RESTRICT DEFERRABLE INITIALLY DEFERRED;
```

## 7.13 表名：`document`

**基本信息**

- 中文名称：文档。
- 所属业务域与服务：文档与任务；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存文档长期身份和生效版本指针；不是原始文件二进制存储。
- 一条记录代表：知识库中一份文档的长期身份；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API写入；Worker仅执行所属任务的内容/任务更新；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | document_pk、document_tenant_id_uk、document_effective_version_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | document_tenant_id_uk、document_tenant_id_fk、document_kb_id_fk、document_effective_version_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `kb_id` | 知识库 | `uuid` | 否 | 无数据库默认值；应用显式提供 | document_kb_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `name` | 显示名称；NULL表示未产生该项数据，须按状态校验 | `text` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `sha256` | 原文件SHA-256摘要，32字节 | `bytea` | 否 | 无数据库默认值；应用显式提供 | document_sha256_length_ck | CHECK (octet_length(sha256) = 32) | 内部；最小权限，日志只允许白名单 |
| `lifecycle` | 文档生命周期状态 | `text` | 否 | 无数据库默认值；应用显式提供 | document_lifecycle_ck | CHECK (lifecycle IN ('ACTIVE', 'DELETING', 'CLEANUP_FAILED', 'DELETED')) | 内部；最小权限，日志只允许白名单 |
| `effective_version_id` | 当前生效版本；NULL表示尚无已发布版本 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | document_effective_version_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `deleted_at` | 删除时间，NULL表示未提交删除 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `document_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `document_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `document_lifecycle_ck` | CHECK | lifecycle | `CHECK (lifecycle IN ('ACTIVE', 'DELETING', 'CLEANUP_FAILED', 'DELETED'))` | 拒绝非法值或不一致字段组合 |
| `document_sha256_length_ck` | CHECK | sha256 | `CHECK (octet_length(sha256) = 32)` | 拒绝非法值或不一致字段组合 |
| `document_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `document_kb_id_fk` | FOREIGN KEY | tenant_id, kb_id | 引用 `knowledge_base(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `document_effective_version_fk` | FOREIGN KEY | tenant_id, id, effective_version_id | 引用 `document_version(tenant_id, document_id, id)`；DELETE RESTRICT / UPDATE RESTRICT；延迟到事务结束检查 | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `document_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `document_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `document_active_hash_uk` | B-tree部分索引 | tenant_id, kb_id, sha256；WHERE lifecycle = 'ACTIVE' | 是 | 同库活动文档去重 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `document_lookup_idx` | B-tree | tenant_id, kb_id, lifecycle, created_at, id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `document_effective_version_idx` | B-tree | tenant_id, id, effective_version_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

effective_version_id必须属于本document：使用(tenant_id,id,effective_version_id)延迟外键。删除后保留最小墓碑、清空名称等内容元数据。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.document (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  kb_id uuid NOT NULL,
  name text,
  sha256 bytea NOT NULL,
  lifecycle text NOT NULL,
  effective_version_id uuid,
  deleted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT document_pk PRIMARY KEY (id),
  CONSTRAINT document_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT document_lifecycle_ck CHECK (lifecycle IN ('ACTIVE', 'DELETING', 'CLEANUP_FAILED', 'DELETED')),
  CONSTRAINT document_sha256_length_ck CHECK (octet_length(sha256) = 32)
);
COMMENT ON TABLE public.document IS '文档；保存文档长期身份和生效版本指针；不是原始文件二进制存储。';
COMMENT ON COLUMN public.document.id IS '记录主键';
COMMENT ON COLUMN public.document.tenant_id IS '所属企业';
COMMENT ON COLUMN public.document.kb_id IS '知识库';
COMMENT ON COLUMN public.document.name IS '显示名称';
COMMENT ON COLUMN public.document.sha256 IS '原文件SHA-256摘要，32字节';
COMMENT ON COLUMN public.document.lifecycle IS '文档生命周期状态';
COMMENT ON COLUMN public.document.effective_version_id IS '当前生效版本';
COMMENT ON COLUMN public.document.deleted_at IS '删除时间，NULL表示未提交删除';
COMMENT ON COLUMN public.document.created_at IS '记录创建时间';
COMMENT ON COLUMN public.document.updated_at IS '最近修改时间，由应用维护';
CREATE UNIQUE INDEX document_active_hash_uk ON public.document USING btree (tenant_id, kb_id, sha256) WHERE lifecycle = 'ACTIVE';
CREATE INDEX document_lookup_idx ON public.document USING btree (tenant_id, kb_id, lifecycle, created_at, id);
CREATE INDEX document_effective_version_idx ON public.document USING btree (tenant_id, id, effective_version_id);

ALTER TABLE public.document ADD CONSTRAINT document_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.document ADD CONSTRAINT document_kb_id_fk FOREIGN KEY (tenant_id, kb_id) REFERENCES public.knowledge_base (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.document ADD CONSTRAINT document_effective_version_fk FOREIGN KEY (tenant_id, id, effective_version_id) REFERENCES public.document_version (tenant_id, document_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT DEFERRABLE INITIALLY DEFERRED;
```

## 7.14 表名：`document_version`

**基本信息**

- 中文名称：文档版本。
- 所属业务域与服务：文档与任务；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存一次不可变内容版本及处理结果；处理完成且被切换为有效版本后才可检索。
- 一条记录代表：文档的一次内容版本；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API写入；Worker仅执行所属任务的内容/任务更新；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | document_version_pk、document_version_tenant_id_uk、document_version_owner_uk、document_version_receipt_pair_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | document_version_tenant_id_uk、document_version_uk、document_version_owner_uk、document_version_receipt_pair_uk、document_version_tenant_id_fk、document_version_document_id_fk、document_version_receipt_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `document_id` | 文档 | `uuid` | 否 | 无数据库默认值；应用显式提供 | document_version_uk、document_version_owner_uk、document_version_document_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `version_no` | 从1开始的文档版本号 | `int` | 否 | 无数据库默认值；应用显式提供 | document_version_uk、document_version_version_no_positive | CHECK (version_no > 0) | 内部；最小权限，日志只允许白名单 |
| `receipt_id` | 原始文件上传凭证；NULL表示原始文件已清理或尚未绑定 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | document_version_receipt_pair_uk、document_version_receipt_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `process_state` | 入库处理状态 | `text` | 否 | 无数据库默认值；应用显式提供 | document_version_process_state_ck | CHECK (process_state IN ('PENDING', 'PROCESSING', 'READY', 'FAILED')) | 内部；最小权限，日志只允许白名单 |
| `model_profile_id` | 向量模型配置；NULL表示尚未选定向量模型 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | document_version_model_profile_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `extraction_status` | 文本提取完整性 | `text` | 否 | 无数据库默认值；应用显式提供 | document_version_extraction_status_ck | CHECK (extraction_status IN ('FULL', 'PARTIAL', 'NONE', 'UNKNOWN')) | 内部；最小权限，日志只允许白名单 |
| `content_digest` | 解析内容摘要，NULL表示尚未产生 | `bytea` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `document_version_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `document_version_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `document_version_uk` | UNIQUE | tenant_id, document_id, version_no | `UNIQUE (tenant_id, document_id, version_no)` | 防止同一业务身份重复 |
| `document_version_owner_uk` | UNIQUE | tenant_id, document_id, id | `UNIQUE (tenant_id, document_id, id)` | 防止同一业务身份重复 |
| `document_version_receipt_pair_uk` | UNIQUE | tenant_id, id, receipt_id | `UNIQUE (tenant_id, id, receipt_id)` | 防止同一业务身份重复 |
| `document_version_process_state_ck` | CHECK | process_state | `CHECK (process_state IN ('PENDING', 'PROCESSING', 'READY', 'FAILED'))` | 拒绝非法值或不一致字段组合 |
| `document_version_extraction_status_ck` | CHECK | extraction_status | `CHECK (extraction_status IN ('FULL', 'PARTIAL', 'NONE', 'UNKNOWN'))` | 拒绝非法值或不一致字段组合 |
| `document_version_version_no_positive` | CHECK | version_no | `CHECK (version_no > 0)` | 拒绝非法值或不一致字段组合 |
| `document_version_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `document_version_document_id_fk` | FOREIGN KEY | tenant_id, document_id | 引用 `document(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `document_version_receipt_id_fk` | FOREIGN KEY | tenant_id, receipt_id | 引用 `upload_receipt(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `document_version_model_profile_id_fk` | FOREIGN KEY | model_profile_id | 引用 `provider_profile(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `document_version_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `document_version_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `document_version_uk` | B-tree（约束自动建立） | tenant_id, document_id, version_no | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `document_version_owner_uk` | B-tree（约束自动建立） | tenant_id, document_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `document_version_receipt_pair_uk` | B-tree（约束自动建立） | tenant_id, id, receipt_id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `document_version_receipt_id_idx` | B-tree | tenant_id, receipt_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `document_version_model_profile_id_idx` | B-tree | model_profile_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

document_id、receipt_id同租户FK；model_profile_id引用全局provider_profile。发布前完整校验；已被历史依赖引用的版本保留墓碑。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.document_version (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  document_id uuid NOT NULL,
  version_no int NOT NULL,
  receipt_id uuid,
  process_state text NOT NULL,
  model_profile_id uuid,
  extraction_status text NOT NULL,
  content_digest bytea,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT document_version_pk PRIMARY KEY (id),
  CONSTRAINT document_version_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT document_version_uk UNIQUE (tenant_id, document_id, version_no),
  CONSTRAINT document_version_owner_uk UNIQUE (tenant_id, document_id, id),
  CONSTRAINT document_version_receipt_pair_uk UNIQUE (tenant_id, id, receipt_id),
  CONSTRAINT document_version_process_state_ck CHECK (process_state IN ('PENDING', 'PROCESSING', 'READY', 'FAILED')),
  CONSTRAINT document_version_extraction_status_ck CHECK (extraction_status IN ('FULL', 'PARTIAL', 'NONE', 'UNKNOWN')),
  CONSTRAINT document_version_version_no_positive CHECK (version_no > 0)
);
COMMENT ON TABLE public.document_version IS '文档版本；保存一次不可变内容版本及处理结果；处理完成且被切换为有效版本后才可检索。';
COMMENT ON COLUMN public.document_version.id IS '记录主键';
COMMENT ON COLUMN public.document_version.tenant_id IS '所属企业';
COMMENT ON COLUMN public.document_version.document_id IS '文档';
COMMENT ON COLUMN public.document_version.version_no IS '从1开始的文档版本号';
COMMENT ON COLUMN public.document_version.receipt_id IS '原始文件上传凭证';
COMMENT ON COLUMN public.document_version.process_state IS '入库处理状态';
COMMENT ON COLUMN public.document_version.model_profile_id IS '向量模型配置';
COMMENT ON COLUMN public.document_version.extraction_status IS '文本提取完整性';
COMMENT ON COLUMN public.document_version.content_digest IS '解析内容摘要，NULL表示尚未产生';
COMMENT ON COLUMN public.document_version.created_at IS '记录创建时间';
COMMENT ON COLUMN public.document_version.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX document_version_receipt_id_idx ON public.document_version USING btree (tenant_id, receipt_id);
CREATE INDEX document_version_model_profile_id_idx ON public.document_version USING btree (model_profile_id);

ALTER TABLE public.document_version ADD CONSTRAINT document_version_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.document_version ADD CONSTRAINT document_version_document_id_fk FOREIGN KEY (tenant_id, document_id) REFERENCES public.document (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.document_version ADD CONSTRAINT document_version_receipt_id_fk FOREIGN KEY (tenant_id, receipt_id) REFERENCES public.upload_receipt (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.document_version ADD CONSTRAINT document_version_model_profile_id_fk FOREIGN KEY (model_profile_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.15 表名：`chunk`

**基本信息**

- 中文名称：文本片段。
- 所属业务域与服务：文档与任务；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存文档切片正文和可定位出处；只对当前有效版本开放检索。
- 一条记录代表：版本中的一个有序文本片段；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API写入；Worker仅执行所属任务的内容/任务更新；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | chunk_pk、chunk_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | chunk_tenant_id_uk、chunk_uk、chunk_tenant_id_fk、chunk_version_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `version_id` | 文档版本 | `uuid` | 否 | 无数据库默认值；应用显式提供 | chunk_uk、chunk_version_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `ordinal` | 从0开始的片段顺序 | `int` | 否 | 无数据库默认值；应用显式提供 | chunk_uk、chunk_ordinal_nonnegative | CHECK (ordinal >= 0) | 内部；最小权限，日志只允许白名单 |
| `text_content` | 文本片段正文 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 敏感；租户授权、传输保护及受控存储 |
| `locator` | 可核验的文档位置 | `jsonb` | 否 | 无数据库默认值；应用显式提供 | chunk_locator_object_ck | CHECK (jsonb_typeof(locator) = 'object') | 内部；最小权限，日志只允许白名单 |
| `token_count` | 指定分词器计算的Token数量 | `int` | 否 | 无数据库默认值；应用显式提供 | chunk_token_count_nonnegative | CHECK (token_count >= 0) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `chunk_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `chunk_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `chunk_locator_object_ck` | CHECK | locator | `CHECK (jsonb_typeof(locator) = 'object')` | 仅允许JSON对象，详细schema由应用校验 |
| `chunk_uk` | UNIQUE | tenant_id, version_id, ordinal | `UNIQUE (tenant_id, version_id, ordinal)` | 防止同一业务身份重复 |
| `chunk_ordinal_nonnegative` | CHECK | ordinal | `CHECK (ordinal >= 0)` | 拒绝非法值或不一致字段组合 |
| `chunk_token_count_nonnegative` | CHECK | token_count | `CHECK (token_count >= 0)` | 拒绝非法值或不一致字段组合 |
| `chunk_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `chunk_version_id_fk` | FOREIGN KEY | tenant_id, version_id | 引用 `document_version(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `chunk_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `chunk_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `chunk_uk` | B-tree（约束自动建立） | tenant_id, version_id, ordinal | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |

**关联与生命周期**

version_id同租户FK；locator必须保留真实页码/标题/sheet范围，不能虚构DOCX页码。版本内容清理时显式删除片段。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。
- `locator`结构示例：`{"page": 1}`。示例为结构说明，不是默认值；DB仅校验object，应用按版本化Pydantic schema校验键、类型和必填项，禁止未知秘密字段。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.chunk (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  version_id uuid NOT NULL,
  ordinal int NOT NULL,
  text_content text NOT NULL,
  locator jsonb NOT NULL,
  token_count int NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT chunk_pk PRIMARY KEY (id),
  CONSTRAINT chunk_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT chunk_locator_object_ck CHECK (jsonb_typeof(locator) = 'object'),
  CONSTRAINT chunk_uk UNIQUE (tenant_id, version_id, ordinal),
  CONSTRAINT chunk_ordinal_nonnegative CHECK (ordinal >= 0),
  CONSTRAINT chunk_token_count_nonnegative CHECK (token_count >= 0)
);
COMMENT ON TABLE public.chunk IS '文本片段；保存文档切片正文和可定位出处；只对当前有效版本开放检索。';
COMMENT ON COLUMN public.chunk.id IS '记录主键';
COMMENT ON COLUMN public.chunk.tenant_id IS '所属企业';
COMMENT ON COLUMN public.chunk.version_id IS '文档版本';
COMMENT ON COLUMN public.chunk.ordinal IS '从0开始的片段顺序';
COMMENT ON COLUMN public.chunk.text_content IS '文本片段正文';
COMMENT ON COLUMN public.chunk.locator IS '可核验的文档位置';
COMMENT ON COLUMN public.chunk.token_count IS '指定分词器计算的Token数量';
COMMENT ON COLUMN public.chunk.created_at IS '记录创建时间';
COMMENT ON COLUMN public.chunk.updated_at IS '最近修改时间，由应用维护';

ALTER TABLE public.chunk ADD CONSTRAINT chunk_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.chunk ADD CONSTRAINT chunk_version_id_fk FOREIGN KEY (tenant_id, version_id) REFERENCES public.document_version (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.16 表名：`embedding`

**基本信息**

- 中文名称：片段向量。
- 所属业务域与服务：文档与任务；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存片段在指定模型下的向量；模型、维度及索引策略必须一致。
- 一条记录代表：一个片段在一个模型配置下的向量；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API写入；Worker仅执行所属任务的内容/任务更新；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | embedding_pk、embedding_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | embedding_tenant_id_uk、embedding_uk、embedding_tenant_id_fk、embedding_chunk_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `chunk_id` | 文本片段 | `uuid` | 否 | 无数据库默认值；应用显式提供 | embedding_uk、embedding_chunk_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `profile_id` | 向量模型配置 | `uuid` | 否 | 无数据库默认值；应用显式提供 | embedding_uk、embedding_profile_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `vector` | 片段语义向量 | `vector` | 否 | 无数据库默认值；应用显式提供 | embedding_dimension_ck | CHECK (vector_dims(vector) = dimension) | 敏感；租户授权、传输保护及受控存储 |
| `digest` | 内容或向量产物SHA-256摘要 | `bytea` | 否 | 无数据库默认值；应用显式提供 | embedding_digest_length_ck | CHECK (octet_length(digest) = 32) | 内部；最小权限，日志只允许白名单 |
| `dimension` | 向量维度，正整数 | `int` | 否 | 无数据库默认值；应用显式提供 | embedding_dimension_positive、embedding_dimension_ck | CHECK (dimension > 0)；CHECK (vector_dims(vector) = dimension) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `embedding_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `embedding_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `embedding_uk` | UNIQUE | tenant_id, chunk_id, profile_id | `UNIQUE (tenant_id, chunk_id, profile_id)` | 防止同一业务身份重复 |
| `embedding_dimension_positive` | CHECK | dimension | `CHECK (dimension > 0)` | 拒绝非法值或不一致字段组合 |
| `embedding_digest_length_ck` | CHECK | digest | `CHECK (octet_length(digest) = 32)` | 拒绝非法值或不一致字段组合 |
| `embedding_dimension_ck` | CHECK | vector, dimension | `CHECK (vector_dims(vector) = dimension)` | 拒绝非法值或不一致字段组合 |
| `embedding_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `embedding_chunk_id_fk` | FOREIGN KEY | tenant_id, chunk_id | 引用 `chunk(tenant_id, id)`；DELETE CASCADE / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `embedding_profile_id_fk` | FOREIGN KEY | profile_id | 引用 `provider_profile(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `embedding_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `embedding_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `embedding_uk` | B-tree（约束自动建立） | tenant_id, chunk_id, profile_id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `embedding_profile_id_idx` | B-tree | profile_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

chunk_id同租户FK，profile_id全局FK；删除chunk可级联删除embedding。vector(D)是设计占位，迁移前锁定实际D；不同D拆物理表可能增加物理表数量。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.embedding (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  chunk_id uuid NOT NULL,
  profile_id uuid NOT NULL,
  vector vector NOT NULL,
  digest bytea NOT NULL,
  dimension int NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT embedding_pk PRIMARY KEY (id),
  CONSTRAINT embedding_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT embedding_uk UNIQUE (tenant_id, chunk_id, profile_id),
  CONSTRAINT embedding_dimension_positive CHECK (dimension > 0),
  CONSTRAINT embedding_digest_length_ck CHECK (octet_length(digest) = 32),
  CONSTRAINT embedding_dimension_ck CHECK (vector_dims(vector) = dimension)
);
COMMENT ON TABLE public.embedding IS '片段向量；保存片段在指定模型下的向量；模型、维度及索引策略必须一致。';
COMMENT ON COLUMN public.embedding.id IS '记录主键';
COMMENT ON COLUMN public.embedding.tenant_id IS '所属企业';
COMMENT ON COLUMN public.embedding.chunk_id IS '文本片段';
COMMENT ON COLUMN public.embedding.profile_id IS '向量模型配置';
COMMENT ON COLUMN public.embedding.vector IS '片段语义向量';
COMMENT ON COLUMN public.embedding.digest IS '内容或向量产物SHA-256摘要';
COMMENT ON COLUMN public.embedding.dimension IS '向量维度，正整数';
COMMENT ON COLUMN public.embedding.created_at IS '记录创建时间';
COMMENT ON COLUMN public.embedding.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX embedding_profile_id_idx ON public.embedding USING btree (profile_id);

ALTER TABLE public.embedding ADD CONSTRAINT embedding_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.embedding ADD CONSTRAINT embedding_chunk_id_fk FOREIGN KEY (tenant_id, chunk_id) REFERENCES public.chunk (tenant_id, id) ON DELETE CASCADE ON UPDATE RESTRICT;
ALTER TABLE public.embedding ADD CONSTRAINT embedding_profile_id_fk FOREIGN KEY (profile_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.17 表名：`job`

**基本信息**

- 中文名称：后台任务。
- 所属业务域与服务：文档与任务；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：作为后台处理事实源，记录入库和删除任务状态；Redis不是唯一任务事实源。
- 一条记录代表：一个稳定业务键的一轮后台任务；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API写入；Worker仅执行所属任务的内容/任务更新；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | job_pk、job_tenant_id_uk、job_current_attempt_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | job_tenant_id_uk、job_tenant_id_fk、job_document_id_fk、job_kb_id_fk、job_version_owner_fk、job_current_attempt_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `resource_type` | 资源类型 | `text` | 否 | 无数据库默认值；应用显式提供 | job_resource_type_ck、job_target_ck | CHECK (resource_type IN ('DOCUMENT', 'KNOWLEDGE_BASE'))；CHECK ((kind = 'INGEST' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NOT NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_DOCUMENT' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_KB' AND resource_type = 'KNOWLEDGE_BASE' AND kb_id IS NOT NULL AND document_id IS NULL AND version_id IS NULL AND resource_id = kb_id)) | 内部；最小权限，日志只允许白名单 |
| `resource_id` | 统一资源标识，非多态实体外键 | `uuid` | 否 | 无数据库默认值；应用显式提供 | job_target_ck | CHECK ((kind = 'INGEST' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NOT NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_DOCUMENT' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_KB' AND resource_type = 'KNOWLEDGE_BASE' AND kb_id IS NOT NULL AND document_id IS NULL AND version_id IS NULL AND resource_id = kb_id)) | 内部；最小权限，日志只允许白名单 |
| `version_id` | 文档版本；NULL表示该任务或引用不使用文档版本 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | job_target_ck、job_version_owner_fk | CHECK ((kind = 'INGEST' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NOT NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_DOCUMENT' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_KB' AND resource_type = 'KNOWLEDGE_BASE' AND kb_id IS NOT NULL AND document_id IS NULL AND version_id IS NULL AND resource_id = kb_id)) | 内部；最小权限，日志只允许白名单 |
| `kind` | 任务或服务类型 | `text` | 否 | 无数据库默认值；应用显式提供 | job_kind_ck、job_target_ck | CHECK (kind IN ('INGEST', 'CLEAN_DOCUMENT', 'CLEAN_KB'))；CHECK ((kind = 'INGEST' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NOT NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_DOCUMENT' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_KB' AND resource_type = 'KNOWLEDGE_BASE' AND kb_id IS NOT NULL AND document_id IS NULL AND version_id IS NULL AND resource_id = kb_id)) | 内部；最小权限，日志只允许白名单 |
| `round` | 人工重试轮次，起始值由应用显式写入 | `int` | 否 | 无数据库默认值；应用显式提供 | job_round_nonnegative | CHECK (round >= 0) | 内部；最小权限，日志只允许白名单 |
| `state` | 处理或生命周期状态 | `text` | 否 | 无数据库默认值；应用显式提供 | job_state_ck | CHECK (state IN ('PENDING', 'RUNNING', 'SUCCEEDED', 'FAILED')) | 内部；最小权限，日志只允许白名单 |
| `attempts` | 已领取执行或投递次数 | `int` | 否 | 无数据库默认值；应用显式提供 | job_attempts_nonnegative | CHECK (attempts >= 0) | 内部；最小权限，日志只允许白名单 |
| `available_at` | 允许下次领取时间 | `timestamptz` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `lease_until` | 执行租约截止时间；NULL表示未持有执行租约 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `fencing_token` | 防止旧执行者提交的单调令牌 | `bigint` | 否 | 无数据库默认值；应用显式提供 | job_fencing_token_nonnegative | CHECK (fencing_token >= 0) | 内部；最小权限，日志只允许白名单 |
| `attempt_id` | 一次执行的业务UUID；NULL表示尚未领取执行 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | job_current_attempt_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `error_code` | 安全错误码，不含异常正文；NULL表示无已记录错误 | `text` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `business_key` | 稳定业务任务键 | `text` | 否 | 无数据库默认值；应用显式提供 | job_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `document_id` | 文档；NULL表示未产生该项数据，须按状态校验 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | job_target_ck、job_document_id_fk、job_version_owner_fk | CHECK ((kind = 'INGEST' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NOT NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_DOCUMENT' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_KB' AND resource_type = 'KNOWLEDGE_BASE' AND kb_id IS NOT NULL AND document_id IS NULL AND version_id IS NULL AND resource_id = kb_id)) | 内部；最小权限，日志只允许白名单 |
| `kb_id` | 知识库；NULL表示未产生该项数据，须按状态校验 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | job_target_ck、job_kb_id_fk | CHECK ((kind = 'INGEST' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NOT NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_DOCUMENT' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_KB' AND resource_type = 'KNOWLEDGE_BASE' AND kb_id IS NOT NULL AND document_id IS NULL AND version_id IS NULL AND resource_id = kb_id)) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `job_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `job_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `job_uk` | UNIQUE | business_key | `UNIQUE (business_key)` | 防止同一业务身份重复 |
| `job_state_ck` | CHECK | state | `CHECK (state IN ('PENDING', 'RUNNING', 'SUCCEEDED', 'FAILED'))` | 拒绝非法值或不一致字段组合 |
| `job_kind_ck` | CHECK | kind | `CHECK (kind IN ('INGEST', 'CLEAN_DOCUMENT', 'CLEAN_KB'))` | 拒绝非法值或不一致字段组合 |
| `job_resource_type_ck` | CHECK | resource_type | `CHECK (resource_type IN ('DOCUMENT', 'KNOWLEDGE_BASE'))` | 拒绝非法值或不一致字段组合 |
| `job_round_nonnegative` | CHECK | round | `CHECK (round >= 0)` | 拒绝非法值或不一致字段组合 |
| `job_attempts_nonnegative` | CHECK | attempts | `CHECK (attempts >= 0)` | 拒绝非法值或不一致字段组合 |
| `job_fencing_token_nonnegative` | CHECK | fencing_token | `CHECK (fencing_token >= 0)` | 拒绝非法值或不一致字段组合 |
| `job_target_ck` | CHECK | kind, resource_type, resource_id, document_id, version_id, kb_id | `CHECK ((kind = 'INGEST' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NOT NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_DOCUMENT' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_KB' AND resource_type = 'KNOWLEDGE_BASE' AND kb_id IS NOT NULL AND document_id IS NULL AND version_id IS NULL AND resource_id = kb_id))` | 拒绝非法值或不一致字段组合 |
| `job_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `job_document_id_fk` | FOREIGN KEY | tenant_id, document_id | 引用 `document(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `job_kb_id_fk` | FOREIGN KEY | tenant_id, kb_id | 引用 `knowledge_base(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `job_version_owner_fk` | FOREIGN KEY | tenant_id, document_id, version_id | 引用 `document_version(tenant_id, document_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `job_current_attempt_fk` | FOREIGN KEY | tenant_id, id, attempt_id | 引用 `job_attempt(tenant_id, job_id, attempt_id)`；DELETE RESTRICT / UPDATE RESTRICT；延迟到事务结束检查 | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `job_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `job_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `job_uk` | B-tree（约束自动建立） | business_key | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `job_lookup_idx` | B-tree | state, available_at, id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `job_document_id_idx` | B-tree | tenant_id, document_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `job_kb_id_idx` | B-tree | tenant_id, kb_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `job_version_owner_idx` | B-tree | tenant_id, document_id, version_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `job_current_attempt_idx` | B-tree | tenant_id, id, attempt_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

迁移增加document_id/kb_id同租户FK；INGEST另有version_id，CHECK与kind对应目标。resource_id只展示，不能替代FK。终态提交校验fencing_token与有效租约。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.job (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  resource_type text NOT NULL,
  resource_id uuid NOT NULL,
  version_id uuid,
  kind text NOT NULL,
  round int NOT NULL,
  state text NOT NULL,
  attempts int NOT NULL,
  available_at timestamptz NOT NULL,
  lease_until timestamptz,
  fencing_token bigint NOT NULL,
  attempt_id uuid,
  error_code text,
  business_key text NOT NULL,
  document_id uuid,
  kb_id uuid,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT job_pk PRIMARY KEY (id),
  CONSTRAINT job_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT job_uk UNIQUE (business_key),
  CONSTRAINT job_state_ck CHECK (state IN ('PENDING', 'RUNNING', 'SUCCEEDED', 'FAILED')),
  CONSTRAINT job_kind_ck CHECK (kind IN ('INGEST', 'CLEAN_DOCUMENT', 'CLEAN_KB')),
  CONSTRAINT job_resource_type_ck CHECK (resource_type IN ('DOCUMENT', 'KNOWLEDGE_BASE')),
  CONSTRAINT job_round_nonnegative CHECK (round >= 0),
  CONSTRAINT job_attempts_nonnegative CHECK (attempts >= 0),
  CONSTRAINT job_fencing_token_nonnegative CHECK (fencing_token >= 0),
  CONSTRAINT job_target_ck CHECK ((kind = 'INGEST' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NOT NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_DOCUMENT' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_KB' AND resource_type = 'KNOWLEDGE_BASE' AND kb_id IS NOT NULL AND document_id IS NULL AND version_id IS NULL AND resource_id = kb_id))
);
COMMENT ON TABLE public.job IS '后台任务；作为后台处理事实源，记录入库和删除任务状态；Redis不是唯一任务事实源。';
COMMENT ON COLUMN public.job.id IS '记录主键';
COMMENT ON COLUMN public.job.tenant_id IS '所属企业';
COMMENT ON COLUMN public.job.resource_type IS '资源类型';
COMMENT ON COLUMN public.job.resource_id IS '统一资源标识，非多态实体外键';
COMMENT ON COLUMN public.job.version_id IS '文档版本';
COMMENT ON COLUMN public.job.kind IS '任务或服务类型';
COMMENT ON COLUMN public.job.round IS '人工重试轮次，起始值由应用显式写入';
COMMENT ON COLUMN public.job.state IS '处理或生命周期状态';
COMMENT ON COLUMN public.job.attempts IS '已领取执行或投递次数';
COMMENT ON COLUMN public.job.available_at IS '允许下次领取时间';
COMMENT ON COLUMN public.job.lease_until IS '执行租约截止时间';
COMMENT ON COLUMN public.job.fencing_token IS '防止旧执行者提交的单调令牌';
COMMENT ON COLUMN public.job.attempt_id IS '一次执行的业务UUID';
COMMENT ON COLUMN public.job.error_code IS '安全错误码，不含异常正文';
COMMENT ON COLUMN public.job.business_key IS '稳定业务任务键';
COMMENT ON COLUMN public.job.document_id IS '文档';
COMMENT ON COLUMN public.job.kb_id IS '知识库';
COMMENT ON COLUMN public.job.created_at IS '记录创建时间';
COMMENT ON COLUMN public.job.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX job_lookup_idx ON public.job USING btree (state, available_at, id);
CREATE INDEX job_document_id_idx ON public.job USING btree (tenant_id, document_id);
CREATE INDEX job_kb_id_idx ON public.job USING btree (tenant_id, kb_id);
CREATE INDEX job_version_owner_idx ON public.job USING btree (tenant_id, document_id, version_id);
CREATE INDEX job_current_attempt_idx ON public.job USING btree (tenant_id, id, attempt_id);

ALTER TABLE public.job ADD CONSTRAINT job_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.job ADD CONSTRAINT job_document_id_fk FOREIGN KEY (tenant_id, document_id) REFERENCES public.document (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.job ADD CONSTRAINT job_kb_id_fk FOREIGN KEY (tenant_id, kb_id) REFERENCES public.knowledge_base (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.job ADD CONSTRAINT job_version_owner_fk FOREIGN KEY (tenant_id, document_id, version_id) REFERENCES public.document_version (tenant_id, document_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.job ADD CONSTRAINT job_current_attempt_fk FOREIGN KEY (tenant_id, id, attempt_id) REFERENCES public.job_attempt (tenant_id, job_id, attempt_id) ON DELETE RESTRICT ON UPDATE RESTRICT DEFERRABLE INITIALLY DEFERRED;
```

## 7.18 表名：`job_attempt`

**基本信息**

- 中文名称：任务执行尝试。
- 所属业务域与服务：文档与任务；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保留每次领取执行的令牌、心跳与产物清单；隔离重试和过期执行者。
- 一条记录代表：任务的一次领取执行；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API写入；Worker仅执行所属任务的内容/任务更新；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | job_attempt_pk、job_attempt_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | job_attempt_tenant_id_uk、job_attempt_uk、job_attempt_job_attempt_uk、job_attempt_tenant_id_fk、job_attempt_job_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `job_id` | 后台任务 | `uuid` | 否 | 无数据库默认值；应用显式提供 | job_attempt_job_attempt_uk、job_attempt_job_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `attempt_id` | 一次执行的业务UUID | `uuid` | 否 | 无数据库默认值；应用显式提供 | job_attempt_uk、job_attempt_job_attempt_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `token` | 领取时的fencing令牌 | `bigint` | 否 | 无数据库默认值；应用显式提供 | job_attempt_token_positive | CHECK (token > 0) | 内部；最小权限，日志只允许白名单 |
| `state` | 处理或生命周期状态 | `text` | 否 | 无数据库默认值；应用显式提供 | job_attempt_state_ck | CHECK (state IN ('RUNNING', 'SUCCEEDED', 'FAILED', 'EXPIRED')) | 内部；最小权限，日志只允许白名单 |
| `manifest` | 步骤产物清单及摘要 | `jsonb` | 否 | 无数据库默认值；应用显式提供 | job_attempt_manifest_object_ck | CHECK (jsonb_typeof(manifest) = 'object') | 内部；最小权限，日志只允许白名单 |
| `heartbeat_at` | 最近心跳时间 | `timestamptz` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `job_attempt_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `job_attempt_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `job_attempt_manifest_object_ck` | CHECK | manifest | `CHECK (jsonb_typeof(manifest) = 'object')` | 仅允许JSON对象，详细schema由应用校验 |
| `job_attempt_uk` | UNIQUE | tenant_id, attempt_id | `UNIQUE (tenant_id, attempt_id)` | 防止同一业务身份重复 |
| `job_attempt_job_attempt_uk` | UNIQUE | tenant_id, job_id, attempt_id | `UNIQUE (tenant_id, job_id, attempt_id)` | 防止同一业务身份重复 |
| `job_attempt_state_ck` | CHECK | state | `CHECK (state IN ('RUNNING', 'SUCCEEDED', 'FAILED', 'EXPIRED'))` | 拒绝非法值或不一致字段组合 |
| `job_attempt_token_positive` | CHECK | token | `CHECK (token > 0)` | 拒绝非法值或不一致字段组合 |
| `job_attempt_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `job_attempt_job_id_fk` | FOREIGN KEY | tenant_id, job_id | 引用 `job(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `job_attempt_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `job_attempt_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `job_attempt_uk` | B-tree（约束自动建立） | tenant_id, attempt_id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `job_attempt_job_attempt_uk` | B-tree（约束自动建立） | tenant_id, job_id, attempt_id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `job_attempt_lookup_idx` | B-tree | tenant_id, job_id, heartbeat_at | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

job_id同租户FK；attempt_id全局唯一或建立(tenant_id,attempt_id)唯一供暂存表引用。心跳和提交条件检查当前job令牌。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。
- `manifest`结构示例：`{"steps": []}`。示例为结构说明，不是默认值；DB仅校验object，应用按版本化Pydantic schema校验键、类型和必填项，禁止未知秘密字段。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.job_attempt (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  job_id uuid NOT NULL,
  attempt_id uuid NOT NULL,
  token bigint NOT NULL,
  state text NOT NULL,
  manifest jsonb NOT NULL,
  heartbeat_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT job_attempt_pk PRIMARY KEY (id),
  CONSTRAINT job_attempt_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT job_attempt_manifest_object_ck CHECK (jsonb_typeof(manifest) = 'object'),
  CONSTRAINT job_attempt_uk UNIQUE (tenant_id, attempt_id),
  CONSTRAINT job_attempt_job_attempt_uk UNIQUE (tenant_id, job_id, attempt_id),
  CONSTRAINT job_attempt_state_ck CHECK (state IN ('RUNNING', 'SUCCEEDED', 'FAILED', 'EXPIRED')),
  CONSTRAINT job_attempt_token_positive CHECK (token > 0)
);
COMMENT ON TABLE public.job_attempt IS '任务执行尝试；保留每次领取执行的令牌、心跳与产物清单；隔离重试和过期执行者。';
COMMENT ON COLUMN public.job_attempt.id IS '记录主键';
COMMENT ON COLUMN public.job_attempt.tenant_id IS '所属企业';
COMMENT ON COLUMN public.job_attempt.job_id IS '后台任务';
COMMENT ON COLUMN public.job_attempt.attempt_id IS '一次执行的业务UUID';
COMMENT ON COLUMN public.job_attempt.token IS '领取时的fencing令牌';
COMMENT ON COLUMN public.job_attempt.state IS '处理或生命周期状态';
COMMENT ON COLUMN public.job_attempt.manifest IS '步骤产物清单及摘要';
COMMENT ON COLUMN public.job_attempt.heartbeat_at IS '最近心跳时间';
COMMENT ON COLUMN public.job_attempt.created_at IS '记录创建时间';
COMMENT ON COLUMN public.job_attempt.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX job_attempt_lookup_idx ON public.job_attempt USING btree (tenant_id, job_id, heartbeat_at);

ALTER TABLE public.job_attempt ADD CONSTRAINT job_attempt_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.job_attempt ADD CONSTRAINT job_attempt_job_id_fk FOREIGN KEY (tenant_id, job_id) REFERENCES public.job (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.19 表名：`staging_chunk`

**基本信息**

- 中文名称：片段暂存。
- 所属业务域与服务：文档与任务；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存attempt专属未发布产物；不得直接参与用户检索。
- 一条记录代表：一次执行中某片段及模型的暂存产物；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API写入；Worker仅执行所属任务的内容/任务更新；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | staging_chunk_pk、staging_chunk_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | staging_chunk_tenant_id_uk、staging_chunk_uk、staging_chunk_tenant_id_fk、staging_chunk_attempt_owner_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `job_id` | 后台任务 | `uuid` | 否 | 无数据库默认值；应用显式提供 | staging_chunk_attempt_owner_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `attempt_id` | 一次执行的业务UUID | `uuid` | 否 | 无数据库默认值；应用显式提供 | staging_chunk_uk、staging_chunk_attempt_owner_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `ordinal` | 从0开始的片段顺序 | `int` | 否 | 无数据库默认值；应用显式提供 | staging_chunk_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `text_content` | 文本片段正文 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 敏感；租户授权、传输保护及受控存储 |
| `locator` | 可核验的文档位置 | `jsonb` | 否 | 无数据库默认值；应用显式提供 | staging_chunk_locator_object_ck | CHECK (jsonb_typeof(locator) = 'object') | 内部；最小权限，日志只允许白名单 |
| `vector_payload` | 暂存向量序列化内容；NULL表示尚未生成向量 | `bytea` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 敏感；租户授权、传输保护及受控存储 |
| `profile_id` | 向量模型配置；NULL表示尚未生成向量 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | staging_chunk_uk、staging_chunk_profile_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `staging_chunk_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `staging_chunk_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `staging_chunk_locator_object_ck` | CHECK | locator | `CHECK (jsonb_typeof(locator) = 'object')` | 仅允许JSON对象，详细schema由应用校验 |
| `staging_chunk_uk` | UNIQUE | tenant_id, attempt_id, ordinal, profile_id | `UNIQUE NULLS NOT DISTINCT (tenant_id, attempt_id, ordinal, profile_id)` | 防止同一业务身份重复 |
| `staging_chunk_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `staging_chunk_profile_id_fk` | FOREIGN KEY | profile_id | 引用 `provider_profile(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `staging_chunk_attempt_owner_fk` | FOREIGN KEY | tenant_id, job_id, attempt_id | 引用 `job_attempt(tenant_id, job_id, attempt_id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `staging_chunk_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `staging_chunk_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `staging_chunk_uk` | B-tree（约束自动建立） | tenant_id, attempt_id, ordinal, profile_id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `staging_chunk_profile_id_idx` | B-tree | profile_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `staging_chunk_attempt_owner_idx` | B-tree | tenant_id, job_id, attempt_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

(tenant_id,attempt_id)关联job_attempt；job_id也须对应同一次尝试，采用复合候选键校验。失效attempt产物24小时后回收。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。
- `locator`结构示例：`{"page": 1}`。示例为结构说明，不是默认值；DB仅校验object，应用按版本化Pydantic schema校验键、类型和必填项，禁止未知秘密字段。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.staging_chunk (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  job_id uuid NOT NULL,
  attempt_id uuid NOT NULL,
  ordinal int NOT NULL,
  text_content text NOT NULL,
  locator jsonb NOT NULL,
  vector_payload bytea,
  profile_id uuid,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT staging_chunk_pk PRIMARY KEY (id),
  CONSTRAINT staging_chunk_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT staging_chunk_locator_object_ck CHECK (jsonb_typeof(locator) = 'object'),
  CONSTRAINT staging_chunk_uk UNIQUE NULLS NOT DISTINCT (tenant_id, attempt_id, ordinal, profile_id)
);
COMMENT ON TABLE public.staging_chunk IS '片段暂存；保存attempt专属未发布产物；不得直接参与用户检索。';
COMMENT ON COLUMN public.staging_chunk.id IS '记录主键';
COMMENT ON COLUMN public.staging_chunk.tenant_id IS '所属企业';
COMMENT ON COLUMN public.staging_chunk.job_id IS '后台任务';
COMMENT ON COLUMN public.staging_chunk.attempt_id IS '一次执行的业务UUID';
COMMENT ON COLUMN public.staging_chunk.ordinal IS '从0开始的片段顺序';
COMMENT ON COLUMN public.staging_chunk.text_content IS '文本片段正文';
COMMENT ON COLUMN public.staging_chunk.locator IS '可核验的文档位置';
COMMENT ON COLUMN public.staging_chunk.vector_payload IS '暂存向量序列化内容';
COMMENT ON COLUMN public.staging_chunk.profile_id IS '向量模型配置';
COMMENT ON COLUMN public.staging_chunk.created_at IS '记录创建时间';
COMMENT ON COLUMN public.staging_chunk.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX staging_chunk_profile_id_idx ON public.staging_chunk USING btree (profile_id);
CREATE INDEX staging_chunk_attempt_owner_idx ON public.staging_chunk USING btree (tenant_id, job_id, attempt_id);

ALTER TABLE public.staging_chunk ADD CONSTRAINT staging_chunk_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.staging_chunk ADD CONSTRAINT staging_chunk_profile_id_fk FOREIGN KEY (profile_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.staging_chunk ADD CONSTRAINT staging_chunk_attempt_owner_fk FOREIGN KEY (tenant_id, job_id, attempt_id) REFERENCES public.job_attempt (tenant_id, job_id, attempt_id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.20 表名：`outbox`

**基本信息**

- 中文名称：待投递事件。
- 所属业务域与服务：文档与任务；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：在业务事务中记录待投递任务事件；至少一次投递，消费者必须幂等。
- 一条记录代表：一次需要可靠投递的业务事件；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API写入；Worker仅执行所属任务的内容/任务更新；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | outbox_pk、outbox_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | outbox_tenant_id_uk、outbox_tenant_id_fk、outbox_job_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `job_id` | 后台任务 | `uuid` | 否 | 无数据库默认值；应用显式提供 | outbox_job_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `event_type` | 事件类型 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `payload` | 仅含标识符的事件对象 | `jsonb` | 否 | 无数据库默认值；应用显式提供 | outbox_payload_object_ck | CHECK (jsonb_typeof(payload) = 'object') | 内部；最小权限，日志只允许白名单 |
| `published_at` | 成功投递时间；NULL表示尚未成功投递 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `claim_until` | 投递领取租约截止；NULL表示未领取或租约已释放 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `attempts` | 已领取执行或投递次数 | `int` | 否 | 无数据库默认值；应用显式提供 | outbox_attempts_nonnegative | CHECK (attempts >= 0) | 内部；最小权限，日志只允许白名单 |
| `event_key` | 稳定事件去重键 | `text` | 否 | 无数据库默认值；应用显式提供 | outbox_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `outbox_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `outbox_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `outbox_payload_object_ck` | CHECK | payload | `CHECK (jsonb_typeof(payload) = 'object')` | 仅允许JSON对象，详细schema由应用校验 |
| `outbox_uk` | UNIQUE | event_key | `UNIQUE (event_key)` | 防止同一业务身份重复 |
| `outbox_attempts_nonnegative` | CHECK | attempts | `CHECK (attempts >= 0)` | 拒绝非法值或不一致字段组合 |
| `outbox_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `outbox_job_id_fk` | FOREIGN KEY | tenant_id, job_id | 引用 `job(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `outbox_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `outbox_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `outbox_uk` | B-tree（约束自动建立） | event_key | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `outbox_lookup_idx` | B-tree部分索引 | created_at, id；WHERE published_at IS NULL | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `outbox_job_id_idx` | B-tree | tenant_id, job_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

job_id同租户FK；发布后才写published_at，允许重复投递；领取使用短租约，不能跨网络调用持有业务长事务。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。
- `payload`结构示例：`{"job_id": "UUID"}`。示例为结构说明，不是默认值；DB仅校验object，应用按版本化Pydantic schema校验键、类型和必填项，禁止未知秘密字段。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.outbox (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  job_id uuid NOT NULL,
  event_type text NOT NULL,
  payload jsonb NOT NULL,
  published_at timestamptz,
  claim_until timestamptz,
  attempts int NOT NULL,
  event_key text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT outbox_pk PRIMARY KEY (id),
  CONSTRAINT outbox_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT outbox_payload_object_ck CHECK (jsonb_typeof(payload) = 'object'),
  CONSTRAINT outbox_uk UNIQUE (event_key),
  CONSTRAINT outbox_attempts_nonnegative CHECK (attempts >= 0)
);
COMMENT ON TABLE public.outbox IS '待投递事件；在业务事务中记录待投递任务事件；至少一次投递，消费者必须幂等。';
COMMENT ON COLUMN public.outbox.id IS '记录主键';
COMMENT ON COLUMN public.outbox.tenant_id IS '所属企业';
COMMENT ON COLUMN public.outbox.job_id IS '后台任务';
COMMENT ON COLUMN public.outbox.event_type IS '事件类型';
COMMENT ON COLUMN public.outbox.payload IS '仅含标识符的事件对象';
COMMENT ON COLUMN public.outbox.published_at IS '成功投递时间';
COMMENT ON COLUMN public.outbox.claim_until IS '投递领取租约截止';
COMMENT ON COLUMN public.outbox.attempts IS '已领取执行或投递次数';
COMMENT ON COLUMN public.outbox.event_key IS '稳定事件去重键';
COMMENT ON COLUMN public.outbox.created_at IS '记录创建时间';
COMMENT ON COLUMN public.outbox.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX outbox_lookup_idx ON public.outbox USING btree (created_at, id) WHERE published_at IS NULL;
CREATE INDEX outbox_job_id_idx ON public.outbox USING btree (tenant_id, job_id);

ALTER TABLE public.outbox ADD CONSTRAINT outbox_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.outbox ADD CONSTRAINT outbox_job_id_fk FOREIGN KEY (tenant_id, job_id) REFERENCES public.job (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.21 表名：`cleanup_step`

**基本信息**

- 中文名称：清理步骤。
- 所属业务域与服务：文档与任务；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：逐步骤记录删除进度，允许失败后续跑；不是恢复删除入口。
- 一条记录代表：一个清理任务的一个步骤；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API写入；Worker仅执行所属任务的内容/任务更新；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | cleanup_step_pk、cleanup_step_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | cleanup_step_tenant_id_uk、cleanup_step_uk、cleanup_step_tenant_id_fk、cleanup_step_job_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `job_id` | 后台任务 | `uuid` | 否 | 无数据库默认值；应用显式提供 | cleanup_step_uk、cleanup_step_job_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `step` | 清理步骤 | `text` | 否 | 无数据库默认值；应用显式提供 | cleanup_step_uk、cleanup_step_step_ck | CHECK (step IN ('OBJECT', 'VECTOR', 'CHUNK', 'STAGING', 'CACHE')) | 内部；最小权限，日志只允许白名单 |
| `state` | 处理或生命周期状态 | `text` | 否 | 无数据库默认值；应用显式提供 | cleanup_step_state_ck | CHECK (state IN ('PENDING', 'RUNNING', 'DONE', 'FAILED')) | 内部；最小权限，日志只允许白名单 |
| `cursor` | 批量清理游标；NULL表示尚未开始分页或无需游标 | `text` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `last_error` | 脱敏错误码及简短诊断；NULL表示无已记录错误 | `text` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `cleanup_step_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `cleanup_step_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `cleanup_step_uk` | UNIQUE | tenant_id, job_id, step | `UNIQUE (tenant_id, job_id, step)` | 防止同一业务身份重复 |
| `cleanup_step_state_ck` | CHECK | state | `CHECK (state IN ('PENDING', 'RUNNING', 'DONE', 'FAILED'))` | 拒绝非法值或不一致字段组合 |
| `cleanup_step_step_ck` | CHECK | step | `CHECK (step IN ('OBJECT', 'VECTOR', 'CHUNK', 'STAGING', 'CACHE'))` | 拒绝非法值或不一致字段组合 |
| `cleanup_step_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `cleanup_step_job_id_fk` | FOREIGN KEY | tenant_id, job_id | 引用 `job(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `cleanup_step_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `cleanup_step_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `cleanup_step_uk` | B-tree（约束自动建立） | tenant_id, job_id, step | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `cleanup_step_lookup_idx` | B-tree | tenant_id, job_id, state | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

job_id同租户FK；清理失败不恢复资源可见性；对象404按已清理处理；cursor用于分页恢复。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.cleanup_step (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  job_id uuid NOT NULL,
  step text NOT NULL,
  state text NOT NULL,
  cursor text,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT cleanup_step_pk PRIMARY KEY (id),
  CONSTRAINT cleanup_step_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT cleanup_step_uk UNIQUE (tenant_id, job_id, step),
  CONSTRAINT cleanup_step_state_ck CHECK (state IN ('PENDING', 'RUNNING', 'DONE', 'FAILED')),
  CONSTRAINT cleanup_step_step_ck CHECK (step IN ('OBJECT', 'VECTOR', 'CHUNK', 'STAGING', 'CACHE'))
);
COMMENT ON TABLE public.cleanup_step IS '清理步骤；逐步骤记录删除进度，允许失败后续跑；不是恢复删除入口。';
COMMENT ON COLUMN public.cleanup_step.id IS '记录主键';
COMMENT ON COLUMN public.cleanup_step.tenant_id IS '所属企业';
COMMENT ON COLUMN public.cleanup_step.job_id IS '后台任务';
COMMENT ON COLUMN public.cleanup_step.step IS '清理步骤';
COMMENT ON COLUMN public.cleanup_step.state IS '处理或生命周期状态';
COMMENT ON COLUMN public.cleanup_step.cursor IS '批量清理游标';
COMMENT ON COLUMN public.cleanup_step.last_error IS '脱敏错误码及简短诊断';
COMMENT ON COLUMN public.cleanup_step.created_at IS '记录创建时间';
COMMENT ON COLUMN public.cleanup_step.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX cleanup_step_lookup_idx ON public.cleanup_step USING btree (tenant_id, job_id, state);

ALTER TABLE public.cleanup_step ADD CONSTRAINT cleanup_step_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.cleanup_step ADD CONSTRAINT cleanup_step_job_id_fk FOREIGN KEY (tenant_id, job_id) REFERENCES public.job (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.22 表名：`deletion_ledger`

**基本信息**

- 中文名称：资源删除台账。
- 所属业务域与服务：文档与任务；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保留资源删除事实和最小墓碑标识；不保存文件名或正文。
- 一条记录代表：一个资源的已提交删除事实；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API写入；Worker仅执行所属任务的内容/任务更新；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | deletion_ledger_pk、deletion_ledger_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | deletion_ledger_tenant_id_uk、deletion_ledger_uk、deletion_ledger_tenant_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `resource_type` | 资源类型 | `text` | 否 | 无数据库默认值；应用显式提供 | deletion_ledger_uk、deletion_ledger_resource_type_ck | CHECK (resource_type IN ('DOCUMENT', 'KNOWLEDGE_BASE')) | 内部；最小权限，日志只允许白名单 |
| `resource_id` | 统一资源标识，非多态实体外键 | `uuid` | 否 | 无数据库默认值；应用显式提供 | deletion_ledger_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `committed_at` | 业务变更提交逻辑时间 | `timestamptz` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `reason_code` | 删除原因码 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `deletion_ledger_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `deletion_ledger_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `deletion_ledger_uk` | UNIQUE | tenant_id, resource_type, resource_id | `UNIQUE (tenant_id, resource_type, resource_id)` | 防止同一业务身份重复 |
| `deletion_ledger_resource_type_ck` | CHECK | resource_type | `CHECK (resource_type IN ('DOCUMENT', 'KNOWLEDGE_BASE'))` | 拒绝非法值或不一致字段组合 |
| `deletion_ledger_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `deletion_ledger_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `deletion_ledger_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `deletion_ledger_uk` | B-tree（约束自动建立） | tenant_id, resource_type, resource_id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `deletion_ledger_lookup_idx` | B-tree | tenant_id, committed_at, id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

资源类型/ID是墓碑目标，不外键依赖会被清理的内容行；追加写，由安全变更恢复流程引用删除事实。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。本表为追加写事实；仅按经确认保留策略执行受控批量归档/清理，不设置通用updated_at。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.deletion_ledger (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  resource_type text NOT NULL,
  resource_id uuid NOT NULL,
  committed_at timestamptz NOT NULL,
  reason_code text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT deletion_ledger_pk PRIMARY KEY (id),
  CONSTRAINT deletion_ledger_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT deletion_ledger_uk UNIQUE (tenant_id, resource_type, resource_id),
  CONSTRAINT deletion_ledger_resource_type_ck CHECK (resource_type IN ('DOCUMENT', 'KNOWLEDGE_BASE'))
);
COMMENT ON TABLE public.deletion_ledger IS '资源删除台账；保留资源删除事实和最小墓碑标识；不保存文件名或正文。';
COMMENT ON COLUMN public.deletion_ledger.id IS '记录主键';
COMMENT ON COLUMN public.deletion_ledger.tenant_id IS '所属企业';
COMMENT ON COLUMN public.deletion_ledger.resource_type IS '资源类型';
COMMENT ON COLUMN public.deletion_ledger.resource_id IS '统一资源标识，非多态实体外键';
COMMENT ON COLUMN public.deletion_ledger.committed_at IS '业务变更提交逻辑时间';
COMMENT ON COLUMN public.deletion_ledger.reason_code IS '删除原因码';
COMMENT ON COLUMN public.deletion_ledger.created_at IS '记录创建时间';
CREATE INDEX deletion_ledger_lookup_idx ON public.deletion_ledger USING btree (tenant_id, committed_at, id);

ALTER TABLE public.deletion_ledger ADD CONSTRAINT deletion_ledger_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.23 表名：`idempotency_record`

**基本信息**

- 中文名称：请求幂等记录。
- 所属业务域与服务：文档与任务；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：把同一客户端请求映射到既有业务结果；同键异参拒绝，重放前重新鉴权。
- 一条记录代表：成员在方法路由下一个请求键的处理记录；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API写入；Worker仅执行所属任务的内容/任务更新；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | idempotency_record_pk、idempotency_record_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | idempotency_record_tenant_id_uk、idempotency_record_uk、idempotency_record_tenant_id_fk、idempotency_record_member_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `member_id` | 企业成员 | `uuid` | 否 | 无数据库默认值；应用显式提供 | idempotency_record_uk、idempotency_record_member_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `route` | HTTP方法与规范化路由 | `text` | 否 | 无数据库默认值；应用显式提供 | idempotency_record_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `key` | 客户端幂等键 | `text` | 否 | 无数据库默认值；应用显式提供 | idempotency_record_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `request_digest` | 规范化请求SHA-256摘要 | `bytea` | 否 | 无数据库默认值；应用显式提供 | idempotency_record_request_digest_length_ck | CHECK (octet_length(request_digest) = 32) | 内部；最小权限，日志只允许白名单 |
| `state` | 处理或生命周期状态 | `text` | 否 | 无数据库默认值；应用显式提供 | idempotency_record_state_ck | CHECK (state IN ('IN_PROGRESS', 'DONE')) | 内部；最小权限，日志只允许白名单 |
| `result_code` | HTTP结果码；NULL表示尚未完成 | `int` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `result_resource_id` | 结果资源逻辑标识；NULL表示尚无结果或结果无资源 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `expires_at` | 绝对失效时间 | `timestamptz` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `idempotency_record_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `idempotency_record_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `idempotency_record_uk` | UNIQUE | tenant_id, member_id, route, key | `UNIQUE (tenant_id, member_id, route, key)` | 防止同一业务身份重复 |
| `idempotency_record_state_ck` | CHECK | state | `CHECK (state IN ('IN_PROGRESS', 'DONE'))` | 拒绝非法值或不一致字段组合 |
| `idempotency_record_request_digest_length_ck` | CHECK | request_digest | `CHECK (octet_length(request_digest) = 32)` | 拒绝非法值或不一致字段组合 |
| `idempotency_record_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `idempotency_record_member_id_fk` | FOREIGN KEY | tenant_id, member_id | 引用 `membership(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `idempotency_record_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `idempotency_record_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `idempotency_record_uk` | B-tree（约束自动建立） | tenant_id, member_id, route, key | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `idempotency_record_lookup_idx` | B-tree | expires_at | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

member_id同租户FK；request_digest使用规范化请求计算。默认保留24小时；result_resource_id为多类型结果标识，读取须重新查业务对象并鉴权。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.idempotency_record (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  member_id uuid NOT NULL,
  route text NOT NULL,
  key text NOT NULL,
  request_digest bytea NOT NULL,
  state text NOT NULL,
  result_code int,
  result_resource_id uuid,
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT idempotency_record_pk PRIMARY KEY (id),
  CONSTRAINT idempotency_record_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT idempotency_record_uk UNIQUE (tenant_id, member_id, route, key),
  CONSTRAINT idempotency_record_state_ck CHECK (state IN ('IN_PROGRESS', 'DONE')),
  CONSTRAINT idempotency_record_request_digest_length_ck CHECK (octet_length(request_digest) = 32)
);
COMMENT ON TABLE public.idempotency_record IS '请求幂等记录；把同一客户端请求映射到既有业务结果；同键异参拒绝，重放前重新鉴权。';
COMMENT ON COLUMN public.idempotency_record.id IS '记录主键';
COMMENT ON COLUMN public.idempotency_record.tenant_id IS '所属企业';
COMMENT ON COLUMN public.idempotency_record.member_id IS '企业成员';
COMMENT ON COLUMN public.idempotency_record.route IS 'HTTP方法与规范化路由';
COMMENT ON COLUMN public.idempotency_record.key IS '客户端幂等键';
COMMENT ON COLUMN public.idempotency_record.request_digest IS '规范化请求SHA-256摘要';
COMMENT ON COLUMN public.idempotency_record.state IS '处理或生命周期状态';
COMMENT ON COLUMN public.idempotency_record.result_code IS 'HTTP结果码';
COMMENT ON COLUMN public.idempotency_record.result_resource_id IS '结果资源逻辑标识';
COMMENT ON COLUMN public.idempotency_record.expires_at IS '绝对失效时间';
COMMENT ON COLUMN public.idempotency_record.created_at IS '记录创建时间';
COMMENT ON COLUMN public.idempotency_record.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX idempotency_record_lookup_idx ON public.idempotency_record USING btree (expires_at);

ALTER TABLE public.idempotency_record ADD CONSTRAINT idempotency_record_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.idempotency_record ADD CONSTRAINT idempotency_record_member_id_fk FOREIGN KEY (tenant_id, member_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

