import os
from pathlib import Path

import psycopg
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from routers.auth import router as auth_router

load_dotenv(Path(__file__).resolve().parents[2]/".env")

app = FastAPI(title="Enterprise AI Knowledge Base API")
app.include_router(auth_router)


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}

@app.get("/ready")
def ready() -> dict[str, str]:
    password = os.getenv("POSTGRES_PASSWORD")

    if not password:
        raise HTTPException(status_code=503, detail="Database password is not configured.")

    try:
        with psycopg.connect(
            host="127.0.0.1",
            port=5432,
            dbname="eakb",
            user="eakb",
            password=password,
            connect_timeout=5,
        ) as conn:
            conn.execute("SELECT 1").fetchone()
    except psycopg.Error as exc:
        raise HTTPException(status_code=503, detail="Database unavailabel") from exc

    return {"status": "ready"}
