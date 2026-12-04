import hashlib
import hmac
import json
import os
import secrets
import sqlite3
import threading
import time
from contextlib import asynccontextmanager, contextmanager
from typing import Annotated

from fastapi import FastAPI, Header, HTTPException, Request, Response
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict, Field
from android_updates import router as android_updates

MAX_BODY = 16 * 1024 * 1024
SESSION_AGE = 90 * 86400
DB_PATH = os.environ.get("LEDGER_DB", "ledger.sqlite3")
ATTEMPTS = {}
ATTEMPTS_LOCK = threading.Lock()


@contextmanager
def database():
    db = sqlite3.connect(DB_PATH, timeout=10)
    try:
        db.execute("PRAGMA foreign_keys=ON")
        with db:
            yield db
    finally:
        db.close()


@asynccontextmanager
async def lifespan(_app):
    with database() as db:
        db.execute("PRAGMA journal_mode=WAL")
        db.executescript("""
          CREATE TABLE IF NOT EXISTS users (
            username TEXT PRIMARY KEY, salt BLOB NOT NULL, password BLOB NOT NULL
          );
          CREATE TABLE IF NOT EXISTS sessions (
            token_hash BLOB PRIMARY KEY, username TEXT NOT NULL REFERENCES users,
            expires INTEGER NOT NULL
          );
          CREATE TABLE IF NOT EXISTS ledgers (
            username TEXT PRIMARY KEY REFERENCES users, revision INTEGER NOT NULL,
            ledger TEXT NOT NULL
          );
        """)
    yield


app = FastAPI(title="Wangwang Wallet Sync API", version="1.0", lifespan=lifespan)
app.include_router(android_updates)


@app.exception_handler(RequestValidationError)
async def invalid_request(_request, _error):
    return JSONResponse({"detail": "invalid request"}, status_code=422)


class Credentials(BaseModel):
    model_config = ConfigDict(extra="forbid")
    username: str = Field(pattern=r"^[a-z0-9][a-z0-9._-]{2,31}$")
    password: str = Field(min_length=8, max_length=128)


class RegistrationCredentials(Credentials):
    password: str = Field(min_length=8, max_length=16)


class PasswordUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    current_password: str = Field(min_length=8, max_length=128)
    new_password: str = Field(min_length=8, max_length=16)


