from pydantic import BaseModel


class ReceiptOut(BaseModel):
    k: str = "RCPT"
    id: str
    st: str
    ts: int
    sig: str
