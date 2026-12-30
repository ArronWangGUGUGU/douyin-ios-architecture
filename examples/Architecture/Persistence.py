"""Two real SQLite connections to a disposable database. No app data."""
from contextlib import closing
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory


def run(writer, reader):
    assert writer.execute("PRAGMA journal_mode=WAL").fetchone()[0] == "wal"
    writer.executescript("""
        CREATE TABLE item(account INTEGER, id INTEGER, stamp INTEGER NOT NULL,
                          PRIMARY KEY(account, id));
        CREATE INDEX timeline ON item(account, stamp DESC, id DESC);
    """)
    writer.executemany("INSERT INTO item VALUES(?,?,?)",
                       [(1, 8, 99), (1, 7, 98), (1, 6, 98), (1, 5, 97), (2, 90, 110)])
    query = "SELECT id,stamp FROM item WHERE account=? "
    order = " ORDER BY stamp DESC,id DESC LIMIT 2"

    def page(condition="", *args, tail=""):
        return list(reader.execute(query + condition + order + tail, (1, *args)))

    reader.execute("BEGIN")
    first = page()
    assert first == [(8, 99), (7, 98)]
    writer.execute("INSERT INTO item VALUES(1,9,100)")
    assert page() == first  # read transaction retains the original snapshot
    reader.execute("COMMIT")
    assert page() == [(9, 100), (8, 99)]

    last_id, stamp = first[-1]
    offset = page(tail=" OFFSET 2")
    strict = page("AND stamp < ?", stamp)
    cursor = "AND (stamp,id) < (?,?)"
    seek = page(cursor, stamp, last_id)
    assert offset == [(7, 98), (6, 98)]
    assert strict == [(5, 97)]
    assert seek == [(6, 98), (5, 97)]
    print("SQLite", sqlite3.sqlite_version, "offset", offset, "time", strict, "cursor", seek)
    print(reader.execute("EXPLAIN QUERY PLAN " + query + cursor + order,
                         (1, stamp, last_id)).fetchall())

    # Moving an already displayed row behind the boundary breaks the invariant.
    writer.execute("UPDATE item SET stamp=96 WHERE id=8 AND account=1")
    assert page(cursor, 97, 5) == [(8, 96)]
    print("PASS: snapshot, insertion, tie, account isolation, mutable order counterexample")


if __name__ == "__main__":
    with TemporaryDirectory() as folder:
        path = Path(folder) / "timeline.db"
        with closing(sqlite3.connect(path, isolation_level=None)) as write:
            with closing(sqlite3.connect(path, isolation_level=None)) as read:
                run(write, read)
