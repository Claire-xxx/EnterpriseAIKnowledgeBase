"""Generate review-only SQL and per-domain dictionaries from one schema model.

No database connections; never run the generated SQL against an existing database.
"""
from pathlib import Path
import re
import json

BASE=Path(__file__).parent
OLD=(BASE/'DATABASE_DESIGN.md').read_text(encoding='utf-8')
MODEL=BASE/'database_model.json'
if not MODEL.exists():
    sections=re.findall(r'#### \d+\. `([a-z_]+)` — ([^\n]+)\n(.*?)(?=\n#### |\n### 6.4)',OLD,re.S)
    tables=[]
    for name,title,body in sections:
        spec=re.search(r'业务字段规格\*\*：`([^`]+)`',body).group(1)
        spec=spec.replace('reset另绑定','').replace('expires_at/idle_expires_at','expires_at timestamptz, idle_expires_at')
        parts=re.split(r',\s*(?![^()]*\))',spec)
        cols=[]
        for item in parts:
            n,t=item.strip().split(' ',1)
            if '/' in n:
                for nn in n.split('/'): cols.append([nn,t.rstrip('?'),t.endswith('?')])
            else: cols.append([n,t.rstrip('?'),t.endswith('?')])
        tables.append(dict(name=name,title=title,purpose=re.search(r'用途\*\*：([^\n]+)',body).group(1),lifecycle=re.search(r'关联、事务与生命周期\*\*：([^\n]+)',body).group(1),columns=cols))
    assert len(tables)==39
    MODEL.write_text(json.dumps(tables,ensure_ascii=False,indent=2),encoding='utf-8')
tables=json.loads(MODEL.read_text(encoding='utf-8'))
by={t['name']:t for t in tables}
GLOBAL={'app_user','session','platform_role','provider_profile','platform_audit','mfa_recovery_code','auth_rate_limit'}
IMMUTABLE={'policy_history','audit_event','platform_audit','deletion_ledger','usage_event'}
BASELINE={'app_user','session','tenant','membership'}

def addcol(t,n,typ,nullable=False):
    cs=by[t]['columns']
    if n not in [x[0] for x in cs]: cs.append([n,typ,nullable])
def remove(t,n): by[t]['columns']=[c for c in by[t]['columns'] if c[0]!=n]
remove('staging_chunk','normalized_key')
addcol('auth_rate_limit','scope','text')
addcol('mfa_recovery_code','revoked_at','timestamptz',True)
# Proposed explicit dimensions avoid unexplained vector(D); dimension verified by worker.
for t in ('embedding','staging_chunk'):
    if t=='embedding':
        for c in by[t]['columns']:
            if c[0]=='vector': c[1]='vector'
        addcol(t,'dimension','int')
for t in tables:
    t['constraints']=[];t['indexes']=[];t['fks']=[]
    cols=[['id','uuid',False]]
    if t['name'] not in GLOBAL|{'tenant'}: cols += [['tenant_id','uuid',False]]
    cols += [c for c in t['columns'] if c[0] not in {'id','tenant_id'}]
    cols += [['created_at','timestamptz',False]]
    if t['name'] not in IMMUTABLE: cols += [['updated_at','timestamptz',False]]
    t['columns']=cols

def constraint(t,suffix,kind,fields,rule,why):
    name=f'{t}_{suffix}'
    assert len(name.encode())<=63,name
    by[t]['constraints'].append(dict(name=name,kind=kind,fields=fields,sql=rule,why=why))
def uq(t,fields,suffix='uk',nulls=False):
    constraint(t,suffix,'UNIQUE',fields,'UNIQUE '+('NULLS NOT DISTINCT ' if nulls else '')+'('+', '.join(fields)+')','防止同一业务身份重复')
def ck(t,suffix,expr,fields,why='拒绝非法值或不一致字段组合'):
    constraint(t,suffix,'CHECK',fields,f'CHECK ({expr})',why)
def enum(t,c,vals): ck(t,c+'_ck',f"{c} IN ("+', '.join("'"+x+"'" for x in vals.split())+')',[c])
def ix(t,fields,suffix='lookup_idx',where=None,unique=False,query='按归属、状态或业务键查询'):
    name=f'{t}_{suffix}'; assert len(name)<64
    by[t]['indexes'].append(dict(name=name,fields=fields,where=where,unique=unique,query=query))
def fk(t,c,parent,pc='id',cascade=False,composite=True,suffix=None,deferred=False):
    cs=c.split(','); ps=pc.split(',')
    if composite and t not in GLOBAL|{'tenant'} and parent not in GLOBAL|{'tenant'}:
        cs=['tenant_id']+cs;ps=['tenant_id']+ps
    name=f'{t}_{suffix or c.replace(",","_")}_fk';assert len(name)<64
    by[t]['fks'].append(dict(name=name,fields=cs,parent=parent,parent_fields=ps,delete='CASCADE' if cascade else 'RESTRICT',deferred=deferred))

for t in tables:
    n=t['name'];constraint(n,'pk','PRIMARY KEY',['id'],'PRIMARY KEY (id)','服务端UUID标识一条记录')
    if n not in GLOBAL|{'tenant'}:
        uq(n,['tenant_id','id'],'tenant_id_uk');fk(n,'tenant_id','tenant',composite=False)
    for c,typ,nullable in t['columns']:
        if typ=='jsonb':ck(n,c+'_object_ck',f"jsonb_typeof({c}) = 'object'",[c],'仅允许JSON对象，详细schema由应用校验')
    if n in BASELINE: pass

