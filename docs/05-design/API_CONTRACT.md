# API 契约 V1.1（实现输入，非已上线接口）

关联：[实施基线](IMPLEMENTATION_BASELINE.md)、[数据库](DATABASE_DESIGN.md)。实现阶段由Pydantic导出OpenAPI并核对本文；此文件不冒充已验证OpenAPI。JSON UTF-8，时间RFC3339 UTC，UUID字符串；拒绝未知写入字段。name 1..200、description≤2000、question 1..8000字符、知识库1..10个去重UUID。分页limit默认20最大100，游标为服务端签名的(created_at,id,tenant,filter)且不可跨过滤条件复用；响应{items,next_cursor}。错误{code,message,request_id,details?}，details不包含无权对象存在性。未认证401、可见资源操作无权403、不可见404、版本冲突409、大小413、媒体415、字段422、配额429+Retry-After、依赖503。SSE开始前返回正常HTTP错误，开始后只发failed。

## 1. 全局身份与平台接口

无企业前缀。身份写入均校验CSRF/Origin，登录使用登录前CSRF会话。业务请求用Cookie，不接收客户端指定用户身份。

| 方法/路径 | 输入 → 成功结果 | 权限/异常 |
|---|---|---|
| GET /api/v1/auth/csrf | 无 → 200 {csrf_token} | 设置登录前安全Cookie |
| POST /api/v1/auth/login | {email,password,otp?} → 200 {user_id,tenants:[id,name],expires_at}及轮换Cookie | 统一INVALID_CREDENTIALS；429退避；平台角色需第二因素 |
| GET /api/v1/auth/me | 无 → 200 {user_id,tenants,expires_at} | 不含无权租户信息 |
| POST /api/v1/auth/logout | 无 → 204 | 重复注销204，令牌失效 |
| POST /api/v1/auth/invitations/accept | {token,password?,display_name?} → 201 {user_id,tenant_id,membership_id} | 新账号设密码；已有账号要求当前登录邮箱匹配；过期410，已接受且身份匹配200 |
| POST /api/v1/auth/password/reset | {token,new_password} → 204 | 单次消费，撤销所有会话；无效统一400 |
| POST /api/v1/platform/tenants | {name,admin_email}及Idempotency-Key → 201 {tenant_id,invitation_id,delivery_url} | 平台管理员，URL只在创建/重发时返回且不进日志 |
| PATCH /api/v1/platform/tenants/{id} | {state,expected_revision} → 200 {state,revision} | ACTIVE/DISABLED，平台管理员；不能读取内容 |

首次平台账号通过离线引导，不暴露未认证bootstrap HTTP。第二因素注册/恢复采用离线引导受控命令完成，生产平台登录未配置时拒绝；后续可增加独立自助界面。

## 2. 企业接口

以下前缀 /api/v1/tenants/{tenantId}。先检查启用企业成员，再检查对象租户及能力。写操作支持Idempotency-Key；上传可选，开通/邀请/生成强制。PATCH/PUT管理变更必须expected_revision或expected_version，冲突409无部分写入。

