# 第7章详细表设计：身份与授权

[返回说明书](../DATABASE_DESIGN.md)。字段、约束、索引与候选SQL由同一模型生成。全部属于待评审候选设计；只有4张身份表有现有迁移。SQL分块按表归属展示，完整执行顺序见[schema-review.sql](schema-review.sql)，不得按本页块顺序逐段执行。

## 7.1 表名：`app_user`

**基本信息**

- 中文名称：用户账号。
- 所属业务域与服务：身份与授权；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存全局账号身份；一个账号可以加入多个企业。
- 一条记录代表：一个全局邮箱账号；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：当前已有迁移定义，但候选新增约束尚未迁移验证。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | app_user_pk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `email_norm` | 规范化邮箱 | `text` | 否 | 无数据库默认值；应用显式提供 | app_user_uk | 数据库类型范围；API额外校验长度与业务格式 | 敏感；租户授权、传输保护及受控存储 |
| `display_name` | 用户显示名 | `varchar(100)` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 敏感；租户授权、传输保护及受控存储 |
| `password_hash` | Argon2id密码摘要 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 高敏；仅受控认证/运维代码访问，禁止日志与导出 |
| `status` | 启用或删除状态 | `text` | 否 | 无数据库默认值；应用显式提供 | app_user_status_ck | CHECK (status IN ('ACTIVE', 'DISABLED')) | 内部；最小权限，日志只允许白名单 |
| `password_changed_at` | 最近密码修改时间 | `timestamptz` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 高敏；仅受控认证/运维代码访问，禁止日志与导出 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `app_user_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `app_user_uk` | UNIQUE | email_norm | `UNIQUE (email_norm)` | 防止同一业务身份重复 |
| `app_user_status_ck` | CHECK | status | `CHECK (status IN ('ACTIVE', 'DISABLED'))` | 拒绝非法值或不一致字段组合 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `app_user_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `app_user_uk` | B-tree（约束自动建立） | email_norm | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |

**关联与生命周期**

账号禁用不物理删除；邮箱唯一。密码修改与会话撤销须处于受控事务流程。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.app_user (
  id uuid NOT NULL,
  email_norm text NOT NULL,
  display_name varchar(100) NOT NULL,
  password_hash text NOT NULL,
  status text NOT NULL,
  password_changed_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT app_user_pk PRIMARY KEY (id),
  CONSTRAINT app_user_uk UNIQUE (email_norm),
  CONSTRAINT app_user_status_ck CHECK (status IN ('ACTIVE', 'DISABLED'))
);
COMMENT ON TABLE public.app_user IS '用户账号；保存全局账号身份；一个账号可以加入多个企业。';
COMMENT ON COLUMN public.app_user.id IS '记录主键';
COMMENT ON COLUMN public.app_user.email_norm IS '规范化邮箱';
COMMENT ON COLUMN public.app_user.display_name IS '用户显示名';
COMMENT ON COLUMN public.app_user.password_hash IS 'Argon2id密码摘要';
COMMENT ON COLUMN public.app_user.status IS '启用或删除状态';
COMMENT ON COLUMN public.app_user.password_changed_at IS '最近密码修改时间';
COMMENT ON COLUMN public.app_user.created_at IS '记录创建时间';
COMMENT ON COLUMN public.app_user.updated_at IS '最近修改时间，由应用维护';


```

## 7.2 表名：`session`

**基本信息**

- 中文名称：登录会话。
- 所属业务域与服务：身份与授权；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存一次登录及其有效期；注销撤销会话，密码重设撤销该用户全部会话。
- 一条记录代表：用户的一次登录会话；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：当前已有迁移定义，但候选新增约束尚未迁移验证。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | session_pk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `user_id` | 全局用户 | `uuid` | 否 | 无数据库默认值；应用显式提供 | session_user_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `token_hash` | 不可逆令牌摘要 | `bytea` | 否 | 无数据库默认值；应用显式提供 | session_uk | 数据库类型范围；API额外校验长度与业务格式 | 高敏；仅受控认证/运维代码访问，禁止日志与导出 |
| `csrf_hash` | CSRF秘密摘要 | `bytea` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 高敏；仅受控认证/运维代码访问，禁止日志与导出 |
| `expires_at` | 绝对失效时间 | `timestamptz` | 否 | 无数据库默认值；应用显式提供 | session_expiry_ck | CHECK (idle_expires_at <= expires_at) | 内部；最小权限，日志只允许白名单 |
| `idle_expires_at` | 闲置失效时间 | `timestamptz` | 否 | 无数据库默认值；应用显式提供 | session_expiry_ck | CHECK (idle_expires_at <= expires_at) | 内部；最小权限，日志只允许白名单 |
| `revoked_at` | 撤销时间，NULL表示未撤销 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `session_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `session_uk` | UNIQUE | token_hash | `UNIQUE (token_hash)` | 防止同一业务身份重复 |
| `session_expiry_ck` | CHECK | idle_expires_at, expires_at | `CHECK (idle_expires_at <= expires_at)` | 拒绝非法值或不一致字段组合 |
| `session_user_id_fk` | FOREIGN KEY | user_id | 引用 `app_user(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `session_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `session_uk` | B-tree（约束自动建立） | token_hash | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `session_lookup_idx` | B-tree | user_id, expires_at | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