for t,fields in {
 'app_user':['email_norm'],'session':['token_hash'],'platform_role':['user_id','role'],
 'membership':['tenant_id','user_id'],'invitation':['token_hash'],
 'department_member':['tenant_id','department_id','membership_id'],
 'member_grant':['tenant_id','kb_id','membership_id','capability'],
 'department_grant':['tenant_id','kb_id','department_id','capability'],
 'upload_receipt':['object_key'],'document_version':['tenant_id','document_id','version_no'],
 'chunk':['tenant_id','version_id','ordinal'],'embedding':['tenant_id','chunk_id','profile_id'],
 'job':['business_key'],'job_attempt':['tenant_id','attempt_id'],
 'staging_chunk':['tenant_id','attempt_id','ordinal','profile_id'],'outbox':['event_key'],
 'cleanup_step':['tenant_id','job_id','step'],'deletion_ledger':['tenant_id','resource_type','resource_id'],
 'idempotency_record':['tenant_id','member_id','route','key'],
 'message':['tenant_id','conversation_id','seq'],
 'message_dependency':['tenant_id','message_id','version_id'],
 'citation':['tenant_id','message_id','citation_key'],'tenant_policy':['tenant_id'],
 'policy_history':['tenant_id','revision'],'quota_bucket':['tenant_id','scope_key','period_start'],
 'usage_event':['tenant_id','operation_id'],'policy_change_request':['tenant_id','revision'],
 'security_change_ledger':['event_id'],'mfa_recovery_code':['code_hash'],
 'auth_rate_limit':['scope','account_digest','source_digest','window_start'],
}.items(): uq(t,fields,nulls=t=='staging_chunk')
uq('document_version',['tenant_id','document_id','id'],'owner_uk')
uq('document_version',['tenant_id','id','receipt_id'],'receipt_pair_uk')
uq('job_attempt',['tenant_id','job_id','attempt_id'],'job_attempt_uk')
uq('external_source',['tenant_id','message_id','id'],'message_owner_uk')

enums={
 'app_user':('status','ACTIVE DISABLED'),'tenant':('status','ACTIVE DISABLED'),
 'membership':('status','ACTIVE DISABLED'),'platform_role':('role','PLATFORM_ADMIN OPERATOR SECURITY_APPROVER'),
 'invitation':('purpose','JOIN RESET'),'department':('status','ACTIVE DELETED'),
 'knowledge_base':('state','ACTIVE DELETING CLEANUP_FAILED DELETED'),
 'member_grant':('capability','READ WRITE MANAGE'),'department_grant':('capability','READ WRITE MANAGE'),
 'upload_receipt':('state','TEMP BOUND DELETED'),'document':('lifecycle','ACTIVE DELETING CLEANUP_FAILED DELETED'),
 'document_version':('process_state','PENDING PROCESSING READY FAILED'),
 'job':('state','PENDING RUNNING SUCCEEDED FAILED'),'job_attempt':('state','RUNNING SUCCEEDED FAILED EXPIRED'),
 'cleanup_step':('state','PENDING RUNNING DONE FAILED'),'idempotency_record':('state','IN_PROGRESS DONE'),
 'message':('state','PENDING GENERATING COMPLETED FAILED CANCELLED REVOKED'),
 'citation':('source_type','INTERNAL EXTERNAL'),'provider_profile':('kind','LLM EMBEDDING SEARCH'),
 'policy_change_request':('state','PENDING_APPROVAL APPROVED REJECTED'),
 'security_change_ledger':('kind','DELETION MEMBER_DISABLED GRANT_CHANGED TENANT_DISABLED'),
}
for t,(c,v) in enums.items():enum(t,c,v)
for t,c,v in [('membership','role','ADMIN MEMBER'),('invitation','role','ADMIN MEMBER'),('document_version','extraction_status','FULL PARTIAL NONE UNKNOWN'),('job','kind','INGEST CLEAN_DOCUMENT CLEAN_KB'),('job','resource_type','DOCUMENT KNOWLEDGE_BASE'),('cleanup_step','step','OBJECT VECTOR CHUNK STAGING CACHE'),('message','role','USER ASSISTANT'),('auth_rate_limit','scope','ACCOUNT SOURCE ACCOUNT_SOURCE'),('deletion_ledger','resource_type','DOCUMENT KNOWLEDGE_BASE')]:enum(t,c,v)
for t,cols in {'tenant':'auth_revision','knowledge_base':'permission_version','chunk':'ordinal token_count','job':'round attempts fencing_token','outbox':'attempts','conversation':'next_seq','message':'seq','tenant_policy':'revision','policy_history':'revision','quota_bucket':'limit_units reserved_units consumed_units','usage_event':'input_tokens output_tokens','policy_change_request':'revision','security_change_ledger':'revision','auth_rate_limit':'failure_count'}.items():
    for c in cols.split():ck(t,c+'_nonnegative',f'{c} >= 0',[c])
