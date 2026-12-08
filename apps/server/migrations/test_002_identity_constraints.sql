BEGIN;

DO $$
DECLARE
    test_user_id uuid := gen_random_uuid();
    test_tenant_id uuid := gen_random_uuid();
    missing_id uuid := gen_random_uuid();
    rejected_constraint text;
BEGIN
    INSERT INTO app_user (
        id, email_norm, display_name, password_hash, status, password_changed_at
    ) VALUES (
        test_user_id, 'migration-' || test_user_id::text || '@example.test',
        'Migration Test User', 'test-only-placeholder', 'ACTIVE', CURRENT_TIMESTAMP
    );

    INSERT INTO tenant (id, name, status)
    VALUES (test_tenant_id, 'Migration Test Tenant', 'ACTIVE');

    INSERT INTO membership (id, tenant_id, user_id, role, status)
    VALUES (gen_random_uuid(), test_tenant_id, test_user_id, 'ADMIN', 'ACTIVE');

    RAISE NOTICE 'PASS: valid membership accepted';

    -- 换一个成员 ID，验证被拒绝的是重复的企业和用户组合。
    BEGIN
        INSERT INTO membership (id, tenant_id, user_id, role, status)
        VALUES (gen_random_uuid(), test_tenant_id, test_user_id, 'MEMBER', 'ACTIVE');

        RAISE EXCEPTION 'FAIL: duplicate membership was accepted';
    EXCEPTION WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS rejected_constraint = CONSTRAINT_NAME;
        IF rejected_constraint <> 'membership_tenant_user_unique' THEN
            RAISE;
        END IF;
        RAISE NOTICE 'PASS: duplicate membership rejected';
    END;

    -- 修改现有成员的角色，单独验证角色约束。
    BEGIN
        UPDATE membership
        SET role = 'OWNER'
        WHERE tenant_id = test_tenant_id AND user_id = test_user_id;

        RAISE EXCEPTION 'FAIL: invalid role was accepted';
    EXCEPTION WHEN check_violation THEN
        GET STACKED DIAGNOSTICS rejected_constraint = CONSTRAINT_NAME;
        IF rejected_constraint <> 'membership_role_check' THEN
            RAISE;
        END IF;
        RAISE NOTICE 'PASS: invalid role rejected';
    END;

    BEGIN
        INSERT INTO membership (id, tenant_id, user_id, role, status)
        VALUES (gen_random_uuid(), test_tenant_id, missing_id, 'MEMBER', 'ACTIVE');

        RAISE EXCEPTION 'FAIL: missing user was accepted';
    EXCEPTION WHEN foreign_key_violation THEN
        GET STACKED DIAGNOSTICS rejected_constraint = CONSTRAINT_NAME;
        IF rejected_constraint <> 'membership_user_fk' THEN
            RAISE;
        END IF;
        RAISE NOTICE 'PASS: missing user rejected';
    END;

    BEGIN
        INSERT INTO membership (id, tenant_id, user_id, role, status)
        VALUES (gen_random_uuid(), missing_id, test_user_id, 'MEMBER', 'ACTIVE');

        RAISE EXCEPTION 'FAIL: missing tenant was accepted';
    EXCEPTION WHEN foreign_key_violation THEN
        GET STACKED DIAGNOSTICS rejected_constraint = CONSTRAINT_NAME;
        IF rejected_constraint <> 'membership_tenant_fk' THEN
            RAISE;
        END IF;
        RAISE NOTICE 'PASS: missing tenant rejected';
    END;
END;
$$;

ROLLBACK;