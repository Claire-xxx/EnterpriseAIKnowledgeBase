# Enterprise AI Knowledge Base（EAKB）

EAKB 是一个面向企业的 AI 知识库项目。用户可以上传企业文档，在企业、部门和知识库的授权范围内跨库提问，并查看回答引用的来源。问答可使用外部公开知识，回答会区分内部和外部来源。

V1.1 文档补充稿已整理，待业务、安全、技术和运维负责人复核。允许工程初始化及合成数据原型；核心实现与真实数据接入按准入条件执行。PoC 未有实测报告，不能视为技术验证通过。

设计入口：[可行性与选型](docs/04-architecture/TECHNICAL_FEASIBILITY.md) · [系统架构](docs/04-architecture/SYSTEM_ARCHITECTURE.md) · [详细设计](docs/05-design/DETAILED_DESIGN.md)

## 目录结构

标有「规划」的路径将在后续工程阶段按需创建。

```text
EnterpriseAIKnowledgeBase/
├── apps/                       # 应用代码
│   ├── web/                    # Vue 前端（规划）
│   ├── server/                 # FastAPI 业务后端（规划）
│   └── worker/                 # Celery 异步任务（规划）
├── packages/                   # 共享代码、公共类型和工具（规划）
│   ├── shared-types/           # 公共类型定义（规划）
│   └── shared-utils/           # 通用工具（规划）
├── docs/                       # 项目全生命周期文档
│   ├── 00-context/             # 开发记录和背景
│   ├── 01-project/             # 项目章程
│   ├── 02-requirements/        # 业务需求
│   ├── 03-product/             # 产品需求（PRD）
│   ├── 04-architecture/        # 系统架构、技术可行性、选型与风险
│   │   └── ADR/                # 架构决策记录
│   └── 05-design/              # 详细设计
├── infrastructure/             # 基础设施配置
│   ├── docker/                 # 容器构建配置（规划）
│   ├── nginx/                  # 反向代理配置（规划）
│   ├── postgres/               # 数据库配置（规划）
│   └── redis/                  # 缓存和任务队列配置（规划）
├── scripts/                    # 开发、初始化和运维脚本（规划）
├── tests/                      # 跨模块测试
│   ├── integration/            # 集成测试（规划）
│   └── e2e/                    # 端到端测试（规划）
├── .env.example                # 环境变量模板（规划）
├── .gitignore                  # Git 忽略规则（规划）
├── docker-compose.yml          # 本地及初期部署编排（规划）
├── Makefile                    # 常用开发命令（规划）
└── README.md                   # 项目说明和文档入口
```

文档入口：[开发记录](docs/00-context/DEVELOPMENT_CHAT.md) · [项目章程](docs/01-project/PROJECT_CHARTER.md) · [业务需求](docs/02-requirements/BUSINESS_REQUIREMENTS.md) · [PRD](docs/03-product/PRD.md) · [技术方案](docs/04-architecture/TECH_STACK.md)

## 推荐架构

首期建议采用 **Vue 3 + TypeScript 前端、FastAPI 模块化单体后端和独立 Celery Worker**，通过 Docker Compose 编排部署。

- **文档入库**：后端校验上传并登记文档，使用 Redis 分发任务，由 Worker 异步解析、切片和生成向量。原始文件存入 MinIO 或 S3 兼容对象存储。
- **知识问答**：后端先确定用户可访问的知识库范围，再通过自定义 RAG 从 PostgreSQL + pgvector 检索相关片段，由模型生成带来源的回答。历史会话读取和继续追问时会重新校验权限。

项目范围和功能见 [PRD](docs/03-product/PRD.md)，验证计划见[技术可行性分析](docs/04-architecture/TECHNICAL_FEASIBILITY.md)。

## **项目研发路线图**

1. **阶段 0：项目立项**

   明确业务背景、目标、项目范围和成功标准。

2. **阶段 1：业务需求分析**

   用户角色、业务场景、核心流程、业务规则、需求边界。

3. **阶段 2：PRD 产品需求文档**

   功能需求、用户故事、页面需求、异常流程、验收标准。

4. **阶段 3：技术可行性分析与选型**

   技术栈、模型方案、RAG 方案、基础设施选型。

5. **阶段 4：系统架构设计**

   业务架构、应用架构、技术架构、数据架构、部署架构。

6. **阶段 5：详细设计**

   数据库 ER 图、表结构、API、模块职责、核心流程。

7. **阶段 6：工程初始化**

   Git、前后端工程、环境配置、代码规范、CI。

8. **阶段 7：核心功能开发**

   用户、组织、知识库、文档处理、RAG、AI 对话。

9. **阶段 8：企业级能力完善**

   在首期核心功能已实现租户隔离、权限和异步任务的基础上，完善审计、限流和可观测性。

10. **阶段 9：测试与质量保障**

    单元测试、集成测试、E2E、性能测试、AI 评测。

11. **阶段 10：部署与上线**

    Docker、Nginx、HTTPS、生产配置、数据库备份。

12. **阶段 11：最终交付**

    项目文档、测试报告、部署手册、项目交付检查。

## V1.1 补充文档入口

- [项目目标目录与功能职责](docs/05-design/PROJECT_STRUCTURE.md)：前后端、Worker、共享配置、调用边界与分期实施。

- [实施补充基线与待确认决策](docs/05-design/IMPLEMENTATION_BASELINE.md)
- [数据库设计](docs/05-design/DATABASE_DESIGN.md) · [API契约](docs/05-design/API_CONTRACT.md)
- [测试计划与追踪矩阵](docs/06-testing/TEST_PLAN.md)
- [部署运维手册](docs/07-deployment/DEPLOYMENT_OPERATIONS.md)
- [交付检查清单](docs/08-delivery/DELIVERY_CHECKLIST.md) · [变更记录](docs/CHANGELOG.md)

以上为设计规格，应用代码、迁移及部署配置仍待实现。