for t,c in [('document_version','version_no'),('job_attempt','token'),('embedding','dimension')]:ck(t,c+'_positive',f'{c} > 0',[c])
ck('upload_receipt','size_ck','size_bytes BETWEEN 0 AND 50000000',['size_bytes'])
for t,c in [('upload_receipt','sha256'),('document','sha256'),('embedding','digest'),('external_source','digest'),('idempotency_record','request_digest')]:ck(t,c+'_length_ck',f'octet_length({c}) = 32',[c])
ck('session','expiry_ck','idle_expires_at <= expires_at',['idle_expires_at','expires_at'])
ck('invitation','issuer_ck','(issuer_id IS NULL) <> (platform_issuer_user_id IS NULL)',['issuer_id','platform_issuer_user_id'])
ck('invitation','reset_user_ck',"(purpose = 'RESET' AND user_id IS NOT NULL) OR (purpose = 'JOIN' AND user_id IS NULL)",['purpose','user_id'])
ck('upload_receipt','binding_ck',"(state = 'BOUND' AND bound_version_id IS NOT NULL) OR (state <> 'BOUND' AND bound_version_id IS NULL)",['state','bound_version_id'])
ck('embedding','dimension_ck','vector_dims(vector) = dimension',['vector','dimension'])
ck('job','target_ck',"(kind = 'INGEST' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NOT NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_DOCUMENT' AND resource_type = 'DOCUMENT' AND document_id IS NOT NULL AND version_id IS NULL AND kb_id IS NULL AND resource_id = document_id) OR (kind = 'CLEAN_KB' AND resource_type = 'KNOWLEDGE_BASE' AND kb_id IS NOT NULL AND document_id IS NULL AND version_id IS NULL AND resource_id = kb_id)",['kind','resource_type','resource_id','document_id','version_id','kb_id'])
ck('citation','source_ck',"(source_type = 'INTERNAL' AND version_id IS NOT NULL AND external_source_id IS NULL) OR (source_type = 'EXTERNAL' AND version_id IS NULL AND external_source_id IS NOT NULL)",['source_type','version_id','external_source_id'])
ck('provider_profile','dimension_ck',"(kind = 'EMBEDDING' AND dimension IS NOT NULL AND dimension > 0 AND model IS NOT NULL) OR (kind <> 'EMBEDDING' AND dimension IS NULL)",['kind','dimension','model'])
ck('quota_bucket','budget_ck','reserved_units <= limit_units AND consumed_units <= limit_units - reserved_units',['limit_units','reserved_units','consumed_units'])
ck('usage_event','cost_ck',"(cost IS NULL AND currency IS NULL AND price_version IS NULL) OR (cost IS NOT NULL AND cost >= 0 AND currency ~ '^[A-Z]{3}$' AND currency IS NOT NULL AND price_version IS NOT NULL)",['cost','currency','price_version'])
ck('policy_change_request','decision_ck',"(state = 'PENDING_APPROVAL' AND approved_by IS NULL AND decided_at IS NULL) OR (state IN ('APPROVED','REJECTED') AND approved_by IS NOT NULL AND decided_at IS NOT NULL)",['state','approved_by','decided_at'])
ck('message','user_state_ck',"role <> 'USER' OR (state = 'COMPLETED' AND client_request_id IS NULL)",['role','state','client_request_id'])
ck('auth_rate_limit','scope_shape_ck',"(scope = 'ACCOUNT' AND octet_length(source_digest) = 0 AND octet_length(account_digest) = 32) OR (scope = 'SOURCE' AND octet_length(account_digest) = 0 AND octet_length(source_digest) = 32) OR (scope = 'ACCOUNT_SOURCE' AND octet_length(account_digest) = 32 AND octet_length(source_digest) = 32)",['scope','account_digest','source_digest'])

links={
 'session':[('user_id','app_user')],'platform_role':[('user_id','app_user')],
 'membership':[('user_id','app_user')],'invitation':[('issuer_id','membership'),('platform_issuer_user_id','app_user'),('user_id','app_user')],
 'department_member':[('department_id','department'),('membership_id','membership')],
 'knowledge_base':[('management_department_id','department')],
 'member_grant':[('kb_id','knowledge_base'),('membership_id','membership')],
 'department_grant':[('kb_id','knowledge_base'),('department_id','department')],
 'upload_receipt':[('owner_member_id','membership')],
 'document':[('kb_id','knowledge_base')],
 'document_version':[('document_id','document'),('receipt_id','upload_receipt'),('model_profile_id','provider_profile')],
 'chunk':[('version_id','document_version')],
 'embedding':[('chunk_id','chunk'),('profile_id','provider_profile')],
 'job':[('document_id','document'),('kb_id','knowledge_base')],
 'job_attempt':[('job_id','job')],
 'staging_chunk':[('profile_id','provider_profile')],
 'outbox':[('job_id','job')],'cleanup_step':[('job_id','job')],
 'idempotency_record':[('member_id','membership')],
 'conversation':[('owner_member_id','membership')],
 'message':[('conversation_id','conversation')],
 'message_dependency':[('message_id','message'),('version_id','document_version')],
 'citation':[('message_id','message'),('version_id','document_version')],
 'external_source':[('message_id','message')],
 'tenant_policy':[('llm_profile_id','provider_profile'),('embedding_profile_id','provider_profile'),('search_profile_id','provider_profile'),('approved_by','app_user')],
 'policy_history':[('actor_id','app_user')],
 'usage_event':[('member_id','membership'),('message_id','message'),('job_id','job'),('provider_id','provider_profile')],
 'audit_event':[('actor_id','app_user')],'platform_audit':[('actor_id','app_user'),('target_tenant_id','tenant')],
 'policy_change_request':[('requested_by','membership'),('approved_by','app_user')],
 'mfa_recovery_code':[('user_id','app_user')],
}
for t,ls in links.items():
    for c,p in ls:fk(t,c,p,cascade=(t,c) in {('embedding','chunk_id'),('message','conversation_id'),('message_dependency','message_id'),('citation','message_id'),('external_source','message_id')})
