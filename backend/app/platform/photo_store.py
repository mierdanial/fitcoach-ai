"""Private storage for progress photos, and image clean-up.

Photos are never given public URLs. They are stored under random keys and
streamed only through authorised API requests. Uploaded images are checked
to really be JPEG or PNG, and their metadata (camera EXIF, GPS location,
text comments) is removed before storage.
"""

import os
import secrets
import struct
import zlib
from pathlib import Path

from . import errors

MAX_BYTES = 8 * 1024 * 1024


class LocalPhotoStore:
    """Files in a private directory outside anything the web server serves.
    Production can swap in a private cloud bucket with the same three calls."""

    def __init__(self, root: Path):
        self.root = Path(root)

    def _path(self, key: str) -> Path:
        if not key or any(c not in "0123456789abcdef" for c in key):
            raise ValueError("bad storage key")
        return self.root / key[:2] / key

    def put(self, data: bytes) -> str:
        key = secrets.token_hex(20)
        path = self._path(key)
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(".tmp")
        tmp.write_bytes(data)
        os.replace(tmp, path)
        return key

    def get(self, key: str) -> bytes:
        return self._path(key).read_bytes()

    def delete(self, key: str) -> None:
        try:
            self._path(key).unlink()
        except FileNotFoundError:
            pass


def photo_store() -> LocalPhotoStore:
    from ..config import get_settings
    return LocalPhotoStore(get_settings().resolved_media_dir)


# ------------------------------------------------------------- image clean-up

_JPEG_DROP = {0xE1, 0xED, 0xFE}  # APP1 (EXIF/XMP), APP13 (IPTC), COM
_PNG_DROP = {b"eXIf", b"tEXt", b"zTXt", b"iTXt", b"tIME"}


def _clean_jpeg(data: bytes) -> bytes:
    out = bytearray(b"\xff\xd8")
    i = 2
    while i < len(data):
        if data[i] != 0xFF:
            raise ValueError("bad marker")
        marker = data[i + 1]
        if marker == 0xD8 or 0xD0 <= marker <= 0xD7 or marker == 0x01:
            i += 2
            continue
        if marker == 0xD9:  # end of image
            out += data[i:i + 2]
            return bytes(out)
        length = struct.unpack(">H", data[i + 2:i + 4])[0]
        if length < 2 or i + 2 + length > len(data):
            raise ValueError("bad segment")
        segment = data[i:i + 2 + length]
        if marker == 0xDA:  # start of scan: copy the rest unchanged
            out += data[i:]
            return bytes(out)
        if marker not in _JPEG_DROP:
            out += segment
        i += 2 + length
    raise ValueError("no image data")


def _clean_png(data: bytes) -> bytes:
    out = bytearray(data[:8])
    i, seen_ihdr = 8, False
    while i + 12 <= len(data):
        length = struct.unpack(">I", data[i:i + 4])[0]
        kind = data[i + 4:i + 8]
        end = i + 12 + length
        if end > len(data):
            raise ValueError("truncated chunk")
        chunk = data[i:end]
        if zlib.crc32(kind + data[i + 8:i + 8 + length]) & 0xFFFFFFFF != struct.unpack(
                ">I", data[end - 4:end])[0]:
            raise ValueError("bad crc")
        if not seen_ihdr and kind != b"IHDR":
            raise ValueError("missing header")
        seen_ihdr = True
        if kind not in _PNG_DROP:
            out += chunk
        i = end
        if kind == b"IEND":
            return bytes(out)
    raise ValueError("no end chunk")


def clean_image(data: bytes) -> tuple[bytes, str]:
    """Validate and strip metadata. Returns (clean bytes, content type)."""
    if not data:
        raise errors.invalid("invalid_image", "The photo is empty.")
    if len(data) > MAX_BYTES:
        raise errors.invalid("too_large", "Photos must be 8 MB or smaller.")
    try:
        if data[:3] == b"\xff\xd8\xff":
            return _clean_jpeg(data), "image/jpeg"
        if data[:8] == b"\x89PNG\r\n\x1a\n":
            return _clean_png(data), "image/png"
    except (ValueError, struct.error, IndexError):
        raise errors.invalid("invalid_image", "That file is not a readable photo.")
    raise errors.invalid("invalid_image", "Photos must be JPEG or PNG images.")
