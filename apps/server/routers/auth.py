import os

import psycopg
from fastapi import APIRouter, HTTPException
from pydantic import BaseModel, Field, SecretStr

router = APIRouter(prefix="/api/v1/auth", tags=["认证"])


class LoginRequest(BaseModel):
    email: str = Field(min_length=1, max_length=254)
    password: SecretStr
    otp: SecretStr | None = None


@router.post("/login")
def login(payload: LoginRequest) -> None:
    email_norm = payload.email.strip().lower()
    database_password = os.getenv("POSTGRES_PASSWORD")
    if not database_password:
        raise HTTPException(status_code=503, detail="Database password is not configured")

    try:
        with psycopg.connect(
            host="127.0.0.1",
            port=5432,
            dbname="eakb",
            user="eakb",
            password=database_password,
            connect_timeout=5,
        ) as conn:
            user = conn.execute(
                """
                SELECT id, password_hash, status
                FROM app_user
                WHERE email_norm = %s
                """,
                (email_norm,),
            ).fetchone()
    except psycopg.Error as exc:
        raise HTTPException(status_code=503, detail="Database unavailable") from exc

    if user is None or user[2] != "ACTIVE":
        raise HTTPException(status_code=401, detail="INVALID_CREDENTIALS")

    raise HTTPException(status_code=501, detail="Password verification is not implemented yet")