for f in by['usage_event']['fks']:
    if f['fields']==['tenant_id','message_id']:
        f['delete']='SET NULL (message_id)'
fk('document','id,effective_version_id','document_version','document_id,id',suffix='effective_version',deferred=True)
fk('upload_receipt','bound_version_id,id','document_version','id,receipt_id',suffix='bound_version',deferred=True)
fk('job','document_id,version_id','document_version','document_id,id',suffix='version_owner')
fk('job','id,attempt_id','job_attempt','job_id,attempt_id',suffix='current_attempt',deferred=True)
fk('staging_chunk','job_id,attempt_id','job_attempt','job_id,attempt_id',suffix='attempt_owner')
fk('citation','message_id,external_source_id','external_source','message_id,id',suffix='external_owner')

ix('department',['tenant_id','name'],'active_name_uk',"status = 'ACTIVE'",True,'同企业未删除部门名称去重')
ix('document',['tenant_id','kb_id','sha256'],'active_hash_uk',"lifecycle = 'ACTIVE'",True,'同库活动文档去重')
ix('message',['tenant_id','conversation_id'],'active_assistant_uk',"role = 'ASSISTANT' AND state IN ('PENDING','GENERATING')",True,'同会话最多一个活跃生成')
ix('message',['tenant_id','conversation_id','client_request_id'],'request_uk',"role = 'ASSISTANT' AND client_request_id IS NOT NULL",True,'客户端请求重放')
index_specs={
 'session':['user_id','expires_at'],'invitation':['tenant_id','email_norm'],
 'department_member':['tenant_id','membership_id','department_id'],
 'knowledge_base':['tenant_id','state','created_at','id'],
 'member_grant':['tenant_id','membership_id','kb_id'],
 'department_grant':['tenant_id','department_id','kb_id'],
 'upload_receipt':['created_at'],'document':['tenant_id','kb_id','lifecycle','created_at','id'],
 'job':['state','available_at','id'],'job_attempt':['tenant_id','job_id','heartbeat_at'],
 'outbox':['created_at','id'],'cleanup_step':['tenant_id','job_id','state'],
 'deletion_ledger':['tenant_id','committed_at','id'],'idempotency_record':['expires_at'],
 'conversation':['tenant_id','owner_member_id','created_at','id'],
 'message_dependency':['tenant_id','version_id','message_id'],
 'external_source':['tenant_id','message_id'],
 'usage_event':['tenant_id','created_at','id'],
 'audit_event':['tenant_id','created_at','id'],'platform_audit':['target_tenant_id','created_at','id'],
 'policy_change_request':['tenant_id','state','created_at','id'],
 'security_change_ledger':['tenant_id','revision','event_id'],
 'mfa_recovery_code':['user_id'],'auth_rate_limit':['window_start'],
}
for t,fs in index_specs.items():ix(t,fs,where={'upload_receipt':"state = 'TEMP'",'outbox':'published_at IS NULL'}.get(t))
# Add indexes for FK child prefixes not already supported by a B-tree key.
for t in tables:
    supported=[c['fields'] for c in t['constraints'] if c['kind'] in {'PRIMARY KEY','UNIQUE'}]
    supported += [i['fields'] for i in t['indexes'] if not i['where']]
    for f in t['fks']:
        fields=f['fields']
        if not any(key[:len(fields)]==fields for key in supported):
            ix(t['name'],fields,suffix=f['name'].removeprefix(t['name']+'_').removesuffix('_fk')+'_idx',query='关联连接及父记录删除完整性检查')
            supported.append(fields)

