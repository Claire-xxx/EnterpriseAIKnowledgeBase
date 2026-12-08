"""Create a disposable member account for local login development."""

import os
from getpass import getpass
from pathlib import Path
from uuid import uuid4

import psycopg
from argon2 import PasswordHasher
from dotenv import load_dotenv


def main() -> None:
    load_dotenv(Path(__file__).resolve().parents[2] / ".env")
    database_password = os.getenv("POSTGRES_PASSWORD")
    if not database_password:
        raise SystemExit("POSTGRES_PASSWORD is missing.")

    email = "login-test@example.test"
    password = getpass("Test account password (12-128 characters): ")
    if not 12 <= len(password) <= 128:
        raise SystemExit("Test password must have 12-128 characters.")
    if password != getpass("Confirm test account password: "):
        raise SystemExit("Passwords do not match.")

    password_hash = PasswordHasher().hash(password)
    user_id, tenant_id, membership_id = uuid4(), uuid4(), uuid4()

    with psycopg.connect(
        host="127.0.0.1", port=5432, dbname="eakb", user="eakb",
        password=database_password, connect_timeout=5,
    ) as conn:
        user = conn.execute(
            """
            INSERT INTO app_user
                (id, email_norm, display_name, password_hash, status, password_changed_at)
            VALUES (%s, %s, %s, %s, 'ACTIVE', CURRENT_TIMESTAMP)
            ON CONFLICT (email_norm) DO NOTHING
            RETURNING id
            """,
            (user_id, email, "Login Test User", password_hash),
        ).fetchone()
        if user is None:
            raise SystemExit(f"{email} already exists.")

        conn.execute(
            "INSERT INTO tenant (id, name, status) VALUES (%s, %s, 'ACTIVE')",
            (tenant_id, "Login Test Tenant"),
        )
        conn.execute(
            """
            INSERT INTO membership (id, tenant_id, user_id, role, status)
            VALUES (%s, %s, %s, 'MEMBER', 'ACTIVE')
            """,
            (membership_id, tenant_id, user_id),
        )

    print(f"Created {email} as a MEMBER of Login Test Tenant.")


if __name__ == "__main__":
    main()