闲置和绝对期限均须检查；撤销即失效。索引(user_id,expires_at)，过期记录按安全保留规则批量清理。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.session (
  id uuid NOT NULL,
  user_id uuid NOT NULL,
  token_hash bytea NOT NULL,
  csrf_hash bytea NOT NULL,
  expires_at timestamptz NOT NULL,
  idle_expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT session_pk PRIMARY KEY (id),
  CONSTRAINT session_uk UNIQUE (token_hash),
  CONSTRAINT session_expiry_ck CHECK (idle_expires_at <= expires_at)
);
COMMENT ON TABLE public.session IS '登录会话；保存一次登录及其有效期；注销撤销会话，密码重设撤销该用户全部会话。';
COMMENT ON COLUMN public.session.id IS '记录主键';
COMMENT ON COLUMN public.session.user_id IS '全局用户';
COMMENT ON COLUMN public.session.token_hash IS '不可逆令牌摘要';
COMMENT ON COLUMN public.session.csrf_hash IS 'CSRF秘密摘要';
COMMENT ON COLUMN public.session.expires_at IS '绝对失效时间';
COMMENT ON COLUMN public.session.idle_expires_at IS '闲置失效时间';
COMMENT ON COLUMN public.session.revoked_at IS '撤销时间，NULL表示未撤销';
COMMENT ON COLUMN public.session.created_at IS '记录创建时间';
COMMENT ON COLUMN public.session.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX session_lookup_idx ON public.session USING btree (user_id, expires_at);