MEANINGS=dict(x.split(':',1) for x in '''id:记录主键
tenant_id:所属企业
user_id:全局用户
email_norm:规范化邮箱
display_name:用户显示名
password_hash:Argon2id密码摘要
status:启用或删除状态
password_changed_at:最近密码修改时间
created_at:记录创建时间
updated_at:最近修改时间，由应用维护
token_hash:不可逆令牌摘要
csrf_hash:CSRF秘密摘要
expires_at:绝对失效时间
idle_expires_at:闲置失效时间
revoked_at:撤销时间，NULL表示未撤销
role:角色
mfa_secret_ref:第二因素秘密的受控存储引用
name:显示名称
auth_revision:企业授权修订号
accepted_at:邀请接受时间
purpose:凭证用途
issuer_id:企业成员邀请者
platform_issuer_user_id:平台账号邀请者
department_id:部门
membership_id:企业成员
description:知识库说明
management_department_id:管理归属部门，不自动授予权限
state:处理或生命周期状态
permission_version:知识库授权版本
kb_id:知识库
capability:读取、写入或管理能力
owner_member_id:拥有者企业成员
object_key:私有对象存储键，不含原文件名
sha256:原文件SHA-256摘要，32字节
size_bytes:文件字节数
media_type:服务端验证的媒体类型
bound_version_id:绑定的文档版本
lifecycle:文档生命周期状态
effective_version_id:当前生效版本
deleted_at:删除时间，NULL表示未提交删除
document_id:文档
version_no:从1开始的文档版本号
receipt_id:原始文件上传凭证
process_state:入库处理状态
model_profile_id:向量模型配置
extraction_status:文本提取完整性
content_digest:解析内容摘要，NULL表示尚未产生
version_id:文档版本
ordinal:从0开始的片段顺序
text_content:文本片段正文
locator:可核验的文档位置
token_count:指定分词器计算的Token数量
chunk_id:文本片段
profile_id:向量模型配置
vector:片段语义向量
dimension:向量维度，正整数
digest:内容或向量产物SHA-256摘要
resource_type:资源类型
resource_id:统一资源标识，非多态实体外键
kind:任务或服务类型
round:人工重试轮次，起始值由应用显式写入
attempts:已领取执行或投递次数
available_at:允许下次领取时间
lease_until:执行租约截止时间
fencing_token:防止旧执行者提交的单调令牌
attempt_id:一次执行的业务UUID
error_code:安全错误码，不含异常正文
business_key:稳定业务任务键
job_id:后台任务
token:领取时的fencing令牌
manifest:步骤产物清单及摘要
heartbeat_at:最近心跳时间
vector_payload:暂存向量序列化内容
event_type:事件类型
payload:仅含标识符的事件对象
published_at:成功投递时间
claim_until:投递领取租约截止
event_key:稳定事件去重键
step:清理步骤
cursor:批量清理游标
last_error:脱敏错误码及简短诊断
committed_at:业务变更提交逻辑时间
reason_code:删除原因码
member_id:企业成员
route:HTTP方法与规范化路由
key:客户端幂等键
request_digest:规范化请求SHA-256摘要
result_code:HTTP结果码
result_resource_id:结果资源逻辑标识
next_seq:下一个可分配消息序号
conversation_id:对话
seq:对话内消息序号
pair_id:问答配对业务UUID
body:消息正文
client_request_id:客户端请求UUID，仅助手消息保存
context_digest:入模上下文摘要
prompt_version:提示词版本
policy_version:调用时策略版本
message_id:消息
citation_key:服务端分配的引用编号
source_type:内部或外部来源类型
external_source_id:外部公开来源
safe_url:去除秘密参数的公开HTTP或HTTPS链接
title:外部来源标题
fetched_at:外部内容获取时间
excerpt:外部证据摘要
endpoint_id:受控端点注册标识
model:供应商模型标识
region:经登记的数据处理地域
retention:供应商数据留存说明
secret_ref:密钥存储引用，不是明文密钥
approved_at:批准时间
revision:策略或安全修订号
llm_profile_id:生成模型配置
embedding_profile_id:向量模型配置
search_profile_id:搜索服务配置
search_enabled:是否启用外部搜索
rules:企业出站及使用规则
approved_by:全局审批账号
snapshot:去除秘密的不可变配置或安全变更快照
actor_id:操作账号，系统事件可空
scope_key:额度范围与计量单位的规范化键
period_start:额度周期起始时间点
limit_units:该周期额度上限，单位由scope_key定义
reserved_units:已预留额度
consumed_units:已消耗额度
operation_id:一次实际模型调用的稳定UUID
provider_id:供应商模型配置
input_tokens:输入Token数
output_tokens:输出Token数
estimated:用量是否为估算
price_version:计价版本
cost:货币主单位金额，最多6位小数
currency:三位大写币种代码，允许币种待业务确认
action:审计动作码
target_type:审计目标类型
target_id:逻辑目标UUID，不是多态实体外键
result:操作结果码
request_id:请求或后台关联UUID
details:白名单审计元数据
target_tenant_id:平台操作涉及企业，可空
requested_by:发起申请的企业成员
approval_reference:外部审批凭证引用
decided_at:审批决定时间
event_id:安全事件全局去重UUID
exported_at:已写入独立安全日志的时间
code_hash:恢复码安全摘要
consumed_at:一次性凭证消费时间
account_digest:规范化账号的HMAC摘要
source_digest:来源的HMAC摘要
window_start:认证限流窗口起始时间
failure_count:失败次数
blocked_until:临时阻断截止时间
scope:账号、来源或组合限流范围'''.splitlines())

