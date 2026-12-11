import json
import sys
from pathlib import Path

from dotenv import load_dotenv

BACKEND_DIR = Path(__file__).resolve().parents[1]
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from app.crypto import open_envelope, sign_receipt

load_dotenv(BACKEND_DIR / ".env")

# Paste the JSON string printed by Flutter here:
sample = json.loads(input("Paste Flutter envelope JSON: "))
opened = open_envelope(sample)
print("DECRYPTED OK:", opened)

msg_id = opened.get("message_id") or opened["id"]
rcpt = sign_receipt(msg_id, "ASSIGNED")
print("PASTE RECEIPT BACK INTO FLUTTER:", json.dumps(rcpt))
