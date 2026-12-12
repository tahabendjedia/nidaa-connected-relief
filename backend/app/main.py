import os

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1.router import router

app = FastAPI(
    title="Nidaa (نداء) API",
    version="1.0.0",
)

# Allows Vite on localhost and phone browsers on local Wi-Fi during the demo
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=r"https?://.*",
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(
    router,
    prefix="/api/v1",
)


@app.on_event("startup")
def _announce_on_local_network() -> None:
    # Phones find the platform on the Wi-Fi/hotspot by itself (app/discovery.py).
    from app import discovery

    discovery.start(int(os.environ.get("NIDAA_PORT", "8000")))