def domain(i):return '身份与授权' if i<11 else '文档与任务' if i<23 else '对话与引用' if i<28 else '策略与运维' if i<34 else '补充安全'
GRAINS='一个全局邮箱账号|用户的一次登录会话|用户的一项平台角色|一家独立企业|一个用户在一家企业中的成员身份|某邮箱的一次入企或重设凭证|企业中的一个平面部门|成员加入一个部门的关系|企业中的一个知识库|给成员授予的一项知识库能力|给部门授予的一项知识库能力|一次对象上传及其版本绑定|知识库中一份文档的长期身份|文档的一次内容版本|版本中的一个有序文本片段|一个片段在一个模型配置下的向量|一个稳定业务键的一轮后台任务|任务的一次领取执行|一次执行中某片段及模型的暂存产物|一次需要可靠投递的业务事件|一个清理任务的一个步骤|一个资源的已提交删除事实|成员在方法路由下一个请求键的处理记录|成员拥有的一段聊天|对话中的一条用户或助手消息|消息对一个文档版本的依赖|一条消息的一个引用编号|一条消息的一项外部公开证据|一份不可变的模型或搜索端点配置|企业唯一一份当前策略|企业一个已生效策略版本的快照|一个额度范围及周期的计数桶|一次实际模型调用的用量事实|一次企业业务审计事件|一次平台级操作审计事件|企业一个候选策略版本的审批申请|一次需要恢复重放的安全事件|用户的一枚一次性恢复码|某种限流范围在一个窗口的计数'.split('|')
assert len(GRAINS)==39
def sensitivity(t,c):
    if any(x in c for x in ('password','token_hash','csrf_hash','code_hash','secret_ref','mfa_secret','account_digest','source_digest')):return '高敏；仅受控认证/运维代码访问，禁止日志与导出'
    if c in {'text_content','body','excerpt','vector','vector_payload','object_key','safe_url','email_norm','display_name'}:return '敏感；租户授权、传输保护及受控存储'
    return '内部；最小权限，日志只允许白名单'
def default(t,c):
    if c in {'created_at','updated_at'}:return 'CURRENT_TIMESTAMP'
    if (t,c)==('tenant','auth_revision'):return '0'
    return None
def sqlquote(s):return "'"+s.replace("'","''")+"'"
def table_sql(t):
    n=t['name'];lines=[]
    for c,typ,null in t['columns']:
        d=default(n,c)
        lines.append(f'  {c} {typ}'+('' if null else ' NOT NULL')+(f' DEFAULT {d}' if d else ''))
    lines += ['  CONSTRAINT '+c['name']+' '+c['sql'] for c in t['constraints']]
    out=f'CREATE TABLE public.{n} (\n'+',\n'.join(lines)+'\n);\n'
    out+=f'COMMENT ON TABLE public.{n} IS {sqlquote(t["title"]+"；"+t["purpose"])};\n'
    for c,typ,null in t['columns']:out+=f'COMMENT ON COLUMN public.{n}.{c} IS {sqlquote(MEANINGS[c])};\n'
    for i in t['indexes']:
        out+=f'CREATE '+('UNIQUE ' if i['unique'] else '')+f'INDEX {i["name"]} ON public.{n} USING btree ('+', '.join(i['fields'])+')'+(' WHERE '+i['where'] if i['where'] else '')+';\n'
    return out
def fk_sql(t,f):
    return f'ALTER TABLE public.{t["name"]} ADD CONSTRAINT {f["name"]} FOREIGN KEY ('+', '.join(f['fields'])+f') REFERENCES public.{f["parent"]} ('+', '.join(f['parent_fields'])+f') ON DELETE {f["delete"]} ON UPDATE RESTRICT'+(' DEFERRABLE INITIALLY DEFERRED' if f['deferred'] else '')+';'

OUT=BASE/'database-spec';OUT.mkdir(exist_ok=True)
all_sql='-- REVIEW CANDIDATE ONLY. Empty isolated database only; NOT an incremental migration.\nBEGIN;\nSET LOCAL search_path = public, pg_catalog;\nCREATE EXTENSION IF NOT EXISTS vector;\n'
all_sql+='\n'.join(table_sql(t) for t in tables)+'\n-- Add FKs after every referenced table and candidate key exists.\n'
all_sql+='\n'.join(fk_sql(t,f) for t in tables for f in t['fks'])+'\nCOMMIT;\n'
(OUT/'schema-review.sql').write_text(all_sql,encoding='utf-8')

