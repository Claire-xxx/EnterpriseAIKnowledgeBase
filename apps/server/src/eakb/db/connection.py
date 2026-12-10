from collections.abc import Iterator

import psycopg

from psycopg import Connection
from contextlib import contextmanager

from eakb.core.config import settings

@contextmanager
def get_connection() -> Iterator[Connection]:
    if not settings.db_password:
        raise RuntimeError("POSTGRES_PASSWORD is not configured")

    with psycopg.connect(
        host = settings.db_host,
        port = settings.db_port,
        dbname = settings.db_name,
        user = settings.db_user,
        password = settings.db_password,
        connect_timeout = 5,
    ) as conn:
        yield conn