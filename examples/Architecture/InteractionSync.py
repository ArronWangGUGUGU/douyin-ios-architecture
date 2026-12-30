"""本地事件回放。序号、版本与完整快照均由实验构造。"""
import sqlite3
from tempfile import TemporaryDirectory
from pathlib import Path


class Like:
    def __init__(self):
        self.confirmed = False
        self.version = 0
        self.latest = 0
        self.pending = None

    def tap(self, target):
        self.latest += 1
        self.pending = target
        return self.latest

    def reply(self, request, snapshot=None):
        if snapshot is not None:
            version, state = snapshot
            if version > self.version:
                self.version, self.confirmed = version, state
        if request == self.latest:
            self.pending = None

    @property
    def visible(self):
        return self.confirmed if self.pending is None else self.pending


def comment(db, post, revision, ids):
    # 输入是同一作品的一份完整快照。计数和明细同事务替换。
    with db:
        changed = db.execute("""
            INSERT INTO posts VALUES(?,?,?) ON CONFLICT(post) DO UPDATE SET
            revision=excluded.revision,total=excluded.total
            WHERE excluded.revision>posts.revision""", (post, revision, len(ids))).rowcount
        if changed:
            db.execute("DELETE FROM comments WHERE post=?", (post,))
            db.executemany("INSERT INTO comments VALUES(?,?)", [(post, i) for i in ids])


def receive(db, chat, seq, mid):
    # 服务端为每个会话分配从 1 开始的连续序号，重复投递保持相同映射。
    with db:
        db.execute("INSERT OR IGNORE INTO cursors VALUES(?,0,0)", (chat,))
        db.execute("INSERT INTO messages VALUES(?,?,?) ON CONFLICT(chat,mid) DO NOTHING",
                   (chat, seq, mid))
        actual = db.execute("SELECT seq FROM messages WHERE chat=? AND mid=?", (chat, mid)).fetchone()
        if actual != (seq,):
            raise ValueError("消息 ID 对应的序号变化")
        while db.execute("""UPDATE cursors SET contiguous=contiguous+1 WHERE chat=? AND
                          EXISTS(SELECT 1 FROM messages WHERE chat=cursors.chat
                                 AND seq=cursors.contiguous+1)""", (chat,)).rowcount:
            pass


def read_to(db, chat, seq):
    with db:
        db.execute("UPDATE cursors SET seen=max(seen,min(contiguous,?)) WHERE chat=?", (seq, chat))


if __name__ == "__main__":
    state = Like()
    one, two = state.tap(True), state.tap(False)
    state.reply(one, (1, True))
    assert state.visible is False
    state.reply(two)  # 最新操作明确失败，回到已确认的点赞态
    assert state.visible is True
    three = state.tap(False)
    state.reply(three, (2, False))
    state.reply(one, (1, True))
    assert not state.visible
    print("点赞：旧成功不覆盖新意图，失败回滚，重复旧回包被忽略")

    with TemporaryDirectory() as folder:
        path = Path(folder) / "events.sqlite"
        db = sqlite3.connect(path)
        db.executescript("""
            CREATE TABLE posts(post PRIMARY KEY, revision INTEGER, total INTEGER);
            CREATE TABLE comments(post, id, PRIMARY KEY(post,id));
            CREATE TABLE messages(chat,seq INTEGER,mid, PRIMARY KEY(chat,mid),UNIQUE(chat,seq));
            CREATE TABLE cursors(chat PRIMARY KEY,contiguous INTEGER,seen INTEGER);
        """)
        comment(db, "A", 1, [7])
        comment(db, "A", 2, [])
        comment(db, "A", 1, [7])
        comment(db, "B", 1, [7])
        assert db.execute("SELECT * FROM comments").fetchall() == [("B", 7)]
        assert db.execute("SELECT total FROM posts WHERE post='A'").fetchone() == (0,)
        print("评论：删除后旧快照不复活，跨作品 ID 隔离")

        receive(db, "x", 1, "m1")
        receive(db, "x", 3, "m3")
        read_to(db, "x", 3)
        assert db.execute("SELECT * FROM cursors").fetchone() == ("x", 1, 1)
        db.close()
        db = sqlite3.connect(path)
        receive(db, "x", 3, "m3")
        receive(db, "x", 2, "m2")
        assert db.execute("SELECT * FROM cursors").fetchone() == ("x", 3, 1)
        assert db.execute("SELECT count(*) FROM messages").fetchone() == (3,)
        read_to(db, "x", 3)
        read_to(db, "x", 2)
        receive(db, "y", 1, "m1")
        assert db.execute("SELECT * FROM cursors ORDER BY chat").fetchall() == [
            ("x", 3, 3), ("y", 1, 0)]
        db.close()
        print("消息：1、3、重开库、3、2，连续游标补至 3，已读单调，会话隔离")