class Snapshot(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    revision: int = Field(ge=0, le=2**53 - 1)
    ledger: dict


class CloudLedger(BaseModel):
    revision: int
    ledger: dict | None


class Session(BaseModel):
    username: str
    token: str


def pack_password(password, salt):
    return hashlib.scrypt(password.encode(), salt=salt, n=2**16, r=8, p=2,
                          maxmem=100 * 1024 * 1024)


def digest(token):
    return hashlib.sha256(token.encode()).digest()


def guard_auth(request, username):
    now = time.monotonic()
    client = request.client.host if request.client else "unknown"
    keys = (("ip", client), ("account", username), ("global", "all"))
    with ATTEMPTS_LOCK:
        for key, (expiry, _) in list(ATTEMPTS.items()):
            if expiry <= now:
                del ATTEMPTS[key]
        for key, limit in zip(keys, (30, 12, 180)):
            expiry, count = ATTEMPTS.get(key, (now + 60, 0))
            if count >= limit:
                raise HTTPException(429, "too many attempts", headers={"Retry-After": str(max(1, int(expiry - now)))})
        for key in keys:
            expiry, count = ATTEMPTS.get(key, (now + 60, 0))
            ATTEMPTS[key] = (expiry, count + 1)


def create_session(db, username):
    token = secrets.token_urlsafe(32)
    now = int(time.time())
    db.execute("DELETE FROM sessions WHERE expires <= ?", (now,))
    db.execute("INSERT INTO sessions VALUES (?, ?, ?)", (digest(token), username, now + SESSION_AGE))
    return Session(username=username, token=token)


def authenticated(db, authorization):
    if authorization is not None and authorization.startswith("Bearer "):
        token = authorization[7:]
        if len(token) == 43 and token.isascii():
            token_hash = digest(token)
            row = db.execute(
                "SELECT username FROM sessions WHERE token_hash = ? AND expires > ?",
                (token_hash, int(time.time())),
            ).fetchone()
            if row:
                return row[0], token_hash
    raise HTTPException(401, "authentication required")


@app.middleware("http")
async def request_limits(request, call_next):
    if request.method in {"PUT", "POST"}:
        if request.headers.get("content-type", "").split(";")[0].strip().lower() != "application/json":
            return JSONResponse({"detail": "JSON required"}, 415)
        limit = MAX_BODY if request.url.path == "/v1/ledger" else 4096
        data = bytearray()
        async for chunk in request.stream():
            if len(data) + len(chunk) > limit:
                return JSONResponse({"detail": "body too large"}, 413)
            data.extend(chunk)
        request._body = bytes(data)
    response = await call_next(request)
    response.headers.setdefault("Cache-Control", "no-store")
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["X-Frame-Options"] = "DENY"
    return response


password_slots = threading.BoundedSemaphore(2)
dummy_salt = secrets.token_bytes(16)


def limited_password(password, salt):
    if not password_slots.acquire(blocking=False):
        raise HTTPException(429, "too many attempts", headers={"Retry-After": "2"})
    try:
        return pack_password(password, salt)
    finally:
        password_slots.release()


@app.get("/v1/health")
def health():
    return {"status": "ok"}


@app.post("/v1/accounts", status_code=201)
def register(data: RegistrationCredentials, request: Request, response: Response) -> Session:
    guard_auth(request, data.username)
    salt = secrets.token_bytes(16)
    password = limited_password(data.password, salt)
    with database() as db:
        try:
            db.execute("INSERT INTO users VALUES (?, ?, ?)", (data.username, salt, password))
        except sqlite3.IntegrityError:
            raise HTTPException(409, "username unavailable")
        response.headers["Location"] = "/v1/account"
        return create_session(db, data.username)


@app.get("/v1/account")
def account(authorization: Annotated[str | None, Header()] = None):
    with database() as db:
        username, _ = authenticated(db, authorization)
        return {"username": username}


@app.put("/v1/account/password", status_code=204)
def change_password(
    data: PasswordUpdate,
    request: Request,
    authorization: Annotated[str | None, Header()] = None,
):
    with database() as db:
        username, token_hash = authenticated(db, authorization)
        salt, previous = db.execute(
            "SELECT salt, password FROM users WHERE username = ?", (username,)
        ).fetchone()
    guard_auth(request, username)
    current = limited_password(data.current_password, salt)
    if not hmac.compare_digest(previous, current):
        raise HTTPException(403, "incorrect current password")
    if data.current_password == data.new_password:
        raise HTTPException(422, "new password must differ")
    new_salt = secrets.token_bytes(16)
    replacement = limited_password(data.new_password, new_salt)
    with database() as db:
        db.execute("BEGIN IMMEDIATE")
        authenticated(db, authorization)
        updated = db.execute(
            "UPDATE users SET salt = ?, password = ? WHERE username = ? AND salt = ?",
            (new_salt, replacement, username, salt),
        )
        if updated.rowcount != 1:
            raise HTTPException(409, "password changed")
        db.execute(
            "DELETE FROM sessions WHERE username = ? AND token_hash != ?",
            (username, token_hash),
        )
    return Response(status_code=204)


@app.post("/v1/sessions")
def login(data: Credentials, request: Request) -> Session:
    guard_auth(request, data.username)
    with database() as db:
        row = db.execute("SELECT salt, password FROM users WHERE username = ?", (data.username,)).fetchone()
    password = limited_password(data.password, row[0] if row else dummy_salt)
    if row is None or not hmac.compare_digest(row[1], password):
        raise HTTPException(401, "invalid credentials")
    with database() as db:
        db.execute("BEGIN IMMEDIATE")
        current = db.execute("SELECT salt FROM users WHERE username = ?", (data.username,)).fetchone()
        if current is None or current[0] != row[0]:
            raise HTTPException(401, "invalid credentials")
        return create_session(db, data.username)


@app.delete("/v1/sessions/current", status_code=204)
def logout(authorization: Annotated[str | None, Header()] = None):
    with database() as db:
        _, token_hash = authenticated(db, authorization)
        db.execute("DELETE FROM sessions WHERE token_hash = ?", (token_hash,))
    return Response(status_code=204)


@app.get("/v1/ledger")
def read_ledger(
    response: Response,
    authorization: Annotated[str | None, Header()] = None,
    if_none_match: Annotated[str | None, Header()] = None,
) -> CloudLedger:
    with database() as db:
        username, _ = authenticated(db, authorization)
        row = db.execute("SELECT revision, ledger FROM ledgers WHERE username = ?", (username,)).fetchone()
    etag = f'"{row[0] if row else 0}"'
    if if_none_match == etag:
        return Response(status_code=304, headers={"ETag": etag})
    response.headers["ETag"] = etag
    if row is None:
        return CloudLedger(revision=0, ledger=None)
    return CloudLedger(revision=row[0], ledger=json.loads(row[1]))


@app.put("/v1/ledger", status_code=204)
def write_ledger(data: Snapshot, authorization: Annotated[str | None, Header()] = None):
    ledger = data.ledger
    if (type(ledger.get("version")) is not int or ledger["version"] != 3
            or not all(isinstance(ledger.get(key), list) for key in
                       ("accounts", "entries", "categories", "importBatches"))
            or not ledger["accounts"] or not isinstance(ledger.get("budgets"), dict)
            or not isinstance(ledger.get("lastAccountId"), str)):
        raise HTTPException(422, "invalid ledger format")
    try:
        encoded = json.dumps(ledger, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
        encoded.encode("utf-8")
    except (ValueError, UnicodeError, RecursionError):
        raise HTTPException(422, "invalid ledger encoding")
    with database() as db:
        db.execute("BEGIN IMMEDIATE")
        username, _ = authenticated(db, authorization)
        row = db.execute("SELECT revision FROM ledgers WHERE username = ?", (username,)).fetchone()
        revision = row[0] if row else 0
        if revision != data.revision:
            raise HTTPException(409, "ledger changed")
        db.execute(
            """INSERT INTO ledgers VALUES (?, ?, ?) ON CONFLICT(username)
               DO UPDATE SET revision=excluded.revision, ledger=excluded.ledger""",
            (username, revision + 1, encoded),
        )
    return Response(status_code=204)