ALTER TABLE public.session ADD CONSTRAINT session_user_id_fk FOREIGN KEY (user_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.3 表名：`platform_role`

**基本信息**

- 中文名称：平台角色。
- 所属业务域与服务：身份与授权；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存平台级职责，与企业ADMIN和知识库授权分离；不自动授予租户正文访问权限。
- 一条记录代表：用户的一项平台角色；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | platform_role_pk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `user_id` | 全局用户 | `uuid` | 否 | 无数据库默认值；应用显式提供 | platform_role_uk、platform_role_user_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `role` | 角色 | `text` | 否 | 无数据库默认值；应用显式提供 | platform_role_uk、platform_role_role_ck | CHECK (role IN ('PLATFORM_ADMIN', 'OPERATOR', 'SECURITY_APPROVER')) | 内部；最小权限，日志只允许白名单 |
| `mfa_secret_ref` | 第二因素秘密的受控存储引用；NULL表示未产生该项数据，须按状态校验 | `text` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 高敏；仅受控认证/运维代码访问，禁止日志与导出 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `platform_role_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `platform_role_uk` | UNIQUE | user_id, role | `UNIQUE (user_id, role)` | 防止同一业务身份重复 |
| `platform_role_role_ck` | CHECK | role | `CHECK (role IN ('PLATFORM_ADMIN', 'OPERATOR', 'SECURITY_APPROVER'))` | 拒绝非法值或不一致字段组合 |
| `platform_role_user_id_fk` | FOREIGN KEY | user_id | 引用 `app_user(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `platform_role_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `platform_role_uk` | B-tree（约束自动建立） | user_id, role | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |

**关联与生命周期**

同用户可有多角色；删除角色立即影响平台鉴权，敏感操作重新检查MFA状态。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.platform_role (
  id uuid NOT NULL,
  user_id uuid NOT NULL,
  role text NOT NULL,
  mfa_secret_ref text,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT platform_role_pk PRIMARY KEY (id),
  CONSTRAINT platform_role_uk UNIQUE (user_id, role),
  CONSTRAINT platform_role_role_ck CHECK (role IN ('PLATFORM_ADMIN', 'OPERATOR', 'SECURITY_APPROVER'))
);
COMMENT ON TABLE public.platform_role IS '平台角色；保存平台级职责，与企业ADMIN和知识库授权分离；不自动授予租户正文访问权限。';
COMMENT ON COLUMN public.platform_role.id IS '记录主键';
COMMENT ON COLUMN public.platform_role.user_id IS '全局用户';
COMMENT ON COLUMN public.platform_role.role IS '角色';
COMMENT ON COLUMN public.platform_role.mfa_secret_ref IS '第二因素秘密的受控存储引用';
COMMENT ON COLUMN public.platform_role.created_at IS '记录创建时间';
COMMENT ON COLUMN public.platform_role.updated_at IS '最近修改时间，由应用维护';

ALTER TABLE public.platform_role ADD CONSTRAINT platform_role_user_id_fk FOREIGN KEY (user_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.4 表名：`tenant`

**基本信息**

- 中文名称：企业。
- 所属业务域与服务：身份与授权；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：保存企业隔离边界；禁用后拒绝该企业的所有业务内容访问。
- 一条记录代表：一家独立企业；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：当前已有迁移定义，但候选新增约束尚未迁移验证。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | tenant_pk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `name` | 显示名称 | `varchar(200)` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `status` | 启用或删除状态 | `text` | 否 | 无数据库默认值；应用显式提供 | tenant_status_ck | CHECK (status IN ('ACTIVE', 'DISABLED')) | 内部；最小权限，日志只允许白名单 |
| `auth_revision` | 企业授权修订号 | `bigint` | 否 | 数据库 0 | tenant_auth_revision_nonnegative | CHECK (auth_revision >= 0) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `tenant_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `tenant_status_ck` | CHECK | status | `CHECK (status IN ('ACTIVE', 'DISABLED'))` | 拒绝非法值或不一致字段组合 |
| `tenant_auth_revision_nonnegative` | CHECK | auth_revision | `CHECK (auth_revision >= 0)` | 拒绝非法值或不一致字段组合 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `tenant_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |

**关联与生命周期**

auth_revision非负；授权相关变更事务内推进修订号。企业禁用不级联清空数据。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.tenant (
  id uuid NOT NULL,
  name varchar(200) NOT NULL,
  status text NOT NULL,
  auth_revision bigint NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT tenant_pk PRIMARY KEY (id),
  CONSTRAINT tenant_status_ck CHECK (status IN ('ACTIVE', 'DISABLED')),
  CONSTRAINT tenant_auth_revision_nonnegative CHECK (auth_revision >= 0)
);
COMMENT ON TABLE public.tenant IS '企业；保存企业隔离边界；禁用后拒绝该企业的所有业务内容访问。';
COMMENT ON COLUMN public.tenant.id IS '记录主键';
COMMENT ON COLUMN public.tenant.name IS '显示名称';
COMMENT ON COLUMN public.tenant.status IS '启用或删除状态';
COMMENT ON COLUMN public.tenant.auth_revision IS '企业授权修订号';
COMMENT ON COLUMN public.tenant.created_at IS '记录创建时间';
COMMENT ON COLUMN public.tenant.updated_at IS '最近修改时间，由应用维护';


```

## 7.5 表名：`membership`

**基本信息**

- 中文名称：企业成员。
- 所属业务域与服务：身份与授权；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：连接账号与企业；同一账号在不同企业可以有不同角色和启用状态。
- 一条记录代表：一个用户在一家企业中的成员身份；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：当前已有迁移定义，但候选新增约束尚未迁移验证。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | membership_pk、membership_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | membership_tenant_id_uk、membership_uk、membership_tenant_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `user_id` | 全局用户 | `uuid` | 否 | 无数据库默认值；应用显式提供 | membership_uk、membership_user_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `role` | 角色 | `text` | 否 | 无数据库默认值；应用显式提供 | membership_role_ck | CHECK (role IN ('ADMIN', 'MEMBER')) | 内部；最小权限，日志只允许白名单 |
| `status` | 启用或删除状态 | `text` | 否 | 无数据库默认值；应用显式提供 | membership_status_ck | CHECK (status IN ('ACTIVE', 'DISABLED')) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `membership_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `membership_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `membership_uk` | UNIQUE | tenant_id, user_id | `UNIQUE (tenant_id, user_id)` | 防止同一业务身份重复 |
| `membership_status_ck` | CHECK | status | `CHECK (status IN ('ACTIVE', 'DISABLED'))` | 拒绝非法值或不一致字段组合 |
| `membership_role_ck` | CHECK | role | `CHECK (role IN ('ADMIN', 'MEMBER'))` | 拒绝非法值或不一致字段组合 |
| `membership_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `membership_user_id_fk` | FOREIGN KEY | user_id | 引用 `app_user(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `membership_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `membership_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `membership_uk` | B-tree（约束自动建立） | tenant_id, user_id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `membership_user_id_idx` | B-tree | user_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

最后有效ADMIN不可直接移除；锁tenant检查。禁用不删除历史消息、任务及审计。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.membership (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  user_id uuid NOT NULL,
  role text NOT NULL,
  status text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT membership_pk PRIMARY KEY (id),
  CONSTRAINT membership_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT membership_uk UNIQUE (tenant_id, user_id),
  CONSTRAINT membership_status_ck CHECK (status IN ('ACTIVE', 'DISABLED')),
  CONSTRAINT membership_role_ck CHECK (role IN ('ADMIN', 'MEMBER'))
);
COMMENT ON TABLE public.membership IS '企业成员；连接账号与企业；同一账号在不同企业可以有不同角色和启用状态。';
COMMENT ON COLUMN public.membership.id IS '记录主键';
COMMENT ON COLUMN public.membership.tenant_id IS '所属企业';
COMMENT ON COLUMN public.membership.user_id IS '全局用户';
COMMENT ON COLUMN public.membership.role IS '角色';
COMMENT ON COLUMN public.membership.status IS '启用或删除状态';
COMMENT ON COLUMN public.membership.created_at IS '记录创建时间';
COMMENT ON COLUMN public.membership.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX membership_user_id_idx ON public.membership USING btree (user_id);

ALTER TABLE public.membership ADD CONSTRAINT membership_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.membership ADD CONSTRAINT membership_user_id_fk FOREIGN KEY (user_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.6 表名：`invitation`

**基本信息**

- 中文名称：邀请及密码重设凭证。
- 所属业务域与服务：身份与授权；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：支持邀请入企与密码重设；令牌只存摘要、限时且单次消费。
- 一条记录代表：某邮箱的一次入企或重设凭证；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | invitation_pk、invitation_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | invitation_tenant_id_uk、invitation_tenant_id_fk、invitation_issuer_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `email_norm` | 规范化邮箱 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 敏感；租户授权、传输保护及受控存储 |
| `role` | 角色 | `text` | 否 | 无数据库默认值；应用显式提供 | invitation_role_ck | CHECK (role IN ('ADMIN', 'MEMBER')) | 内部；最小权限，日志只允许白名单 |
| `token_hash` | 不可逆令牌摘要 | `bytea` | 否 | 无数据库默认值；应用显式提供 | invitation_uk | 数据库类型范围；API额外校验长度与业务格式 | 高敏；仅受控认证/运维代码访问，禁止日志与导出 |
| `expires_at` | 绝对失效时间 | `timestamptz` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `accepted_at` | 邀请接受时间；NULL表示尚未接受 | `timestamptz` | 是 | 无数据库默认值；应用显式提供或NULL | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `purpose` | 凭证用途 | `text` | 否 | 无数据库默认值；应用显式提供 | invitation_purpose_ck、invitation_reset_user_ck | CHECK (purpose IN ('JOIN', 'RESET'))；CHECK ((purpose = 'RESET' AND user_id IS NOT NULL) OR (purpose = 'JOIN' AND user_id IS NULL)) | 内部；最小权限，日志只允许白名单 |
| `issuer_id` | 企业成员邀请者；NULL表示平台发起邀请 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | invitation_issuer_ck、invitation_issuer_id_fk | CHECK ((issuer_id IS NULL) <> (platform_issuer_user_id IS NULL)) | 内部；最小权限，日志只允许白名单 |
| `user_id` | 全局用户；NULL表示JOIN不绑定重设账号 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | invitation_reset_user_ck、invitation_user_id_fk | CHECK ((purpose = 'RESET' AND user_id IS NOT NULL) OR (purpose = 'JOIN' AND user_id IS NULL)) | 内部；最小权限，日志只允许白名单 |
| `platform_issuer_user_id` | 平台账号邀请者；NULL表示企业成员发起邀请 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | invitation_issuer_ck、invitation_platform_issuer_user_id_fk | CHECK ((issuer_id IS NULL) <> (platform_issuer_user_id IS NULL)) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `invitation_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `invitation_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `invitation_uk` | UNIQUE | token_hash | `UNIQUE (token_hash)` | 防止同一业务身份重复 |
| `invitation_purpose_ck` | CHECK | purpose | `CHECK (purpose IN ('JOIN', 'RESET'))` | 拒绝非法值或不一致字段组合 |
| `invitation_role_ck` | CHECK | role | `CHECK (role IN ('ADMIN', 'MEMBER'))` | 拒绝非法值或不一致字段组合 |
| `invitation_issuer_ck` | CHECK | issuer_id, platform_issuer_user_id | `CHECK ((issuer_id IS NULL) <> (platform_issuer_user_id IS NULL))` | 拒绝非法值或不一致字段组合 |
| `invitation_reset_user_ck` | CHECK | purpose, user_id | `CHECK ((purpose = 'RESET' AND user_id IS NOT NULL) OR (purpose = 'JOIN' AND user_id IS NULL))` | 拒绝非法值或不一致字段组合 |
| `invitation_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `invitation_issuer_id_fk` | FOREIGN KEY | tenant_id, issuer_id | 引用 `membership(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `invitation_platform_issuer_user_id_fk` | FOREIGN KEY | platform_issuer_user_id | 引用 `app_user(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `invitation_user_id_fk` | FOREIGN KEY | user_id | 引用 `app_user(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `invitation_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `invitation_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `invitation_uk` | B-tree（约束自动建立） | token_hash | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `invitation_lookup_idx` | B-tree | tenant_id, email_norm | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `invitation_issuer_id_idx` | B-tree | tenant_id, issuer_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `invitation_platform_issuer_user_id_idx` | B-tree | platform_issuer_user_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `invitation_user_id_idx` | B-tree | user_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

JOIN创建成员与消费凭证同事务；RESET绑定用户且不修改邮箱。已有账号须先登录且邮箱匹配。过期默认24小时，重发撤销旧凭证。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.invitation (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  email_norm text NOT NULL,
  role text NOT NULL,
  token_hash bytea NOT NULL,
  expires_at timestamptz NOT NULL,
  accepted_at timestamptz,
  purpose text NOT NULL,
  issuer_id uuid,
  user_id uuid,
  platform_issuer_user_id uuid,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT invitation_pk PRIMARY KEY (id),
  CONSTRAINT invitation_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT invitation_uk UNIQUE (token_hash),
  CONSTRAINT invitation_purpose_ck CHECK (purpose IN ('JOIN', 'RESET')),
  CONSTRAINT invitation_role_ck CHECK (role IN ('ADMIN', 'MEMBER')),
  CONSTRAINT invitation_issuer_ck CHECK ((issuer_id IS NULL) <> (platform_issuer_user_id IS NULL)),
  CONSTRAINT invitation_reset_user_ck CHECK ((purpose = 'RESET' AND user_id IS NOT NULL) OR (purpose = 'JOIN' AND user_id IS NULL))
);
COMMENT ON TABLE public.invitation IS '邀请及密码重设凭证；支持邀请入企与密码重设；令牌只存摘要、限时且单次消费。';
COMMENT ON COLUMN public.invitation.id IS '记录主键';
COMMENT ON COLUMN public.invitation.tenant_id IS '所属企业';
COMMENT ON COLUMN public.invitation.email_norm IS '规范化邮箱';
COMMENT ON COLUMN public.invitation.role IS '角色';
COMMENT ON COLUMN public.invitation.token_hash IS '不可逆令牌摘要';
COMMENT ON COLUMN public.invitation.expires_at IS '绝对失效时间';
COMMENT ON COLUMN public.invitation.accepted_at IS '邀请接受时间';
COMMENT ON COLUMN public.invitation.purpose IS '凭证用途';
COMMENT ON COLUMN public.invitation.issuer_id IS '企业成员邀请者';
COMMENT ON COLUMN public.invitation.user_id IS '全局用户';
COMMENT ON COLUMN public.invitation.platform_issuer_user_id IS '平台账号邀请者';
COMMENT ON COLUMN public.invitation.created_at IS '记录创建时间';
COMMENT ON COLUMN public.invitation.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX invitation_lookup_idx ON public.invitation USING btree (tenant_id, email_norm);
CREATE INDEX invitation_issuer_id_idx ON public.invitation USING btree (tenant_id, issuer_id);
CREATE INDEX invitation_platform_issuer_user_id_idx ON public.invitation USING btree (platform_issuer_user_id);
CREATE INDEX invitation_user_id_idx ON public.invitation USING btree (user_id);

ALTER TABLE public.invitation ADD CONSTRAINT invitation_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.invitation ADD CONSTRAINT invitation_issuer_id_fk FOREIGN KEY (tenant_id, issuer_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.invitation ADD CONSTRAINT invitation_platform_issuer_user_id_fk FOREIGN KEY (platform_issuer_user_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.invitation ADD CONSTRAINT invitation_user_id_fk FOREIGN KEY (user_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.7 表名：`department`

**基本信息**

- 中文名称：部门。
- 所属业务域与服务：身份与授权；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：组织成员的授权分组；首期为平面部门，不隐含父子继承权限。
- 一条记录代表：企业中的一个平面部门；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | department_pk、department_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | department_tenant_id_uk、department_tenant_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `name` | 显示名称 | `varchar(200)` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `status` | 启用或删除状态 | `text` | 否 | 无数据库默认值；应用显式提供 | department_status_ck | CHECK (status IN ('ACTIVE', 'DELETED')) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `department_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `department_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `department_status_ck` | CHECK | status | `CHECK (status IN ('ACTIVE', 'DELETED'))` | 拒绝非法值或不一致字段组合 |
| `department_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `department_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `department_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `department_active_name_uk` | B-tree部分索引 | tenant_id, name；WHERE status = 'ACTIVE' | 是 | 同企业未删除部门名称去重 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

删除部门时删除授权和成员关系、解除知识库管理部门关联，并在同事务推进修订号。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.department (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  name varchar(200) NOT NULL,
  status text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT department_pk PRIMARY KEY (id),
  CONSTRAINT department_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT department_status_ck CHECK (status IN ('ACTIVE', 'DELETED'))
);
COMMENT ON TABLE public.department IS '部门；组织成员的授权分组；首期为平面部门，不隐含父子继承权限。';
COMMENT ON COLUMN public.department.id IS '记录主键';
COMMENT ON COLUMN public.department.tenant_id IS '所属企业';
COMMENT ON COLUMN public.department.name IS '显示名称';
COMMENT ON COLUMN public.department.status IS '启用或删除状态';
COMMENT ON COLUMN public.department.created_at IS '记录创建时间';
COMMENT ON COLUMN public.department.updated_at IS '最近修改时间，由应用维护';
CREATE UNIQUE INDEX department_active_name_uk ON public.department USING btree (tenant_id, name) WHERE status = 'ACTIVE';

ALTER TABLE public.department ADD CONSTRAINT department_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.8 表名：`department_member`

**基本信息**

- 中文名称：部门成员关系。
- 所属业务域与服务：身份与授权；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：表达成员与部门的多对多关系；部门关系本身不直接授予知识库权限。
- 一条记录代表：成员加入一个部门的关系；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | department_member_pk、department_member_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | department_member_tenant_id_uk、department_member_uk、department_member_tenant_id_fk、department_member_department_id_fk、department_member_membership_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `department_id` | 部门 | `uuid` | 否 | 无数据库默认值；应用显式提供 | department_member_uk、department_member_department_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `membership_id` | 企业成员 | `uuid` | 否 | 无数据库默认值；应用显式提供 | department_member_uk、department_member_membership_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `department_member_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `department_member_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `department_member_uk` | UNIQUE | tenant_id, department_id, membership_id | `UNIQUE (tenant_id, department_id, membership_id)` | 防止同一业务身份重复 |
| `department_member_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `department_member_department_id_fk` | FOREIGN KEY | tenant_id, department_id | 引用 `department(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `department_member_membership_id_fk` | FOREIGN KEY | tenant_id, membership_id | 引用 `membership(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `department_member_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `department_member_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `department_member_uk` | B-tree（约束自动建立） | tenant_id, department_id, membership_id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `department_member_lookup_idx` | B-tree | tenant_id, membership_id, department_id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

成员与部门均同租户；按membership_id和department_id建立反向查询索引，重复加入不得重复记录。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.department_member (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  department_id uuid NOT NULL,
  membership_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT department_member_pk PRIMARY KEY (id),
  CONSTRAINT department_member_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT department_member_uk UNIQUE (tenant_id, department_id, membership_id)
);
COMMENT ON TABLE public.department_member IS '部门成员关系；表达成员与部门的多对多关系；部门关系本身不直接授予知识库权限。';
COMMENT ON COLUMN public.department_member.id IS '记录主键';
COMMENT ON COLUMN public.department_member.tenant_id IS '所属企业';
COMMENT ON COLUMN public.department_member.department_id IS '部门';
COMMENT ON COLUMN public.department_member.membership_id IS '企业成员';
COMMENT ON COLUMN public.department_member.created_at IS '记录创建时间';
COMMENT ON COLUMN public.department_member.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX department_member_lookup_idx ON public.department_member USING btree (tenant_id, membership_id, department_id);

ALTER TABLE public.department_member ADD CONSTRAINT department_member_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.department_member ADD CONSTRAINT department_member_department_id_fk FOREIGN KEY (tenant_id, department_id) REFERENCES public.department (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.department_member ADD CONSTRAINT department_member_membership_id_fk FOREIGN KEY (tenant_id, membership_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.9 表名：`knowledge_base`

**基本信息**

- 中文名称：知识库。
- 所属业务域与服务：身份与授权；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：组织文档并作为READ/WRITE/MANAGE授权单位；创建时须指定有效管理者。
- 一条记录代表：企业中的一个知识库；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | knowledge_base_pk、knowledge_base_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | knowledge_base_tenant_id_uk、knowledge_base_tenant_id_fk、knowledge_base_management_department_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `name` | 显示名称 | `varchar(200)` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `description` | 知识库说明 | `text` | 否 | 无数据库默认值；应用显式提供 | NOT NULL或类型约束 | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `management_department_id` | 管理归属部门，不自动授予权限；NULL表示未指定管理部门 | `uuid` | 是 | 无数据库默认值；应用显式提供或NULL | knowledge_base_management_department_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `state` | 处理或生命周期状态 | `text` | 否 | 无数据库默认值；应用显式提供 | knowledge_base_state_ck | CHECK (state IN ('ACTIVE', 'DELETING', 'CLEANUP_FAILED', 'DELETED')) | 内部；最小权限，日志只允许白名单 |
| `permission_version` | 知识库授权版本 | `bigint` | 否 | 无数据库默认值；应用显式提供 | knowledge_base_permission_version_nonnegative | CHECK (permission_version >= 0) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `knowledge_base_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `knowledge_base_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `knowledge_base_state_ck` | CHECK | state | `CHECK (state IN ('ACTIVE', 'DELETING', 'CLEANUP_FAILED', 'DELETED'))` | 拒绝非法值或不一致字段组合 |
| `knowledge_base_permission_version_nonnegative` | CHECK | permission_version | `CHECK (permission_version >= 0)` | 拒绝非法值或不一致字段组合 |
| `knowledge_base_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `knowledge_base_management_department_id_fk` | FOREIGN KEY | tenant_id, management_department_id | 引用 `department(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `knowledge_base_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `knowledge_base_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `knowledge_base_lookup_idx` | B-tree | tenant_id, state, created_at, id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |
| `knowledge_base_management_department_id_idx` | B-tree | tenant_id, management_department_id | 否 | 关联连接及父记录删除完整性检查 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

删除先置DELETING并撤销读取，再后台分页清理；最后有效管理者检查须锁tenant→kb。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.knowledge_base (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  name varchar(200) NOT NULL,
  description text NOT NULL,
  management_department_id uuid,
  state text NOT NULL,
  permission_version bigint NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT knowledge_base_pk PRIMARY KEY (id),
  CONSTRAINT knowledge_base_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT knowledge_base_state_ck CHECK (state IN ('ACTIVE', 'DELETING', 'CLEANUP_FAILED', 'DELETED')),
  CONSTRAINT knowledge_base_permission_version_nonnegative CHECK (permission_version >= 0)
);
COMMENT ON TABLE public.knowledge_base IS '知识库；组织文档并作为READ/WRITE/MANAGE授权单位；创建时须指定有效管理者。';
COMMENT ON COLUMN public.knowledge_base.id IS '记录主键';
COMMENT ON COLUMN public.knowledge_base.tenant_id IS '所属企业';
COMMENT ON COLUMN public.knowledge_base.name IS '显示名称';
COMMENT ON COLUMN public.knowledge_base.description IS '知识库说明';
COMMENT ON COLUMN public.knowledge_base.management_department_id IS '管理归属部门，不自动授予权限';
COMMENT ON COLUMN public.knowledge_base.state IS '处理或生命周期状态';
COMMENT ON COLUMN public.knowledge_base.permission_version IS '知识库授权版本';
COMMENT ON COLUMN public.knowledge_base.created_at IS '记录创建时间';
COMMENT ON COLUMN public.knowledge_base.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX knowledge_base_lookup_idx ON public.knowledge_base USING btree (tenant_id, state, created_at, id);
CREATE INDEX knowledge_base_management_department_id_idx ON public.knowledge_base USING btree (tenant_id, management_department_id);

ALTER TABLE public.knowledge_base ADD CONSTRAINT knowledge_base_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.knowledge_base ADD CONSTRAINT knowledge_base_management_department_id_fk FOREIGN KEY (tenant_id, management_department_id) REFERENCES public.department (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.10 表名：`member_grant`

**基本信息**

- 中文名称：成员知识库授权。
- 所属业务域与服务：身份与授权；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：表达直接授予企业成员的知识库能力；与有效部门授权取并集。
- 一条记录代表：给成员授予的一项知识库能力；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | member_grant_pk、member_grant_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | member_grant_tenant_id_uk、member_grant_uk、member_grant_tenant_id_fk、member_grant_kb_id_fk、member_grant_membership_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `kb_id` | 知识库 | `uuid` | 否 | 无数据库默认值；应用显式提供 | member_grant_uk、member_grant_kb_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `membership_id` | 企业成员 | `uuid` | 否 | 无数据库默认值；应用显式提供 | member_grant_uk、member_grant_membership_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `capability` | 读取、写入或管理能力 | `text` | 否 | 无数据库默认值；应用显式提供 | member_grant_uk、member_grant_capability_ck | CHECK (capability IN ('READ', 'WRITE', 'MANAGE')) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `member_grant_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `member_grant_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `member_grant_uk` | UNIQUE | tenant_id, kb_id, membership_id, capability | `UNIQUE (tenant_id, kb_id, membership_id, capability)` | 防止同一业务身份重复 |
| `member_grant_capability_ck` | CHECK | capability | `CHECK (capability IN ('READ', 'WRITE', 'MANAGE'))` | 拒绝非法值或不一致字段组合 |
| `member_grant_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `member_grant_kb_id_fk` | FOREIGN KEY | tenant_id, kb_id | 引用 `knowledge_base(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `member_grant_membership_id_fk` | FOREIGN KEY | tenant_id, membership_id | 引用 `membership(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `member_grant_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `member_grant_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `member_grant_uk` | B-tree（约束自动建立） | tenant_id, kb_id, membership_id, capability | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `member_grant_lookup_idx` | B-tree | tenant_id, membership_id, kb_id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

capability CHECK READ/WRITE/MANAGE；授权主体必须是同租户成员；授权修改推进修订号。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.member_grant (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  kb_id uuid NOT NULL,
  membership_id uuid NOT NULL,
  capability text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT member_grant_pk PRIMARY KEY (id),
  CONSTRAINT member_grant_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT member_grant_uk UNIQUE (tenant_id, kb_id, membership_id, capability),
  CONSTRAINT member_grant_capability_ck CHECK (capability IN ('READ', 'WRITE', 'MANAGE'))
);
COMMENT ON TABLE public.member_grant IS '成员知识库授权；表达直接授予企业成员的知识库能力；与有效部门授权取并集。';
COMMENT ON COLUMN public.member_grant.id IS '记录主键';
COMMENT ON COLUMN public.member_grant.tenant_id IS '所属企业';
COMMENT ON COLUMN public.member_grant.kb_id IS '知识库';
COMMENT ON COLUMN public.member_grant.membership_id IS '企业成员';
COMMENT ON COLUMN public.member_grant.capability IS '读取、写入或管理能力';
COMMENT ON COLUMN public.member_grant.created_at IS '记录创建时间';
COMMENT ON COLUMN public.member_grant.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX member_grant_lookup_idx ON public.member_grant USING btree (tenant_id, membership_id, kb_id);

ALTER TABLE public.member_grant ADD CONSTRAINT member_grant_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.member_grant ADD CONSTRAINT member_grant_kb_id_fk FOREIGN KEY (tenant_id, kb_id) REFERENCES public.knowledge_base (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.member_grant ADD CONSTRAINT member_grant_membership_id_fk FOREIGN KEY (tenant_id, membership_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

## 7.11 表名：`department_grant`

**基本信息**

- 中文名称：部门知识库授权。
- 所属业务域与服务：身份与授权；FastAPI模块化单体持有，Worker按任务访问。
- 表用途：表达授予部门的知识库能力；查询时关联当前有效成员及部门关系。
- 一条记录代表：给部门授予的一项知识库能力；唯一业务身份见下方UNIQUE及部分唯一索引。
- 主要读写场景：API或受控管理/清理命令写入；查询场景见索引表。
- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。
- 实施状态：建议设计，未实现迁移。

**字段定义**

| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |
|---|---|---|---|---|---|---|---|
| `id` | 记录主键 | `uuid` | 否 | 应用生成UUID；数据库无默认值 | department_grant_pk、department_grant_tenant_id_uk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `tenant_id` | 所属企业 | `uuid` | 否 | 无数据库默认值；应用显式提供 | department_grant_tenant_id_uk、department_grant_uk、department_grant_tenant_id_fk、department_grant_kb_id_fk、department_grant_department_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `kb_id` | 知识库 | `uuid` | 否 | 无数据库默认值；应用显式提供 | department_grant_uk、department_grant_kb_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `department_id` | 部门 | `uuid` | 否 | 无数据库默认值；应用显式提供 | department_grant_uk、department_grant_department_id_fk | 数据库类型范围；API额外校验长度与业务格式 | 内部；最小权限，日志只允许白名单 |
| `capability` | 读取、写入或管理能力 | `text` | 否 | 无数据库默认值；应用显式提供 | department_grant_uk、department_grant_capability_ck | CHECK (capability IN ('READ', 'WRITE', 'MANAGE')) | 内部；最小权限，日志只允许白名单 |
| `created_at` | 记录创建时间 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |
| `updated_at` | 最近修改时间，由应用维护 | `timestamptz` | 否 | 数据库 CURRENT_TIMESTAMP | NOT NULL或类型约束 | UTC时间点；展示转用户时区 | 内部；最小权限，日志只允许白名单 |

**约束定义**

| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |
|---|---|---|---|---|
| `department_grant_pk` | PRIMARY KEY | id | `PRIMARY KEY (id)` | 服务端UUID标识一条记录 |
| `department_grant_tenant_id_uk` | UNIQUE | tenant_id, id | `UNIQUE (tenant_id, id)` | 防止同一业务身份重复 |
| `department_grant_uk` | UNIQUE | tenant_id, kb_id, department_id, capability | `UNIQUE (tenant_id, kb_id, department_id, capability)` | 防止同一业务身份重复 |
| `department_grant_capability_ck` | CHECK | capability | `CHECK (capability IN ('READ', 'WRITE', 'MANAGE'))` | 拒绝非法值或不一致字段组合 |
| `department_grant_tenant_id_fk` | FOREIGN KEY | tenant_id | 引用 `tenant(id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `department_grant_kb_id_fk` | FOREIGN KEY | tenant_id, kb_id | 引用 `knowledge_base(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |
| `department_grant_department_id_fk` | FOREIGN KEY | tenant_id, department_id | 引用 `department(tenant_id, id)`；DELETE RESTRICT / UPDATE RESTRICT | 保证存在性与租户/业务归属，不代替鉴权 |

**索引定义**

| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |
|---|---|---|---|---|---|
| `department_grant_pk` | B-tree（约束自动建立） | id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `department_grant_tenant_id_uk` | B-tree（约束自动建立） | tenant_id, id | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `department_grant_uk` | B-tree（约束自动建立） | tenant_id, kb_id, department_id, capability | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |
| `department_grant_lookup_idx` | B-tree | tenant_id, department_id, kb_id | 否 | 按归属、状态或业务键查询 | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |

**关联与生命周期**

capability CHECK READ/WRITE/MANAGE；授权不能跨租户；部门停用/删除使授权不再有效。

全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。

**业务规则**

- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。
- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。
- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。

**DDL（候选，未执行）**

```sql
CREATE TABLE public.department_grant (
  id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  kb_id uuid NOT NULL,
  department_id uuid NOT NULL,
  capability text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT department_grant_pk PRIMARY KEY (id),
  CONSTRAINT department_grant_tenant_id_uk UNIQUE (tenant_id, id),
  CONSTRAINT department_grant_uk UNIQUE (tenant_id, kb_id, department_id, capability),
  CONSTRAINT department_grant_capability_ck CHECK (capability IN ('READ', 'WRITE', 'MANAGE'))
);
COMMENT ON TABLE public.department_grant IS '部门知识库授权；表达授予部门的知识库能力；查询时关联当前有效成员及部门关系。';
COMMENT ON COLUMN public.department_grant.id IS '记录主键';
COMMENT ON COLUMN public.department_grant.tenant_id IS '所属企业';
COMMENT ON COLUMN public.department_grant.kb_id IS '知识库';
COMMENT ON COLUMN public.department_grant.department_id IS '部门';
COMMENT ON COLUMN public.department_grant.capability IS '读取、写入或管理能力';
COMMENT ON COLUMN public.department_grant.created_at IS '记录创建时间';
COMMENT ON COLUMN public.department_grant.updated_at IS '最近修改时间，由应用维护';
CREATE INDEX department_grant_lookup_idx ON public.department_grant USING btree (tenant_id, department_id, kb_id);

ALTER TABLE public.department_grant ADD CONSTRAINT department_grant_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.department_grant ADD CONSTRAINT department_grant_kb_id_fk FOREIGN KEY (tenant_id, kb_id) REFERENCES public.knowledge_base (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.department_grant ADD CONSTRAINT department_grant_department_id_fk FOREIGN KEY (tenant_id, department_id) REFERENCES public.department (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
```

