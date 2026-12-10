-- REVIEW CANDIDATE ONLY. Empty isolated database only; NOT an incremental migration.
BEGIN;
SET LOCAL search_path = public, pg_catalog;
CREATE EXTENSION IF NOT EXISTS vector;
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

-- Add FKs after every referenced table and candidate key exists.
ALTER TABLE public.session ADD CONSTRAINT session_user_id_fk FOREIGN KEY (user_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.platform_role ADD CONSTRAINT platform_role_user_id_fk FOREIGN KEY (user_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.membership ADD CONSTRAINT membership_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.membership ADD CONSTRAINT membership_user_id_fk FOREIGN KEY (user_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.invitation ADD CONSTRAINT invitation_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.invitation ADD CONSTRAINT invitation_issuer_id_fk FOREIGN KEY (tenant_id, issuer_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.invitation ADD CONSTRAINT invitation_platform_issuer_user_id_fk FOREIGN KEY (platform_issuer_user_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.invitation ADD CONSTRAINT invitation_user_id_fk FOREIGN KEY (user_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.department ADD CONSTRAINT department_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.department_member ADD CONSTRAINT department_member_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.department_member ADD CONSTRAINT department_member_department_id_fk FOREIGN KEY (tenant_id, department_id) REFERENCES public.department (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.department_member ADD CONSTRAINT department_member_membership_id_fk FOREIGN KEY (tenant_id, membership_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.knowledge_base ADD CONSTRAINT knowledge_base_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.knowledge_base ADD CONSTRAINT knowledge_base_management_department_id_fk FOREIGN KEY (tenant_id, management_department_id) REFERENCES public.department (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.member_grant ADD CONSTRAINT member_grant_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.member_grant ADD CONSTRAINT member_grant_kb_id_fk FOREIGN KEY (tenant_id, kb_id) REFERENCES public.knowledge_base (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.member_grant ADD CONSTRAINT member_grant_membership_id_fk FOREIGN KEY (tenant_id, membership_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.department_grant ADD CONSTRAINT department_grant_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.department_grant ADD CONSTRAINT department_grant_kb_id_fk FOREIGN KEY (tenant_id, kb_id) REFERENCES public.knowledge_base (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.department_grant ADD CONSTRAINT department_grant_department_id_fk FOREIGN KEY (tenant_id, department_id) REFERENCES public.department (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.upload_receipt ADD CONSTRAINT upload_receipt_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.upload_receipt ADD CONSTRAINT upload_receipt_owner_member_id_fk FOREIGN KEY (tenant_id, owner_member_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.upload_receipt ADD CONSTRAINT upload_receipt_bound_version_fk FOREIGN KEY (tenant_id, bound_version_id, id) REFERENCES public.document_version (tenant_id, id, receipt_id) ON DELETE RESTRICT ON UPDATE RESTRICT DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE public.document ADD CONSTRAINT document_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.document ADD CONSTRAINT document_kb_id_fk FOREIGN KEY (tenant_id, kb_id) REFERENCES public.knowledge_base (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.document ADD CONSTRAINT document_effective_version_fk FOREIGN KEY (tenant_id, id, effective_version_id) REFERENCES public.document_version (tenant_id, document_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE public.document_version ADD CONSTRAINT document_version_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.document_version ADD CONSTRAINT document_version_document_id_fk FOREIGN KEY (tenant_id, document_id) REFERENCES public.document (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.document_version ADD CONSTRAINT document_version_receipt_id_fk FOREIGN KEY (tenant_id, receipt_id) REFERENCES public.upload_receipt (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.document_version ADD CONSTRAINT document_version_model_profile_id_fk FOREIGN KEY (model_profile_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.chunk ADD CONSTRAINT chunk_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.chunk ADD CONSTRAINT chunk_version_id_fk FOREIGN KEY (tenant_id, version_id) REFERENCES public.document_version (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.embedding ADD CONSTRAINT embedding_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.embedding ADD CONSTRAINT embedding_chunk_id_fk FOREIGN KEY (tenant_id, chunk_id) REFERENCES public.chunk (tenant_id, id) ON DELETE CASCADE ON UPDATE RESTRICT;
ALTER TABLE public.embedding ADD CONSTRAINT embedding_profile_id_fk FOREIGN KEY (profile_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.job ADD CONSTRAINT job_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.job ADD CONSTRAINT job_document_id_fk FOREIGN KEY (tenant_id, document_id) REFERENCES public.document (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.job ADD CONSTRAINT job_kb_id_fk FOREIGN KEY (tenant_id, kb_id) REFERENCES public.knowledge_base (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.job ADD CONSTRAINT job_version_owner_fk FOREIGN KEY (tenant_id, document_id, version_id) REFERENCES public.document_version (tenant_id, document_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.job ADD CONSTRAINT job_current_attempt_fk FOREIGN KEY (tenant_id, id, attempt_id) REFERENCES public.job_attempt (tenant_id, job_id, attempt_id) ON DELETE RESTRICT ON UPDATE RESTRICT DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE public.job_attempt ADD CONSTRAINT job_attempt_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.job_attempt ADD CONSTRAINT job_attempt_job_id_fk FOREIGN KEY (tenant_id, job_id) REFERENCES public.job (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.staging_chunk ADD CONSTRAINT staging_chunk_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.staging_chunk ADD CONSTRAINT staging_chunk_profile_id_fk FOREIGN KEY (profile_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.staging_chunk ADD CONSTRAINT staging_chunk_attempt_owner_fk FOREIGN KEY (tenant_id, job_id, attempt_id) REFERENCES public.job_attempt (tenant_id, job_id, attempt_id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.outbox ADD CONSTRAINT outbox_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.outbox ADD CONSTRAINT outbox_job_id_fk FOREIGN KEY (tenant_id, job_id) REFERENCES public.job (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.cleanup_step ADD CONSTRAINT cleanup_step_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.cleanup_step ADD CONSTRAINT cleanup_step_job_id_fk FOREIGN KEY (tenant_id, job_id) REFERENCES public.job (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.deletion_ledger ADD CONSTRAINT deletion_ledger_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.idempotency_record ADD CONSTRAINT idempotency_record_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.idempotency_record ADD CONSTRAINT idempotency_record_member_id_fk FOREIGN KEY (tenant_id, member_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.conversation ADD CONSTRAINT conversation_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.conversation ADD CONSTRAINT conversation_owner_member_id_fk FOREIGN KEY (tenant_id, owner_member_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.message ADD CONSTRAINT message_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.message ADD CONSTRAINT message_conversation_id_fk FOREIGN KEY (tenant_id, conversation_id) REFERENCES public.conversation (tenant_id, id) ON DELETE CASCADE ON UPDATE RESTRICT;
ALTER TABLE public.message_dependency ADD CONSTRAINT message_dependency_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.message_dependency ADD CONSTRAINT message_dependency_message_id_fk FOREIGN KEY (tenant_id, message_id) REFERENCES public.message (tenant_id, id) ON DELETE CASCADE ON UPDATE RESTRICT;
ALTER TABLE public.message_dependency ADD CONSTRAINT message_dependency_version_id_fk FOREIGN KEY (tenant_id, version_id) REFERENCES public.document_version (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.citation ADD CONSTRAINT citation_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.citation ADD CONSTRAINT citation_message_id_fk FOREIGN KEY (tenant_id, message_id) REFERENCES public.message (tenant_id, id) ON DELETE CASCADE ON UPDATE RESTRICT;
ALTER TABLE public.citation ADD CONSTRAINT citation_version_id_fk FOREIGN KEY (tenant_id, version_id) REFERENCES public.document_version (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.citation ADD CONSTRAINT citation_external_owner_fk FOREIGN KEY (tenant_id, message_id, external_source_id) REFERENCES public.external_source (tenant_id, message_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.external_source ADD CONSTRAINT external_source_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.external_source ADD CONSTRAINT external_source_message_id_fk FOREIGN KEY (tenant_id, message_id) REFERENCES public.message (tenant_id, id) ON DELETE CASCADE ON UPDATE RESTRICT;
ALTER TABLE public.tenant_policy ADD CONSTRAINT tenant_policy_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.tenant_policy ADD CONSTRAINT tenant_policy_llm_profile_id_fk FOREIGN KEY (llm_profile_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.tenant_policy ADD CONSTRAINT tenant_policy_embedding_profile_id_fk FOREIGN KEY (embedding_profile_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.tenant_policy ADD CONSTRAINT tenant_policy_search_profile_id_fk FOREIGN KEY (search_profile_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.tenant_policy ADD CONSTRAINT tenant_policy_approved_by_fk FOREIGN KEY (approved_by) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.policy_history ADD CONSTRAINT policy_history_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.policy_history ADD CONSTRAINT policy_history_actor_id_fk FOREIGN KEY (actor_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.quota_bucket ADD CONSTRAINT quota_bucket_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.usage_event ADD CONSTRAINT usage_event_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.usage_event ADD CONSTRAINT usage_event_member_id_fk FOREIGN KEY (tenant_id, member_id) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.usage_event ADD CONSTRAINT usage_event_message_id_fk FOREIGN KEY (tenant_id, message_id) REFERENCES public.message (tenant_id, id) ON DELETE SET NULL (message_id) ON UPDATE RESTRICT;
ALTER TABLE public.usage_event ADD CONSTRAINT usage_event_job_id_fk FOREIGN KEY (tenant_id, job_id) REFERENCES public.job (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.usage_event ADD CONSTRAINT usage_event_provider_id_fk FOREIGN KEY (provider_id) REFERENCES public.provider_profile (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.audit_event ADD CONSTRAINT audit_event_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.audit_event ADD CONSTRAINT audit_event_actor_id_fk FOREIGN KEY (actor_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.platform_audit ADD CONSTRAINT platform_audit_actor_id_fk FOREIGN KEY (actor_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.platform_audit ADD CONSTRAINT platform_audit_target_tenant_id_fk FOREIGN KEY (target_tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.policy_change_request ADD CONSTRAINT policy_change_request_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.policy_change_request ADD CONSTRAINT policy_change_request_requested_by_fk FOREIGN KEY (tenant_id, requested_by) REFERENCES public.membership (tenant_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.policy_change_request ADD CONSTRAINT policy_change_request_approved_by_fk FOREIGN KEY (approved_by) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.security_change_ledger ADD CONSTRAINT security_change_ledger_tenant_id_fk FOREIGN KEY (tenant_id) REFERENCES public.tenant (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE public.mfa_recovery_code ADD CONSTRAINT mfa_recovery_code_user_id_fk FOREIGN KEY (user_id) REFERENCES public.app_user (id) ON DELETE RESTRICT ON UPDATE RESTRICT;
COMMIT;