for group in range(5):
    selected=[(i,t) for i,t in enumerate(tables) if (0 if i<11 else 1 if i<23 else 2 if i<28 else 3 if i<34 else 4)==group]
    text=f'# 第7章详细表设计：{domain(selected[0][0])}\n\n[返回说明书](../DATABASE_DESIGN.md)。字段、约束、索引与候选SQL由同一模型生成。全部属于待评审候选设计；只有4张身份表有现有迁移。SQL分块按表归属展示，完整执行顺序见[schema-review.sql](schema-review.sql)，不得按本页块顺序逐段执行。\n\n'
    for i,t in selected:
        n=t['name'];write='API写入；Worker仅执行所属任务的内容/任务更新' if i>=11 and i<23 else 'API或受控管理/清理命令写入'
        text+=f'## 7.{i+1} 表名：`{n}`\n\n**基本信息**\n\n- 中文名称：{t["title"]}。\n- 所属业务域与服务：{domain(i)}；FastAPI模块化单体持有，Worker按任务访问。\n- 表用途：{t["purpose"]}\n- 一条记录代表：{GRAINS[i]}；唯一业务身份见下方UNIQUE及部分唯一索引。\n- 主要读写场景：{write}；查询场景见索引表。\n- 预计规模与增长依据：待确认；须提供企业数、成员数、文档/片段数、调用量及保留期。\n- 实施状态：'+('当前已有迁移定义，但候选新增约束尚未迁移验证。' if n in BASELINE else '建议设计，未实现迁移。')+'\n\n**字段定义**\n\n| 字段名 | 业务含义 | 数据类型及长度/精度 | 可空 | 默认值及生成方式 | 约束 | 取值范围/枚举 | 敏感性及处理方式 |\n|---|---|---|---|---|---|---|---|\n'
        for c,typ,null in t['columns']:
            meaning=MEANINGS[c]
            if null and 'NULL' not in meaning:
                nulls={'accepted_at':'尚未接受','user_id':'JOIN不绑定重设账号','issuer_id':'平台发起邀请','platform_issuer_user_id':'企业成员发起邀请','management_department_id':'未指定管理部门','bound_version_id':'尚未绑定或已经解除绑定','effective_version_id':'尚无已发布版本','receipt_id':'原始文件已清理或尚未绑定','model_profile_id':'尚未选定向量模型','lease_until':'未持有执行租约','attempt_id':'尚未领取执行','error_code':'无已记录错误','profile_id':'尚未生成向量','published_at':'尚未成功投递','claim_until':'未领取或租约已释放','cursor':'尚未开始分页或无需游标','last_error':'无已记录错误','result_code':'尚未完成','result_resource_id':'尚无结果或结果无资源','body':'消息尚未完成或内容已撤销','client_request_id':'不是助手幂等请求','context_digest':'尚未形成入模上下文','prompt_version':'未调用生成模型','policy_version':'未使用策略生成','heartbeat_at':'尚未开始生成','version_id':'该任务或引用不使用文档版本','external_source_id':'内部来源引用','model':'搜索服务不指定模型','dimension':'不是Embedding服务','approved_at':'尚未批准','llm_profile_id':'未配置生成服务','embedding_profile_id':'未配置向量服务','search_profile_id':'未配置搜索服务','approved_by':'尚未决定或尚未批准','member_id':'系统后台操作','message_id':'非问答调用或消息已按保留规则清理','job_id':'非任务调用','price_version':'未配置价格','cost':'无法据已批准价格计算费用','currency':'无金额','actor_id':'系统操作或无法关联账号','target_id':'不针对单个资源','target_tenant_id':'全局平台操作','approval_reference':'未附外部审批记录','decided_at':'等待审批','exported_at':'尚未确认导出','consumed_at':'尚未消费','revoked_at':'尚未撤销','blocked_until':'当前未设阻断','excerpt':'未保留摘要','vector_payload':'尚未生成向量'}
                meaning+='；NULL表示'+nulls.get(c,'未产生该项数据，须按状态校验')
            dv=default(n,c)
            gen=('数据库 '+dv) if dv else ('应用生成UUID；数据库无默认值' if c=='id' else '无数据库默认值；应用显式提供'+('或NULL' if null else ''))
            refs=[r['name'] for r in t['constraints'] if c in r['fields']]+[f['name'] for f in t['fks'] if c in f['fields']]
            checks=[r['sql'] for r in t['constraints'] if r['kind']=='CHECK' and c in r['fields']]
            ranges='；'.join(checks) or ('UTC时间点；展示转用户时区' if typ=='timestamptz' else 'JSON对象，schema见下文' if typ=='jsonb' else '数据库类型范围；API额外校验长度与业务格式')
            text+='| '+ ' | '.join([f'`{c}`',meaning,f'`{typ}`','是' if null else '否',gen,'、'.join(refs) or 'NOT NULL或类型约束',ranges,sensitivity(n,c)])+' |\n'
        text+='\n**约束定义**\n\n| 约束名 | 类型 | 涉及字段 | 规则 | 业务目的 |\n|---|---|---|---|---|\n'
        for r in t['constraints']:text+=f'| `{r["name"]}` | {r["kind"]} | '+', '.join(r['fields'])+f' | `{r["sql"]}` | {r["why"]} |\n'
        for f in t['fks']:text+=f'| `{f["name"]}` | FOREIGN KEY | '+', '.join(f['fields'])+f' | 引用 `{f["parent"]}('+', '.join(f['parent_fields'])+f')`；DELETE {f["delete"]} / UPDATE RESTRICT'+('；延迟到事务结束检查' if f['deferred'] else '')+' | 保证存在性与租户/业务归属，不代替鉴权 |\n'
        text+='\n**索引定义**\n\n| 索引名 | 索引类型 | 字段及顺序 | 唯一性 | 对应查询 | 设计理由与代价 |\n|---|---|---|---|---|---|\n'
        for r in t['constraints']:
            if r['kind'] in {'PRIMARY KEY','UNIQUE'}:text+=f'| `{r["name"]}` | B-tree（约束自动建立） | '+', '.join(r['fields'])+' | 是 | 主键定位/业务键去重 | 保证身份；占空间并增加写放大，不再重复建同键索引 |\n'
        for ix_ in t['indexes']:text+=f'| `{ix_["name"]}` | B-tree'+('部分索引' if ix_['where'] else '')+' | '+', '.join(ix_['fields'])+('；WHERE '+ix_['where'] if ix_['where'] else '')+' | '+('是' if ix_['unique'] else '否')+f' | {ix_["query"]} | 支持左前缀查询或外键检查；增加写放大，须用实际计划评估 |\n'
        text+='\n**关联与生命周期**\n\n'+t['lifecycle']+'\n\n全部物理关联及ON DELETE/ON UPDATE行为已列于约束表；无外键的逻辑资源标识须由业务查询验证。'+('本表为追加写事实；仅按经确认保留策略执行受控批量归档/清理，不设置通用updated_at。' if n in IMMUTABLE else 'updated_at由每次实际变更的写入方维护，不能依赖DEFAULT自动更新。')+'\n\n**业务规则**\n\n- 数据库强制：上列类型、NULL、CHECK、唯一性及外键；不保证跨行状态转换和访问权限。\n- 应用负责：当前身份与租户鉴权、状态机、字段长度、敏感字段保护、修订推进及下述事务规则。\n- 跨进程：网络调用在短事务外执行；API与Worker都复核资源状态，不持有跨模型调用的行锁。\n'
        for c,typ,null in t['columns']:
            if typ=='jsonb':
                ex={'locator':{'page':1},'manifest':{'steps':[]},'payload':{'job_id':'UUID'},'rules':{'external_search':False},'snapshot':{'revision':1},'details':{'reason_code':'POLICY_DENIED'}}.get(c,{})
                text+=f'- `{c}`结构示例：`{json.dumps(ex,ensure_ascii=False)}`。示例为结构说明，不是默认值；DB仅校验object，应用按版本化Pydantic schema校验键、类型和必填项，禁止未知秘密字段。\n'
        text+='\n**DDL（候选，未执行）**\n\n```sql\n'+table_sql(t)+'\n'+ '\n'.join(fk_sql(t,f) for f in t['fks'])+'\n```\n\n'
    (OUT/f'{group+1:02d}-tables.md').write_text(text,encoding='utf-8')

