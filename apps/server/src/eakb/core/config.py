"""配置加载、类型校验、缺失配置处理"""
import os
from dataclasses import dataclass
from pathlib import Path

from dotenv import load_dotenv

load_dotenv(Path(__file__).resolve().parents[5]/".env")

@dataclass(frozen=True)
class Settings:
    db_host: str = os.getenv("POSTGRES_HOST", "127.0.0.1")
    db_port: int = int(os.getenv("POSTGRES_PORT", "5432"))
    db_name: str = os.getenv("POSTGRES_DB", "eakb")
    db_user: str = os.getenv("POSTGRES_USER", "eakb")
    db_password: str = os.getenv("POSTGRES_PASSWORD", "")


settings = Settings()