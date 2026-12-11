import json
from dotenv import load_dotenv
from app.crypto import open_envelope, sign_receipt

load_dotenv()

# Paste the JSON string printed by Flutter here:
sample = json.loads(input("Paste Flutter envelope JSON: "))
opened = open_envelope(sample)
print("DECRYPTED OK:", opened)

rcpt = sign_receipt(opened["message_id"], "ASSIGNED")
print("PASTE RECEIPT BACK INTO FLUTTER:", json.dumps(rcpt))
