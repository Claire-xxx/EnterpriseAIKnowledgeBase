BEGIN;

-- 全局用户。同一个用户可以加入多家企业。
CREATE TABLE app_user(
    id uuid PRIMARY KEY,
    email_norm text NOT NULL UNIQUE,
    display_name varchar(100) NOT NULL,
    password_hash text NOT NULL,
    status text NOT NULL,
    password_changed_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT app_user_status_check
        CHECK (status IN ('ACTIVE', 'DISABLED'))
);

-- 企业。auth_revision 记录授权版本。
CREATE TABLE tenant (
    id uuid PRIMARY KEY,
    name varchar(200) NOT NULL,
    status text NOT NULL,
    auth_revision bigint NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT tenant_status_check
        CHECK (status IN ('ACTIVE', 'DISABLED')),
    CONSTRAINT tenant_auth_revision_check
        CHECK (auth_revision >= 0)
);

-- 企业成员。角色和成员状态按企业分别记录。
CREATE TABLE membership (
    id uuid PRIMARY KEY,
    tenant_id uuid NOT NULL,
    user_id uuid NOT NULL,
    role text NOT NULL,
    status text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT membership_tenant_fk
        FOREIGN KEY (tenant_id) REFERENCES tenant (id) ON DELETE RESTRICT,
    CONSTRAINT membership_user_fk
        FOREIGN KEY (user_id) REFERENCES app_user (id) ON DELETE RESTRICT,
    CONSTRAINT membership_tenant_user_unique
        UNIQUE (tenant_id, user_id),
    CONSTRAINT membership_tenant_id_unique
        UNIQUE (tenant_id, id),
    CONSTRAINT membership_role_check
        CHECK (role IN ('ADMIN', 'MEMBER')),
    CONSTRAINT membership_status_check
        CHECK (status IN ('ACTIVE', 'DISABLED'))
);

COMMIT;