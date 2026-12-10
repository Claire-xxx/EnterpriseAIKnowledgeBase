# 实体关系图

[返回说明书](../DATABASE_DESIGN.md)。由候选外键生成；跨图同名实体为同一张表。字段仅列主键和外键以控制图幅，完整字段见数据字典。

## 身份与授权

```mermaid
erDiagram
  app_user {
    uuid id PK
  }
  department {
    uuid id PK
    uuid tenant_id FK
  }
  department_grant {
    uuid id PK
    uuid tenant_id FK
    uuid kb_id FK
    uuid department_id FK
  }
  department_member {
    uuid id PK
    uuid tenant_id FK
    uuid department_id FK
    uuid membership_id FK
  }
  invitation {
    uuid id PK
    uuid tenant_id FK
    uuid issuer_id FK
    uuid user_id FK
    uuid platform_issuer_user_id FK
  }
  knowledge_base {
    uuid id PK
    uuid tenant_id FK
    uuid management_department_id FK
  }
  member_grant {
    uuid id PK
    uuid tenant_id FK
    uuid kb_id FK
    uuid membership_id FK
  }
  membership {
    uuid id PK
    uuid tenant_id FK
    uuid user_id FK
  }
  platform_role {
    uuid id PK
    uuid user_id FK
  }
  session {
    uuid id PK
    uuid user_id FK
  }
  tenant {
    uuid id PK
  }
  app_user ||--o{ session : "user_id"
  app_user ||--o{ platform_role : "user_id"
  tenant ||--o{ membership : "tenant_id"
  app_user ||--o{ membership : "user_id"
  tenant ||--o{ invitation : "tenant_id"
  membership o|--o{ invitation : "tenant_id,issuer_id"
  app_user o|--o{ invitation : "platform_issuer_user_id"
  app_user o|--o{ invitation : "user_id"
  tenant ||--o{ department : "tenant_id"
  tenant ||--o{ department_member : "tenant_id"
  department ||--o{ department_member : "tenant_id,department_id"
  membership ||--o{ department_member : "tenant_id,membership_id"
  tenant ||--o{ knowledge_base : "tenant_id"
  department o|--o{ knowledge_base : "tenant_id,management_department_id"
  tenant ||--o{ member_grant : "tenant_id"
  knowledge_base ||--o{ member_grant : "tenant_id,kb_id"
  membership ||--o{ member_grant : "tenant_id,membership_id"
  tenant ||--o{ department_grant : "tenant_id"
  knowledge_base ||--o{ department_grant : "tenant_id,kb_id"
  department ||--o{ department_grant : "tenant_id,department_id"
```

## 文档与任务

