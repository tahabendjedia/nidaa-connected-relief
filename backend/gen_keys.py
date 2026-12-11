import base64
import secrets
from nacl.public import PrivateKey, SealedBox
from nacl.signing import SigningKey

# 1. Generate X25519 keypair (Mobile seals SOS -> Backend opens SOS)
box_sk = PrivateKey.generate()
box_pk = box_sk.public_key

# 2. Generate Ed25519 keypair (Backend signs Receipts -> Mobile verifies Receipts)
sign_sk = SigningKey.generate()
sign_pk = sign_sk.verify_key

# 3. Quick local self-test
ct = SealedBox(box_pk).encrypt(b"nidaa-test")
assert SealedBox(box_sk).decrypt(ct) == b"nidaa-test"
sig = sign_sk.sign(b"msg1|ASSIGNED|1796941200").signature
sign_pk.verify(b"msg1|ASSIGNED|1796941200", sig)

b64 = lambda b: base64.b64encode(bytes(b)).decode("utf-8")

box_sk_b64 = b64(box_sk)
box_pk_b64 = b64(box_pk)
sign_sk_b64 = b64(sign_sk)
sign_pk_b64 = b64(sign_pk)
jwt_secret = secrets.token_urlsafe(32)

print("=== PASTE INTO backend/.env (DO NOT COMMIT) ===")
print(f"DATABASE_URL=postgresql+psycopg://nidaa:nidaa_dev_pass@db:5432/nidaa")
print(f"JWT_SECRET={jwt_secret}")
print(f"PLATFORM_BOX_PRIVATE_KEY_B64={box_sk_b64}")
print(f"PLATFORM_BOX_PUBLIC_KEY_B64={box_pk_b64}")
print(f"PLATFORM_SIGN_PRIVATE_KEY_B64={sign_sk_b64}")
print(f"PLATFORM_SIGN_PUBLIC_KEY_B64={sign_pk_b64}")

print("\n=== PASTE INTO mobile/lib/config/keys.dart (SAFE TO COMMIT — PUBLIC ONLY) ===")
print("class PlatformKeys {")
print(f"  static const String boxPublicKeyB64 = '{box_pk_b64}';")
print(f"  static const String signPublicKeyB64 = '{sign_pk_b64}';")
print("}")