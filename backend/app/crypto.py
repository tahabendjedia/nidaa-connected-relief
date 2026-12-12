import base64
import binascii
import hashlib
import json
import os
import time

from nacl.exceptions import CryptoError
from nacl.public import PrivateKey, SealedBox
from nacl.signing import SigningKey

# Header fields a relay can read but must not change; the sealed body repeats them.
PROTECTED_HEADER_FIELDS = ("message_id", "priority", "expiry")
COMPACT_HEADER_FIELDS = ("id", "p", "exp")
RECEIPT_STATUSES = ("RECEIVED", "ASSIGNED", "DELIVERED")


def _b64d(value: str) -> bytes:
    return base64.b64decode(value.encode("utf-8"), validate=True)


def _b64e(raw: bytes) -> str:
    return base64.b64encode(raw).decode("utf-8")


def _resolve_key(explicit_b64: str | None, env_var: str, settings_attr: str) -> str:
    if explicit_b64:
        return explicit_b64
    if env_val := os.environ.get(env_var):
        return env_val

    from app.core.config import settings

    if settings_val := getattr(settings, settings_attr, ""):
        return settings_val
    raise KeyError(env_var)


def platform_box_private_key_b64() -> str:
    """The platform's sealing key, checked once before opening any envelope.

    A missing or malformed key is a server fault: it raises here (HTTP 500), so
    phones keep their envelopes and retry, instead of every envelope coming
    back "rejected" and relays deleting their copies.
    """
    sk_b64 = _resolve_key(
        None, "PLATFORM_BOX_PRIVATE_KEY_B64", "platform_box_private_key_b64"
    )
    try:
        PrivateKey(_b64d(sk_b64))
    except Exception as exc:
        raise RuntimeError("PLATFORM_BOX_PRIVATE_KEY_B64 is not a valid key") from exc
    return sk_b64


def open_envelope(envelope: dict, box_private_key_b64: str | None = None) -> dict:
    """
    Decrypts an incoming SOS envelope (compact or contract format) and verifies
    that unencrypted routing headers were not altered by any relay.
    """
    sk_b64 = _resolve_key(
        box_private_key_b64,
        "PLATFORM_BOX_PRIVATE_KEY_B64",
        "platform_box_private_key_b64",
    )
    sk = PrivateKey(_b64d(sk_b64))

    if "sealed_body" in envelope:
        ciphertext_b64 = envelope.get("sealed_body")
        header_fields = PROTECTED_HEADER_FIELDS
    elif "b" in envelope:
        ciphertext_b64 = envelope.get("b")
        header_fields = COMPACT_HEADER_FIELDS
    else:
        raise ValueError("Invalid or unreadable sealed envelope")

    try:
        plaintext = SealedBox(sk).decrypt(_b64d(ciphertext_b64))
        body = json.loads(plaintext.decode("utf-8"))
    except (
        CryptoError,
        KeyError,
        TypeError,
        AttributeError,
        ValueError,
        binascii.Error,
    ) as exc:
        raise ValueError("Invalid or unreadable sealed envelope") from exc

    if not isinstance(body, dict):
        raise ValueError("Invalid or unreadable sealed envelope")  # noqa: TRY004

    for field in header_fields:
        if body.get(field) != envelope.get(field):
            raise ValueError("Header tampering detected")

    return body


def sign_receipt(
    message_id: str,
    status: str,
    sign_private_key_b64: str | None = None,
) -> dict:
    """Signs a compact, zero-PII receipt that travels back through the mesh."""
    if status not in RECEIPT_STATUSES:
        raise ValueError(f"Unknown receipt status: {status}")

    sk_b64 = _resolve_key(
        sign_private_key_b64,
        "PLATFORM_SIGN_PRIVATE_KEY_B64",
        "platform_sign_private_key_b64",
    )
    sk = SigningKey(_b64d(sk_b64))
    signed_at = int(time.time())

    payload = f"{message_id}|{status}|{signed_at}".encode()
    sig_b64 = _b64e(sk.sign(payload).signature)

    return {
        "k": "RCPT",
        "id": message_id,
        "st": status,  # RECEIVED | ASSIGNED | DELIVERED
        "ts": signed_at,
        "sig": sig_b64,
    }


def hash_household_token(raw_token: str) -> str:
    return hashlib.sha256(raw_token.encode("utf-8")).hexdigest()
