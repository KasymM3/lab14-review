from datetime import datetime, timezone
from time import sleep

import psycopg

from db import connect, password


db_password = password()
while True:
    timestamp = datetime.now(timezone.utc).isoformat(timespec='milliseconds')
    try:
        with connect(db_password) as conn:
            note_id = conn.execute(
                'INSERT INTO notes(body) VALUES (%s) RETURNING note_id',
                ('registration exercise',),
            ).fetchone()[0]
        print(f'{timestamp} WRITTEN id={note_id}')
    except (OSError, psycopg.Error) as error:
        print(f'{timestamp} WRITE_FAILED {type(error).__name__}')
    sleep(2)