| 方法/路径 | 输入 → 成功结果 | 所需权限 |
|---|---|---|
| GET /members | cursor/limit → 200成员分页{id,name,role,state} | 企业ADMIN |
| POST /invitations | {email,role} → 201 {id,expires_at,delivery_url} | 企业ADMIN，role ADMIN/MEMBER |
| POST /invitations/{id}/resend | 无 → 200新邀请信息 | 企业ADMIN，旧token立即失效 |
| DELETE /invitations/{id} | 无 → 204 | 企业ADMIN，重复幂等 |
| POST /members | {existing_user_id,role} → 201成员 | 企业ADMIN；仅已有受邀且已验证接受的账号，不绕过邀请 |
| PATCH /members/{id} | {role?,state?,expected_revision} → 200成员及revision | 企业ADMIN；最后管理员保护409 |
| POST /members/{id}/password-reset | 无 → 201 {delivery_url,expires_at} | 企业ADMIN，仅本企业成员；账号跨企业密码重设须本人消费 |
| GET /departments | cursor/limit → 200分页 | 企业ADMIN |
| POST /departments | {name} → 201 {id,revision} | 企业ADMIN |
| PATCH /departments/{id} | {name,expected_revision} → 200 | 企业ADMIN |
| PUT /departments/{id}/members/{memberId} | {expected_revision} → 204 | 企业ADMIN；同租户启用成员 |
| DELETE /departments/{id}/members/{memberId} | expected_revision → 204 | 企业ADMIN；重复204 |
| DELETE /departments/{id} | expected_revision → 204 | 企业ADMIN；事务解除授权/关联，不删库 |
| GET /knowledge-bases | cursor/limit → 200分页{id,name,capabilities,version} | 返回有READ的库；ADMIN可用scope=management仅看管理元数据 |
| POST /knowledge-bases | {name,description?,management_department_id?,manager_member_ids} → 201 {id,version} | 企业ADMIN；至少一名管理者 |
| PATCH /knowledge-bases/{id} | {name?,description?,management_department_id?,expected_version} → 200 | MANAGE；调整管理部门另需企业ADMIN |
| GET /knowledge-bases/{id}/grants | 无 → 200 {member_grants,department_grants,version} | 企业ADMIN |
| PUT /knowledge-bases/{id}/grants | {members:[{id,capabilities}],departments:[{id,capabilities}],expected_version} → 200 {version} | 企业ADMIN，全量替换原子执行，禁止最后管理者丢失 |
| DELETE /knowledge-bases/{id} | expected_version → 202 {id,state,cleanup_job_id} | 企业ADMIN，重复复用清理任务 |
| GET /knowledge-bases/{id}/cleanup | 无 → 200 {state,total,done,failed} | 企业ADMIN，不返回正文 |
| GET /knowledge-bases/{id}/documents | cursor/limit → 200分页 | READ，排除已删除 |
| POST /knowledge-bases/{id}/documents | multipart file → 202 {document_id,job_id,state}；重复200 {document_id,state,duplicate:true} | WRITE；实际格式/大小校验；同键异参409 |
| GET /documents/{id} | 无 → 200 {id,state,process_state,error_code,effective_version_id} | READ；清理状态仅原库管理者/企业ADMIN可见最小元数据 |
| GET /documents/{id}/content | 无 → 200流式附件 | READ且父库/文档ACTIVE；不签长效URL；默认不支持Range |
| POST /documents/{id}/retry | 无 → 202 {job_id,state} | WRITE；仅FAILED或清理失败；非可重试状态409 |
| DELETE /documents/{id} | 无 → 202 {id,state,cleanup_job_id} | WRITE；重复202且相同清理job |
| POST /conversations | 无 → 201 {id} | 当前成员成为所有者 |
| GET /conversations | cursor/limit → 200分页{id,created_at} | 只返回本人，标题不泄露旧问答 |
| DELETE /conversations/{id} | 无 → 202 {id,state} | 所有者，立即隐藏并清理消息/依赖 |
| POST /conversations/{id}/messages | {client_request_id,question,knowledge_base_ids,use_external:false,public_query?} → SSE | 所有者+所有所选库READ；同请求重放200 {message_id,state,status_url} JSON，不生成第二条流 |
| GET /conversations/{id}/messages | cursor/limit → 200分页 | 所有者+逐消息依赖检查；受限返回{id,state:REVOKED,body:null,citations:[]} |
| GET /conversations/{id}/messages/{mid} | 无 → 200 {id,state,body?,citations?,error_code?} | 同上；非COMPLETED不返回正文 |
| POST /conversations/{id}/messages/{mid}/cancel | 无 → 202 {state} | 所有者；已终态200，不改变终态 |
| GET /conversations/{id}/messages/{mid}/citations/{cid} | 无 → 200 {source_type,locator,url?,title?} | 所有者+依赖授权；失效404 |
| GET /policy | 无 → 200 {revision,profiles,rules,limits} | 企业ADMIN，凭据不返回 |
| PUT /policy | {expected_revision,profile_ids,rules,limits} → 200 {revision,state} | 企业ADMIN；只能选批准profile；提升出站范围先进入PENDING_APPROVAL，不立即生效 |
| POST /policy/approve | {revision,approval_reference} → 200 {state:ACTIVE} | 平台安全审批权限；无内容读取权；记录审批凭证引用，未提供不能伪审批 |
| GET /usage | from/to（≤31天） → 200 {tokens,reserved,estimated,cost?,currency?} | 企业ADMIN，时区UTC聚合 |

平台安全审批权限是独立平台能力 SECURITY_APPROVER，补入platform_role枚举；企业ADMIN不能调用审批接口。供应商端点及secret由运维受控配置工具管理、双人核对，不提供任意URL HTTP写入接口。API服务拒绝PENDING_APPROVAL策略，继续沿用上一份ACTIVE快照。

## 3. 示例及流契约

```json
{"code":"VERSION_CONFLICT","message":"配置已更新，请刷新后重试","request_id":"服务端UUID"}
```

```text
event: started
data: {"message_id":"uuid","request_id":"uuid"}

event: delta
data: {"seq":1,"text":"根据已授权资料"}

event: citations
data: {"items":[{"id":"c1","source_type":"INTERNAL","document_id":"uuid","locator":{"page":2}}]}

event: completed
data: {"finish_reason":"stop","usage":{"estimated":false,"input_tokens":100,"output_tokens":20}}
```

代理禁缓冲，心跳每15秒注释帧；总生成超时120秒、上游首字30秒、批次授权检查遵循实施基线。引用只接受服务端证据ID。撤权发送failed {code:ACCESS_CHANGED}，不披露哪份来源；取消CANCELLED，依赖故障DEPENDENCY_UNAVAILABLE。正文响应Cache-Control:no-store；不得将不同成员的流放入共享缓存。