```mermaid
erDiagram
  chunk {
    uuid id PK
    uuid tenant_id FK
    uuid version_id FK
  }
  cleanup_step {
    uuid id PK
    uuid tenant_id FK
    uuid job_id FK
  }
  deletion_ledger {
    uuid id PK
    uuid tenant_id FK
  }
  document {
    uuid id PK
    uuid tenant_id FK
    uuid kb_id FK
    uuid effective_version_id FK
  }
  document_version {
    uuid id PK
    uuid tenant_id FK
    uuid document_id FK
    uuid receipt_id FK
    uuid model_profile_id FK
  }
  embedding {
    uuid id PK
    uuid tenant_id FK
    uuid chunk_id FK
    uuid profile_id FK
  }
  idempotency_record {
    uuid id PK
    uuid tenant_id FK
    uuid member_id FK
  }
  job {
    uuid id PK
    uuid tenant_id FK
    uuid version_id FK
    uuid attempt_id FK
    uuid document_id FK
    uuid kb_id FK
  }
  job_attempt {
    uuid id PK
    uuid tenant_id FK
    uuid job_id FK
  }
  knowledge_base {
    uuid id PK
    uuid tenant_id FK
    uuid management_department_id FK
  }
  membership {
    uuid id PK
    uuid tenant_id FK
    uuid user_id FK
  }
  outbox {
    uuid id PK
    uuid tenant_id FK
    uuid job_id FK
  }
  provider_profile {
    uuid id PK
  }
  staging_chunk {
    uuid id PK
    uuid tenant_id FK
    uuid job_id FK
    uuid attempt_id FK
    uuid profile_id FK
  }
  tenant {
    uuid id PK
  }
  upload_receipt {
    uuid id PK
    uuid tenant_id FK
    uuid owner_member_id FK
    uuid bound_version_id FK
  }
  tenant ||--o{ upload_receipt : "tenant_id"
  membership ||--o{ upload_receipt : "tenant_id,owner_member_id"
  document_version o|--o{ upload_receipt : "tenant_id,bound_version_id,id"
  tenant ||--o{ document : "tenant_id"
  knowledge_base ||--o{ document : "tenant_id,kb_id"
  document_version o|--o{ document : "tenant_id,id,effective_version_id"
  tenant ||--o{ document_version : "tenant_id"
  document ||--o{ document_version : "tenant_id,document_id"
  upload_receipt o|--o{ document_version : "tenant_id,receipt_id"
  provider_profile o|--o{ document_version : "model_profile_id"
  tenant ||--o{ chunk : "tenant_id"
  document_version ||--o{ chunk : "tenant_id,version_id"
  tenant ||--o{ embedding : "tenant_id"
  chunk ||--o{ embedding : "tenant_id,chunk_id"
  provider_profile ||--o{ embedding : "profile_id"
  tenant ||--o{ job : "tenant_id"
  document o|--o{ job : "tenant_id,document_id"
  knowledge_base o|--o{ job : "tenant_id,kb_id"
  document_version o|--o{ job : "tenant_id,document_id,version_id"
  job_attempt o|--o{ job : "tenant_id,id,attempt_id"
  tenant ||--o{ job_attempt : "tenant_id"
  job ||--o{ job_attempt : "tenant_id,job_id"
  tenant ||--o{ staging_chunk : "tenant_id"
  provider_profile o|--o{ staging_chunk : "profile_id"
  job_attempt ||--o{ staging_chunk : "tenant_id,job_id,attempt_id"
  tenant ||--o{ outbox : "tenant_id"
  job ||--o{ outbox : "tenant_id,job_id"
  tenant ||--o{ cleanup_step : "tenant_id"
  job ||--o{ cleanup_step : "tenant_id,job_id"
  tenant ||--o{ deletion_ledger : "tenant_id"
  tenant ||--o{ idempotency_record : "tenant_id"
  membership ||--o{ idempotency_record : "tenant_id,member_id"
```

## 对话与引用

```mermaid
erDiagram
  citation {
    uuid id PK
    uuid tenant_id FK
    uuid message_id FK
    uuid version_id FK
    uuid external_source_id FK
  }
  conversation {
    uuid id PK
    uuid tenant_id FK
    uuid owner_member_id FK
  }
  document_version {
    uuid id PK
    uuid tenant_id FK
    uuid document_id FK
    uuid receipt_id FK
    uuid model_profile_id FK
  }
  external_source {
    uuid id PK
    uuid tenant_id FK
    uuid message_id FK
  }
  membership {
    uuid id PK
    uuid tenant_id FK
    uuid user_id FK
  }
  message {
    uuid id PK
    uuid tenant_id FK
    uuid conversation_id FK
  }
  message_dependency {
    uuid id PK
    uuid tenant_id FK
    uuid message_id FK
    uuid version_id FK
  }
  tenant {
    uuid id PK
  }
  tenant ||--o{ conversation : "tenant_id"
  membership ||--o{ conversation : "tenant_id,owner_member_id"
  tenant ||--o{ message : "tenant_id"
  conversation ||--o{ message : "tenant_id,conversation_id"
  tenant ||--o{ message_dependency : "tenant_id"
  message ||--o{ message_dependency : "tenant_id,message_id"
  document_version ||--o{ message_dependency : "tenant_id,version_id"
  tenant ||--o{ citation : "tenant_id"
  message ||--o{ citation : "tenant_id,message_id"
  document_version o|--o{ citation : "tenant_id,version_id"
  external_source o|--o{ citation : "tenant_id,message_id,external_source_id"
  tenant ||--o{ external_source : "tenant_id"
  message ||--o{ external_source : "tenant_id,message_id"
```

