"""API总路由, 注册业务路由及版本前缀"""
from fastapi import APIRouter

from eakb.modules.auth.router import router as auth_router

api_router = APIRouter(prefix="/api/v1")
api_router.include_router(auth_router)