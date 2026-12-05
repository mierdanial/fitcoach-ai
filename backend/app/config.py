from functools import lru_cache
from pathlib import Path

from pydantic_settings import (
    BaseSettings,
    SettingsConfigDict,
)


BACKEND_DIR = (
    Path(__file__)
    .resolve()
    .parent
    .parent
)


class Settings(BaseSettings):
    # ==================================================
    # APPLICATION
    # ==================================================

    app_name: str = "FitCoach AI API"
    app_version: str = "2.0.0"
    api_prefix: str = "/api/v1"

    # ==================================================
    # OPENROUTER
    # ==================================================

    openrouter_api_key: str = ""

    openrouter_model: str = (
        "openai/gpt-oss-20b"
    )

    openrouter_url: str = (
        "https://openrouter.ai/api/v1/chat/completions"
    )

    # ==================================================
    # RAG / EMBEDDINGS
    # ==================================================

    embedding_model: str = (
        "sentence-transformers/all-MiniLM-L6-v2"
    )

    # These values match the currently cached
    # FAISS index in backend/data.
    chunk_size: int = 1000
    chunk_overlap: int = 150
    top_k: int = 5

    # ==================================================
    # NETWORK
    # ==================================================

    request_timeout: float = 120.0

    # ==================================================
    # DATABASE (workspaces, roles, relationships)
    # ==================================================

    # PostgreSQL in staging/production, e.g.
    # postgresql+psycopg://user:pass@host:5432/fitcoach
    # Empty means a local SQLite file for development only.
    database_url: str = ""

    # Apply pending Alembic migrations when the API starts.
    auto_migrate: bool = True

    # Private progress photos. Never served directly: the API streams them
    # only to the client and their authorised trainer.
    private_media_dir: str = ""

    # ==================================================
    # ENVIRONMENT VARIABLES
    # ==================================================

    model_config = SettingsConfigDict(
        env_file=BACKEND_DIR / ".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    # ==================================================
    # DIRECTORIES
    # ==================================================

    @property
    def knowledge_dir(self) -> Path:
        return (
            BACKEND_DIR
            / "knowledge"
        )

    @property
    def resolved_database_url(self) -> str:
        if self.database_url.strip():
            return self.database_url.strip()
        return f"sqlite:///{(BACKEND_DIR / 'fitcoach_dev.db').as_posix()}"

    @property
    def resolved_media_dir(self) -> Path:
        return Path(self.private_media_dir) if self.private_media_dir.strip() else (
            BACKEND_DIR / "private_media")

    @property
    def data_dir(self) -> Path:
        return (
            BACKEND_DIR
            / "data"
        )


@lru_cache
def get_settings() -> Settings:
    return Settings()