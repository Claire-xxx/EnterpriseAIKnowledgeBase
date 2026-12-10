# 第7章详细表设计：对话与引用

[返回说明书](../DATABASE_DESIGN.md)。字段、约束、索引与候选SQL由同一模型生成。全部属于待评审候选设计；只有4张身份表有现有迁移。SQL分块按表归属展示，完整执行顺序见[schema-review.sql](schema-review.sql)，不得按本页块顺序逐段执行。

## 7.24 表名：`conversation`

**基本信息**

- 中文名称：对话。
- 所属业务域与服务：对话与引用；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：表示成员拥有的一次对话；租户间不共享，删除后停止普通读取。
- 一条记录代表：成员拥有的一段聊天；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | conversation_pk、conversation_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | conversation_tenant_id_uk、conversation_tenant_id_fk、conversation_owner_member_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `owner_member_id` | 拥有者企业成员 | `uuid` | 否 | 无数据库默认值；应用显式提供 | conversation_owner_member_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `next_seq` | 下一个可分配消息序号 | `bigint` | 否 | 无数据库默认值；应用显式提供 | conversation_next_seq_nonnegative | CHECK (next_seq >= 0) | 内部；最小权限，日志只允许白名单 |
| `deleted_at` | 删除时间，NULL表示未提交删除 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `conversation_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `conversation_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `conversation_next_seq_nonnegative` | CHECK | next_seq | `CHECK (next_seq >= 0)` | 拒绝非法值或不一致字段组合 |
| `conversation_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `conversation_owner_member_id_fk` | FOREIGN KEY | tenant_id, owner_member_id | 引用 `membership(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `conversation_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `conversation_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `conversation_lookup_idx` | B-tree | tenant_id, owner_member_id, created_at, id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

owner_member_id同租户FK；next_seq非负；写消息时原子分配序号。会话默认90天保留，删除/到期清理消息、依赖和引用。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.conversation (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  owner_member_id uuid NOT NULL,
  next_seq bigint NOT NULL,
  deleted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT conversation_pk PRIMARY KEY (id),
  CONSTRAINT conversation_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT conversation_next_seq_nonnegative CHECK (next_seq >= 0)
);
COMMENT ON TABLE public.conversation IS '对话；表示成员拥有的一次对话；租户间不共享，删除后停止普通读取。';
COMMENT ON COLUMN public.conversation.id IS '记录主键';
COMMENT ON COLUMN public.conversation.tenant_id IS '所属企业';
COMMENT ON COLUMN public.conversation.owner_member_id IS '拥有者企业成员';
COMMENT ON COLUMN public.conversation.next_seq IS '下一个可分配消息序号';
COMMENT ON COLUMN public.conversation.deleted_at IS '删除时间，NULL表示未提交删除';
COMMENT ON COLUMN public.conversation.created_at IS '记录创建时间';
COMMENT ON COLUMN public.conversation.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX conversation_lookup_idx ON public.conversation USING btree (tenant_id, owner_member_id, created_at, id);

ALTER TABLE public.conversation ADD CONSTRAINT conversation_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.conversation ADD CONSTRAINT conversation_owner_member_id_fk FOREIGN KEY (tenant_id, owner_member_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.25 表名：`message`

**基本信息**

- 中文名称：消息。
- 所属业务域与服务：对话与引用；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存有序用户消息与助手消息，以及生成状态和配置版本。
- 一条记录代表：对话中的一条用户或助手消息；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | message_pk、message_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | message_tenant_id_uk、message_uk、message_tenant_id_fk、message_conversation_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `conversation_id` | 对话 | `uuid` | 否 | 无数据库默认值；应用显式提供 | message_uk、message_conversation_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `seq` | 对话内消息序号 | `bigint` | 否 | 无数据库默认值；应用显式提供 | message_uk、message_seq_nonnegative | CHECK (seq >= 0) | 内部；最小权限，日志只允许白名单 |
| `pair_id` | 问答配对业务UUID | `uuid` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `role` | 角色 | `text` | 否 | 无数据库默认值；应用显式提供 | message_role_ck、message_user_state_ck | CHECK (role IN ('USER', 'ASSISTANT'))；CHECK (role <> 'USER' OR (state = 'COMPLETED' AND client_request_id IS NULL)) | 内部；最小权限，日志只允许白名单 |
| `state` | 处理或生命周期状态 | `text` | 否 | 无数据库默认值；应用显式提供 | message_state_ck、message_user_state_ck | CHECK (state IN ('PENDING', 'GENERATING', 'COMPLETED', 'FAILED', 'CANCELLED', 'REVOKED'))；CHECK (role <> 'USER' OR (state = 'COMPLETED' AND client_request_id IS NULL)) | 内部；最小权限，日志只允许白名单 |
| `body` | 消息正文；NULL表示消息尚未完成或内容已撤销 | `text` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 敏感；租户授权、传输保护及受控存储 |
| `client_request_id` | 客户端请求UUID，仅助手消息保存；NULL表示不是助手幂等请求 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | message_user_state_ck | CHECK (role <> 'USER' OR (state = 'COMPLETED' AND client_request_id IS NULL)) | 内部；最小权限，日志只允许白名单 |
| `context_digest` | 入模上下文摘要；NULL表示尚未形成入模上下文 | `bytea` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `prompt_version` | 提示词版本；NULL表示未调用生成模型 | `text` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `policy_version` | 调用时策略版本；NULL表示未使用策略生成 | `bigint` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `heartbeat_at` | 最近心跳时间；NULL表示尚未开始生成 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `message_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `message_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `message_uk` | UNIQUE | tenant_id, conversation_id, seq | `UNIQUE (tenant_id, conversation_id, seq)` | 防止同一业务身份重复 |
| `message_state_ck` | CHECK | state | `CHECK (state IN ('PENDING', 'GENERATING', 'COMPLETED', 'FAILED', 'CANCELLED', 'REVOKED'))` | 拒绝非法值或不一致字段组合 |
| `message_role_ck` | CHECK | role | `CHECK (role IN ('USER', 'ASSISTANT'))` | 拒绝非法值或不一致字段组合 |
| `message_seq_nonnegative` | CHECK | seq | `CHECK (seq >= 0)` | 拒绝非法值或不一致字段组合 |
| `message_user_state_ck` | CHECK | role, state, client_request_id | `CHECK (role <> 'USER' OR (state = 'COMPLETED' AND client_request_id IS NULL))` | 拒绝非法值或不一致字段组合 |
| `message_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `message_conversation_id_fk` | FOREIGN KEY | tenant_id, conversation_id | 引用 `conversation(tenant_id, id)`；DELETE CASCADE / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `message_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `message_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `message_uk` | B-tree（约束自动建立） | tenant_id, conversation_id, seq | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `message_active_assistant_uk` | B-tree部分索引 | tenant_id, conversation_id；WHERE role = 'ASSISTANT' AND state IN ('PENDING','GENERATING') | 是 | 同会话最多一个活跃生成 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `message_request_uk` | B-tree部分索引 | tenant_id, conversation_id, client_request_id；WHERE role = 'ASSISTANT' AND client_request_id IS NOT NULL | 是 | 客户端请求重放 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

conversation_id同租户FK；role/state CHECK；pair_id标识问答配对，不是无约束父消息外键。角色相关字段和活跃助手部分唯一约束在DDL中实现。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.message (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  conversation_id uuid NOT NULL,
  seq bigint NOT NULL,
  pair_id uuid NOT NULL,
  role text NOT NULL,
  state text NOT NULL,
  body text,
  client_request_id uuid,
  context_digest bytea,
  prompt_version text,
  policy_version bigint,
  heartbeat_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT message_pk PRIMARY KEY (id),
  CONSTRAINT message_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT message_uk UNIQUE (tenant_id, conversation_id, seq),
  CONSTRAINT message_state_ck CHECK (state IN ('PENDING', 'GENERATING', 'COMPLETED', 'FAILED', 'CANCELLED', 'REVOKED')),
  CONSTRAINT message_role_ck CHECK (role IN ('USER', 'ASSISTANT')),
  CONSTRAINT message_seq_nonnegative CHECK (seq >= 0),
  CONSTRAINT message_user_state_ck CHECK (role <> 'USER' OR (state = 'COMPLETED' AND client_request_id IS NULL))
);
COMMENT ON TABLE public.message IS '消息；保存有序用户消息与助手消息，以及生成状态和配置版本。';
COMMENT ON COLUMN public.message.id IS '记录主键';
COMMENT ON COLUMN public.message.tenant_id IS '所属企业';
COMMENT ON COLUMN public.message.conversation_id IS '对话';
COMMENT ON COLUMN public.message.seq IS '对话内消息序号';
COMMENT ON COLUMN public.message.pair_id IS '问答配对业务UUID';
COMMENT ON COLUMN public.message.role IS '角色';
COMMENT ON COLUMN public.message.state IS '处理或生命周期状态';
COMMENT ON COLUMN public.message.body IS '消息正文';
COMMENT ON COLUMN public.message.client_request_id IS '客户端请求UUID，仅助手消息保存';
COMMENT ON COLUMN public.message.context_digest IS '入模上下文摘要';
COMMENT ON COLUMN public.message.prompt_version IS '提示词版本';
COMMENT ON COLUMN public.message.policy_version IS '调用时策略版本';
COMMENT ON COLUMN public.message.heartbeat_at IS '最近心跳时间';
COMMENT ON COLUMN public.message.created_at IS '记录创建时间';
COMMENT ON COLUMN public.message.updated_at IS '最近修改时间，由应用维护';
CREATE UNIQUE INDEX message_active_assistant_uk ON public.message USING btree (tenant_id, conversation_id) WHERE role = 'ASSISTANT' AND state IN ('PENDING','GENERATING');
CREATE UNIQUE INDEX message_request_uk ON public.message USING btree (tenant_id, conversation_id, client_request_id) WHERE role = 'ASSISTANT' AND client_request_id IS NOT NULL;

ALTER TABLE public.message ADD CONSTRAINT message_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.message ADD CONSTRAINT message_conversation_id_fk FOREIGN KEY (tenant_id, conversation_id) REFERENCES public.conversation (tenant_id, id) ON DELETE CASCADE ON UPDATE RESTRICT;
```

## 7.26 表名：`message_dependency`

**基本信息**

- 中文名称：消息文档依赖。
- 所属业务域与服务：对话与引用；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：记录实际入模文档版本依赖；引用之外的证据也须记录，权限失效时限制整条消息。
- 一条记录代表：消息对一个文档版本的依赖；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | message_dependency_pk、message_dependency_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | message_dependency_tenant_id_uk、message_dependency_uk、message_dependency_tenant_id_fk、message_dependency_message_id_fk、message_dependency_version_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `message_id` | 消息 | `uuid` | 否 | 无数据库默认值；应用显式提供 | message_dependency_uk、message_dependency_message_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `version_id` | 文档版本 | `uuid` | 否 | 无数据库默认值；应用显式提供 | message_dependency_uk、message_dependency_version_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `message_dependency_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `message_dependency_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `message_dependency_uk` | UNIQUE | tenant_id, message_id, version_id | `UNIQUE (tenant_id, message_id, version_id)` | 防止同一业务身份重复 |
| `message_dependency_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `message_dependency_message_id_fk` | FOREIGN KEY | tenant_id, message_id | 引用 `message(tenant_id, id)`；DELETE CASCADE / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `message_dependency_version_id_fk` | FOREIGN KEY | tenant_id, version_id | 引用 `document_version(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `message_dependency_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `message_dependency_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `message_dependency_uk` | B-tree（约束自动建立） | tenant_id, message_id, version_id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `message_dependency_lookup_idx` | B-tree | tenant_id, version_id, message_id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

message_id和version_id均同租户FK RESTRICT；文档正文清理不能级联删除依赖。消息到期清理可删除依赖。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.message_dependency (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  message_id uuid NOT NULL,
  version_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT message_dependency_pk PRIMARY KEY (id),
  CONSTRAINT message_dependency_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT message_dependency_uk UNIQUE (tenant_id, message_id, version_id)
);
COMMENT ON TABLE public.message_dependency IS '消息文档依赖；记录实际入模文档版本依赖；引用之外的证据也须记录，权限失效时限制整条消息。';
COMMENT ON COLUMN public.message_dependency.id IS '记录主键';
COMMENT ON COLUMN public.message_dependency.tenant_id IS '所属企业';
COMMENT ON COLUMN public.message_dependency.message_id IS '消息';
COMMENT ON COLUMN public.message_dependency.version_id IS '文档版本';
COMMENT ON COLUMN public.message_dependency.created_at IS '记录创建时间';
COMMENT ON COLUMN public.message_dependency.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX message_dependency_lookup_idx ON public.message_dependency USING btree (tenant_id, version_id, message_id);

ALTER TABLE public.message_dependency ADD CONSTRAINT message_dependency_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.message_dependency ADD CONSTRAINT message_dependency_message_id_fk FOREIGN KEY (tenant_id, message_id) REFERENCES public.message (tenant_id, id) ON DELETE CASCADE ON UPDATE RESTRICT;
ALTER TABLE public.message_dependency ADD CONSTRAINT message_dependency_version_id_fk FOREIGN KEY (tenant_id, version_id) REFERENCES public.document_version (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.27 表名：`citation`

**基本信息**

- 中文名称：回答引用。
- 所属业务域与服务：对话与引用；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存服务端分配引用ID和出处；内部版本与外部来源恰好选择一种。
- 一条记录代表：一条消息的一个引用编号；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | citation_pk、citation_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | citation_tenant_id_uk、citation_uk、citation_tenant_id_fk、citation_message_id_fk、citation_version_id_fk、citation_external_owner_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `message_id` | 消息 | `uuid` | 否 | 无数据库默认值；应用显式提供 | citation_uk、citation_message_id_fk、citation_external_owner_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `citation_key` | 服务端分配的引用编号 | `text` | 否 | 无数据库默认值；应用显式提供 | citation_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `source_type` | 内部或外部来源类型 | `text` | 否 | 无数据库默认值；应用显式提供 | citation_source_type_ck、citation_source_ck | CHECK (source_type IN ('INTERNAL', 'EXTERNAL'))；CHECK ((source_type = 'INTERNAL' AND version_id IS NOT NULL AND external_source_id IS NULL) OR (source_type = 'EXTERNAL' AND version_id IS NULL AND external_source_id IS NOT NULL)) | 内部；最小权限，日志只允许白名单 |
| `version_id` | 文档版本；NULL表示该任务或引用不使用文档版本 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | citation_source_ck、citation_version_id_fk | CHECK ((source_type = 'INTERNAL' AND version_id IS NOT NULL AND external_source_id IS NULL) OR (source_type = 'EXTERNAL' AND version_id IS NULL AND external_source_id IS NOT NULL)) | 内部；最小权限，日志只允许白名单 |
| `external_source_id` | 外部公开来源；NULL表示内部来源引用 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | citation_source_ck、citation_external_owner_fk | CHECK ((source_type = 'INTERNAL' AND version_id IS NOT NULL AND external_source_id IS NULL) OR (source_type = 'EXTERNAL' AND version_id IS NULL AND external_source_id IS NOT NULL)) | 内部；最小权限，日志只允许白名单 |
| `locator` | 可核验的文档位置 | `jsonb` | 否 | 无数据库默认值；应用显式提供 | citation_locator_object_ck | CHECK (jsonb_typeof(locator) = 'object') | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `citation_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `citation_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `citation_locator_object_ck` | CHECK | locator | `CHECK (jsonb_typeof(locator) = 'object')` | 仅允许JSON对象，详细schema由应用校验 |
| `citation_uk` | UNIQUE | tenant_id, message_id, citation_key | `UNIQUE (tenant_id, message_id, citation_key)` | 防止同一业务身份重复 |
| `citation_source_type_ck` | CHECK | source_type | `CHECK (source_type IN ('INTERNAL', 'EXTERNAL'))` | 拒绝非法值或不一致字段组合 |
| `citation_source_ck` | CHECK | source_type, version_id, external_source_id | `CHECK ((source_type = 'INTERNAL' AND version_id IS NOT NULL AND external_source_id IS NULL) OR (source_type = 'EXTERNAL' AND version_id IS NULL AND external_source_id IS NOT NULL))` | 拒绝非法值或不一致字段组合 |
| `citation_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `citation_message_id_fk` | FOREIGN KEY | tenant_id, message_id | 引用 `message(tenant_id, id)`；DELETE CASCADE / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `citation_version_id_fk` | FOREIGN KEY | tenant_id, version_id | 引用 `document_version(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `citation_external_owner_fk` | FOREIGN KEY | tenant_id, message_id, external_source_id | 引用 `external_source(tenant_id, message_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `citation_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `citation_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `citation_uk` | B-tree（约束自动建立） | tenant_id, message_id, citation_key | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `citation_version_id_idx` | B-tree | tenant_id, version_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `citation_external_owner_idx` | B-tree | tenant_id, message_id, external_source_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

message_id同租户FK；内部version与external_source同租户FK；外部来源还须属于同一message，使用组合外键。消息删除时可级联清理。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。
- `locator`结构示例：`{"page": 1}`。示例为结构说明，不是默认值；DB仅校验object，应用按版本化Pydantic schema校验键、类型和必填项，禁止未知秘密字段。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.citation (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  message_id uuid NOT NULL,
  citation_key text NOT NULL,
  source_type text NOT NULL,
  version_id uuid,
  external_source_id uuid,
  locator jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT citation_pk PRIMARY KEY (id),
  CONSTRAINT citation_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT citation_locator_object_ck CHECK (jsonb_typeof(locator) = 'object'),
  CONSTRAINT citation_uk UNIQUE (tenant_id, message_id, citation_key),
  CONSTRAINT citation_source_type_ck CHECK (source_type IN ('INTERNAL', 'EXTERNAL')),
  CONSTRAINT citation_source_ck CHECK ((source_type = 'INTERNAL' AND version_id IS NOT NULL AND external_source_id IS NULL) OR (source_type = 'EXTERNAL' AND version_id IS NULL AND external_source_id IS NOT NULL))
);
COMMENT ON TABLE public.citation IS '回答引用；保存服务端分配引用ID和出处；内部版本与外部来源恰好选择一种。';
COMMENT ON COLUMN public.citation.id IS '记录主键';
COMMENT ON COLUMN public.citation.tenant_id IS '所属企业';
COMMENT ON COLUMN public.citation.message_id IS '消息';
COMMENT ON COLUMN public.citation.citation_key IS '服务端分配的引用编号';
COMMENT ON COLUMN public.citation.source_type IS '内部或外部来源类型';
COMMENT ON COLUMN public.citation.version_id IS '文档版本';
COMMENT ON COLUMN public.citation.external_source_id IS '外部公开来源';
COMMENT ON COLUMN public.citation.locator IS '可核验的文档位置';
COMMENT ON COLUMN public.citation.created_at IS '记录创建时间';
COMMENT ON COLUMN public.citation.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX citation_version_id_idx ON public.citation USING btree (tenant_id, version_id);
CREATE INDEX citation_external_owner_idx ON public.citation USING btree (tenant_id, message_id, external_source_id);

ALTER TABLE public.citation ADD CONSTRAINT citation_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.citation ADD CONSTRAINT citation_message_id_fk FOREIGN KEY (tenant_id, message_id) REFERENCES public.message (tenant_id, id) ON DELETE CASCADE ON UPDATE RESTRICT;
ALTER TABLE public.citation ADD CONSTRAINT citation_version_id_fk FOREIGN KEY (tenant_id, version_id) REFERENCES public.document_version (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.citation ADD CONSTRAINT citation_external_owner_fk FOREIGN KEY (tenant_id, message_id, external_source_id) REFERENCES public.external_source (tenant_id, message_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.28 表名：`external_source`

**基本信息**

- 中文名称：外部公开来源。
- 所属业务域与服务：对话与引用；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存本条消息使用的外部公开证据；标题和摘要仍按不可信内容处理。
- 一条记录代表：一条消息的一项外部公开证据；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | external_source_pk、external_source_tenant_id_uk、external_source_message_owner_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | external_source_tenant_id_uk、external_source_message_owner_uk、external_source_tenant_id_fk、external_source_message_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `message_id` | 消息 | `uuid` | 否 | 无数据库默认值；应用显式提供 | external_source_message_owner_uk、external_source_message_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `safe_url` | 去除秘密参数的公开HTTP或HTTPS链接 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 敏感；租户授权、传输保护及受控存储 |
| `title` | 外部来源标题 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `fetched_at` | 外部内容获取时间 | `timestamptz` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `excerpt` | 外部证据摘要；NULL表示未保留摘要 | `text` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 敏感；租户授权、传输保护及受控存储 |
| `digest` | 内容或向量产物SHA-256摘要 | `bytea` | 否 | 无数据库默认值；应用显式提供 | external_source_digest_length_ck | CHECK (octet_length(digest) = 32) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `external_source_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `external_source_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `external_source_message_owner_uk` | UNIQUE | tenant_id, message_id, id | `UNIQUE (tenant_id, message_id, id)` | 防止同一业务身份重复 |
| `external_source_digest_length_ck` | CHECK | digest | `CHECK (octet_length(digest) = 32)` | 拒绝非法值或不一致字段组合 |
| `external_source_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `external_source_message_id_fk` | FOREIGN KEY | tenant_id, message_id | 引用 `message(tenant_id, id)`；DELETE CASCADE / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `external_source_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `external_source_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `external_source_message_owner_uk` | B-tree（约束自动建立） | tenant_id, message_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `external_source_lookup_idx` | B-tree | tenant_id, message_id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

message_id同租户FK；safe_url移除凭据和敏感参数，限制协议；摘要随消息到期清理，不当作可执行指令。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.external_source (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  message_id uuid NOT NULL,
  safe_url text NOT NULL,
  title text NOT NULL,
  fetched_at timestamptz NOT NULL,
  excerpt text,
  digest bytea NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT external_source_pk PRIMARY KEY (id),
  CONSTRAINT external_source_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT external_source_message_owner_uk UNIQUE (tenant_id, message_id, id),
  CONSTRAINT external_source_digest_length_ck CHECK (octet_length(digest) = 32)
);
COMMENT ON TABLE public.external_source IS '外部公开来源；保存本条消息使用的外部公开证据；标题和摘要仍按不可信内容处理。';
COMMENT ON COLUMN public.external_source.id IS '记录主键';
COMMENT ON COLUMN public.external_source.tenant_id IS '所属企业';
COMMENT ON COLUMN public.external_source.message_id IS '消息';
COMMENT ON COLUMN public.external_source.safe_url IS '去除秘密参数的公开HTTP或HTTPS链接';
COMMENT ON COLUMN public.external_source.title IS '外部来源标题';
COMMENT ON COLUMN public.external_source.fetched_at IS '外部内容获取时间';
COMMENT ON COLUMN public.external_source.excerpt IS '外部证据摘要';
COMMENT ON COLUMN public.external_source.digest IS '内容或向量产物SHA-256摘要';
COMMENT ON COLUMN public.external_source.created_at IS '记录创建时间';
COMMENT ON COLUMN public.external_source.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX external_source_lookup_idx ON public.external_source USING btree (tenant_id, message_id);

ALTER TABLE public.external_source ADD CONSTRAINT external_source_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.external_source ADD CONSTRAINT external_source_message_id_fk FOREIGN KEY (tenant_id, message_id) REFERENCES public.message (tenant_id, id) ON DELETE CASCADE ON UPDATE RESTRICT;
```