## 策略与运维

```mermaid
erDiagram
  app_user {
    uuid id PK
  }
  audit_event {
    uuid id PK
    uuid tenant_id FK
    uuid actor_id FK
  }
  job {
    uuid id PK
    uuid tenant_id FK
    uuid version_id FK
    uuid attempt_id FK
    uuid document_id FK
    uuid kb_id FK
  }
  membership {
    uuid id PK
    uuid tenant_id FK
    uuid user_id FK
  }
  message {
    uuid id PK
    uuid tenant_id FK
    uuid conversation_id FK
  }
  policy_history {
    uuid id PK
    uuid tenant_id FK
    uuid actor_id FK
  }
  provider_profile {
    uuid id PK
  }
  quota_bucket {
    uuid id PK
    uuid tenant_id FK
  }
  tenant {
    uuid id PK
  }
  tenant_policy {
    uuid id PK
    uuid tenant_id FK
    uuid llm_profile_id FK
    uuid embedding_profile_id FK
    uuid search_profile_id FK
    uuid approved_by FK
  }
  usage_event {
    uuid id PK
    uuid tenant_id FK
    uuid member_id FK
    uuid message_id FK
    uuid job_id FK
    uuid provider_id FK
  }
  tenant ||--o| tenant_policy : "tenant_id"
  provider_profile o|--o{ tenant_policy : "llm_profile_id"
  provider_profile o|--o{ tenant_policy : "embedding_profile_id"
  provider_profile o|--o{ tenant_policy : "search_profile_id"
  app_user o|--o{ tenant_policy : "approved_by"
  tenant ||--o{ policy_history : "tenant_id"
  app_user ||--o{ policy_history : "actor_id"
  tenant ||--o{ quota_bucket : "tenant_id"
  tenant ||--o{ usage_event : "tenant_id"
  membership o|--o{ usage_event : "tenant_id,member_id"
  message o|--o{ usage_event : "tenant_id,message_id"
  job o|--o{ usage_event : "tenant_id,job_id"
  provider_profile ||--o{ usage_event : "provider_id"
  tenant ||--o{ audit_event : "tenant_id"
  app_user o|--o{ audit_event : "actor_id"
```

## 补充安全

```mermaid
erDiagram
  app_user {
    uuid id PK
  }
  auth_rate_limit {
    uuid id PK
  }
  membership {
    uuid id PK
    uuid tenant_id FK
    uuid user_id FK
  }
  mfa_recovery_code {
    uuid id PK
    uuid user_id FK
  }
  platform_audit {
    uuid id PK
    uuid actor_id FK
    uuid target_tenant_id FK
  }
  policy_change_request {
    uuid id PK
    uuid tenant_id FK
    uuid requested_by FK
    uuid approved_by FK
  }
  security_change_ledger {
    uuid id PK
    uuid tenant_id FK
  }
  tenant {
    uuid id PK
  }
  app_user o|--o{ platform_audit : "actor_id"
  tenant o|--o{ platform_audit : "target_tenant_id"
  tenant ||--o{ policy_change_request : "tenant_id"
  membership ||--o{ policy_change_request : "tenant_id,requested_by"
  app_user o|--o{ policy_change_request : "approved_by"
  tenant ||--o{ security_change_ledger : "tenant_id"
  app_user ||--o{ mfa_recovery_code : "user_id"
```
