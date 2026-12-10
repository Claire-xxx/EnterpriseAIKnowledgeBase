import psycopg
from fastapi import FastAPI, HTTPException

from eakb.core.config import settings
from eakb.db.connection import get_connection
from eakb.api.router import api_router

app = FastAPI(title = "Enterprise AI Knowledge Base API")

# 放在 app = FastAPI(...) 后面
app.include_router(api_router) # 三层路径拼起来是 /api/v1 + /auth + /login，最终仍是 POST /api/v1/auth/login

@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}

@app.get("/ready")
def ready() -> dict[str, str]:
    if not settings.db_password:
        raise HTTPException(status_code=503, detail="Database password is not configured")

    try:
        with get_connection() as conn:
            conn.execute("SELECT 1").fetchone()
    except psycopg.Error as exc:
        raise HTTPException(status_code=503, detail="Database unavailable") from exc
    return {"status": "ready"}