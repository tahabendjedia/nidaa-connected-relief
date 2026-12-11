from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    app_name: str = "Connected Relief API"
    database_url: str
    jwt_secret: str = ""
    platform_box_private_key_b64: str = ""
    platform_box_public_key_b64: str = ""
    platform_sign_private_key_b64: str = ""
    platform_sign_public_key_b64: str = ""

    model_config = SettingsConfigDict(
        env_file=BACKEND_DIR / ".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )


settings = Settings()