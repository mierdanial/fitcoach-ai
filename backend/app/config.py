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
    def data_dir(self) -> Path:
        return (
            BACKEND_DIR
            / "data"
        )


@lru_cache
def get_settings() -> Settings:
    return Settings()