# Every relationship is generated from actual FK metadata, not a separate handwritten graph.
er='# 实体关系图\n\n[返回说明书](../DATABASE_DESIGN.md)。由候选外键生成；跨图同名实体为同一张表。字段仅列主键和外键以控制图幅，完整字段见数据字典。\n'
for g in range(5):
    selected=[t for i,t in enumerate(tables) if (0 if i<11 else 1 if i<23 else 2 if i<28 else 3 if i<34 else 4)==g]
    included={t['name'] for t in selected}|{f['parent'] for t in selected for f in t['fks']}
    er+=f'\n## {domain(tables.index(selected[0]))}\n\n```mermaid\nerDiagram\n'
    for n in sorted(included):
        t=by[n];fcols={c for f in t['fks'] for c in f['fields']}
        er+=f'  {n} {{\n'
        for c,typ,null in t['columns']:
            if c=='id' or c in fcols:er+=f'    {typ.split("(")[0]} {c} '+('PK' if c=='id' else 'FK')+'\n'
        er+='  }\n'
    for t in selected:
        for f in t['fks']:
            nullable=any(c[2] for c in t['columns'] if c[0] in f['fields'])
            parent_card='o|' if nullable else '||'
            child_card='o|' if t['name']=='tenant_policy' and f['parent']=='tenant' else 'o{'
            er+=f'  {f["parent"]} {parent_card}--{child_card} {t["name"]} : "'+','.join(f['fields'])+'"\n'
    er+='```\n'
(OUT/'ER_DIAGRAMS.md').write_text(er,encoding='utf-8')
# Validations are structural only, not a server-side SQL execution claim.
assert len(tables)==39 and len(by)==39
allnames=set()
for t in tables:
    cols={c[0]:c[1] for c in t['columns']};assert len(cols)==len(t['columns'])
    for c in t['columns']:assert c[0] in MEANINGS,(t['name'],c)
    for item in t['constraints']+t['fks']+t['indexes']:
        assert item['name'] not in allnames,item['name'];allnames.add(item['name'])
        assert set(item['fields'])<=set(cols),(t['name'],item)
    for f in t['fks']:
        p=by[f['parent']];pcols={c[0]:c[1] for c in p['columns']}
        assert len(f['fields'])==len(f['parent_fields'])
        assert all(cols[a]==pcols[b] for a,b in zip(f['fields'],f['parent_fields'])),f
        assert any(c['fields']==f['parent_fields'] for c in p['constraints'] if c['kind'] in {'PRIMARY KEY','UNIQUE'}),f
print('PASS: 39 tables; unique SQL names; FK column types and referenced unique keys; field descriptions present.')
catalog='| 序号 | 业务域 | 表名 | 中文名称 | 单行数据含义 | 所属服务 | 数据敏感级别 | 预估规模及依据 |\n|---|---|---|---|---|---|---|---|\n'
for i,t in enumerate(tables):
    catalog+=f'| {i+1} | {domain(i)} | `{t["name"]}` | {t["title"]} | {t["purpose"]} | FastAPI模块化单体'+('/Worker' if 11<=i<23 else '')+' | '+('高敏' if t['name'] in {'app_user','session','invitation','mfa_recovery_code','auth_rate_limit'} else '内部/含敏感字段，按字段定义')+' | 待确认；以业务量×保留期和样本行大小估算 |\n'
template=(OUT/'OVERVIEW_TEMPLATE.md.in').read_text(encoding='utf-8')
(BASE/'DATABASE_DESIGN.md').write_text(template.replace('<!-- TABLE_CATALOG -->',catalog),encoding='utf-8')
print('Generated main document and five complete domain dictionaries, ER diagrams, review SQL.')
