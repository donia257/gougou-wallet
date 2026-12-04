import os
import re
from pathlib import Path
from typing import Literal

from fastapi import APIRouter, HTTPException
from fastapi.responses import FileResponse
from pydantic import BaseModel, ConfigDict, Field

MAX_APK_BYTES = 256 * 1024 * 1024
VERSION_PATTERN = r"(?:0|[1-9][0-9]{0,5})(?:\.(?:0|[1-9][0-9]{0,5})){2}"
FILENAME = re.compile(rf"gougou-wallet-v{VERSION_PATTERN}-android-arm64\.apk")
DEFAULT_RELEASE_DIR = "/opt/wangwang-sync/releases/android"
router = APIRouter(prefix="/v1/updates/android", tags=["Android updates"])


class AndroidRelease(BaseModel):
    model_config = ConfigDict(strict=True, extra="forbid")
    version: str = Field(pattern=rf"^{VERSION_PATTERN}$")
    build: int = Field(ge=1, le=2_100_000_000)
    abi: Literal["arm64-v8a"]
    size: int = Field(ge=1, le=MAX_APK_BYTES)
    sha256: str = Field(pattern=r"^[0-9a-f]{64}$", min_length=64, max_length=64)
    notes: str = Field(max_length=6000)

    @property
    def filename(self) -> str:
        return f"gougou-wallet-v{self.version}-android-arm64.apk"


def release_dir() -> Path:
    return Path(os.environ.get("ANDROID_RELEASES_DIR", DEFAULT_RELEASE_DIR))


def read_latest(root: Path) -> AndroidRelease:
    with (root / "latest.json").open("rb") as source:
        raw = source.read(65537)
    if len(raw) > 65536:
        raise ValueError("release metadata exceeds limit")
    return AndroidRelease.model_validate_json(raw)


@router.get("/latest")
def latest() -> AndroidRelease:
    root = release_dir()
    try:
        release = read_latest(root)
        package = root / release.filename
        if package.is_symlink() or not package.is_file() or package.stat().st_size != release.size:
            raise ValueError("release package is absent or incomplete")
        return release
    except FileNotFoundError:
        raise HTTPException(404, "no release published") from None
    except (OSError, ValueError):
        raise HTTPException(503, "release unavailable") from None


@router.get("/{filename}")
def download(filename: str):
    if FILENAME.fullmatch(filename) is None:
        raise HTTPException(404, "release not found")
    root = release_dir().resolve()
    package = root / filename
    if package.is_symlink() or not package.is_file():
        raise HTTPException(404, "release not found")
    return FileResponse(
        package,
        media_type="application/vnd.android.package-archive",
        filename=filename,
        headers={"Cache-Control": "public, max-age=86400, immutable"},
    )
