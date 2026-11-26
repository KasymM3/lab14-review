from pathlib import Path

import psycopg


def password():
    return Path('/run/secrets/app_db_password').read_text().strip()


def connect(db_password):
    return psycopg.connect(
        host=Path('/config/db_host').read_text().strip(),
        dbname=Path('/config/db_name').read_text().strip(),
        user='app',
        password=db_password,
        connect_timeout=2,
        options='-c statement_timeout=1500',
    )
