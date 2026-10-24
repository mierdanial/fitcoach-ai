import hashlib
import json
import re

import faiss
import numpy as np
from sentence_transformers import SentenceTransformer

from .config import Settings
from .schemas import RagSource


class RagService:
    def __init__(
        self,
        settings: Settings,
    ):
        self.settings = settings

        self.embedder: SentenceTransformer | None = None
        self.index = None

        self.chunks: list[dict] = []

        # Ensure required folders exist
        self.settings.knowledge_dir.mkdir(
            parents=True,
            exist_ok=True,
        )

        self.settings.data_dir.mkdir(
            parents=True,
            exist_ok=True,
        )

        # Cached RAG files
        self.index_file = (
            self.settings.data_dir
            / "fitcoach.faiss"
        )

        self.chunks_file = (
            self.settings.data_dir
            / "chunks.json"
        )

        self.meta_file = (
            self.settings.data_dir
            / "index_meta.json"
        )

    # ==================================================
    # TEXT CLEANING
    # ==================================================

    def _clean_text(
        self,
        text: str,
    ) -> str:
        """
        Clean text extracted from research papers.

        Removes:
        - broken spacing
        - isolated table numbers
        - repeated blank lines
        - common corrupted PDF characters
        """

        # Normalize line endings
        text = text.replace(
            "\r\n",
            "\n",
        ).replace(
            "\r",
            "\n",
        )

        # Replace tabs with spaces
        text = text.replace(
            "\t",
            " ",
        )

        # Collapse repeated spaces
        text = re.sub(
            r"[ ]{2,}",
            " ",
            text,
        )

        cleaned_lines: list[str] = []

        for line in text.splitlines():
            line = line.strip()

            if not line:
                cleaned_lines.append("")
                continue

            # ------------------------------------------
            # REMOVE SIMPLE TABLE / PDF NOISE
            # ------------------------------------------

            # Examples:
            # 1
            # 0
            # 0a
            # 22
            if re.fullmatch(
                r"\d+[a-zA-Z]?",
                line,
            ):
                continue

            # Examples:
            # 15 - M
            # 20 - G
            if re.fullmatch(
                r"\d+\s*-\s*[A-Za-z]",
                line,
            ):
                continue

            # Lines containing almost only punctuation
            if re.fullmatch(
                r"[^A-Za-z]{5,}",
                line,
            ):
                continue

            cleaned_lines.append(
                line,
            )

        text = "\n".join(
            cleaned_lines
        )

        # Collapse 3+ blank lines
        text = re.sub(
            r"\n{3,}",
            "\n\n",
            text,
        )

        return text.strip()

    # ==================================================
    # CHUNK QUALITY FILTER
    # ==================================================

    def _is_good_chunk(
        self,
        text: str,
    ) -> bool:
        """
        Decide whether a chunk is useful enough
        to include in the vector database.
        """

        text = text.strip()

        # Very small fragments are not useful
        if len(text) < 120:
            return False

        lower = text.lower()

        # ------------------------------------------
        # REMOVE UNHELPFUL PAPER SECTIONS
        # ------------------------------------------

        unwanted_phrases = [
            "acknowledgment",
            "acknowledgement",
            "acknowledgments",
            "acknowledgements",
            "conflict of interest",
            "conflicts of interest",
            "financial support",
            "correspondence to",
            "address correspondence",
            "all rights reserved",
            "copyright",
        ]

        if any(
            phrase in lower
            for phrase in unwanted_phrases
        ):
            return False

        # ------------------------------------------
        # DETECT CORRUPTED PDF EXTRACTION
        # ------------------------------------------

        question_mark_ratio = (
            text.count("?")
            / max(
                len(text),
                1,
            )
        )

        if question_mark_ratio > 0.02:
            return False

        # ------------------------------------------
        # REQUIRE ENOUGH REAL ALPHABETIC CONTENT
        # ------------------------------------------

        alphabetic_count = sum(
            character.isalpha()
            for character in text
        )

        alphabetic_ratio = (
            alphabetic_count
            / max(
                len(text),
                1,
            )
        )

        if alphabetic_ratio < 0.50:
            return False

        # ------------------------------------------
        # REQUIRE ENOUGH NORMAL WORDS
        # ------------------------------------------

        words = re.findall(
            r"\b[A-Za-z]{3,}\b",
            text,
        )

        if len(words) < 20:
            return False

        # ------------------------------------------
        # DETECT YES / NO STUDY TABLES
        # ------------------------------------------

        yes_no_count = len(
            re.findall(
                r"\b(?:yes|no)\b",
                lower,
            )
        )

        if (
            yes_no_count > 10
            and (
                yes_no_count
                / max(
                    len(words),
                    1,
                )
            )
            > 0.15
        ):
            return False

        # ------------------------------------------
        # DETECT HIGHLY FRAGMENTED TABLE CONTENT
        # ------------------------------------------

        lines = [
            line.strip()
            for line in text.splitlines()
            if line.strip()
        ]

        if len(lines) >= 10:
            short_line_count = sum(
                1
                for line in lines
                if len(line) <= 15
            )

            short_line_ratio = (
                short_line_count
                / len(lines)
            )

            if short_line_ratio > 0.65:
                return False

        return True

    # ==================================================
    # ADD CHUNK
    # ==================================================

    def _add_chunk(
        self,
        chunks: list[dict],
        text: str,
        source: str,
    ) -> None:
        text = text.strip()

        if not self._is_good_chunk(
            text
        ):
            return

        chunk_id = hashlib.sha256(
            (
                source
                + "::"
                + text
            ).encode(
                "utf-8"
            )
        ).hexdigest()[:12]

        chunks.append(
            {
                "source": source,
                "id": chunk_id,
                "text": text,
            }
        )

    # ==================================================
    # TEXT CHUNKING
    # ==================================================

    def _chunk_text(
        self,
        text: str,
        source: str,
    ) -> list[dict]:
        """
        Chunk research-paper text while trying
        to preserve paragraph context.
        """

        text = self._clean_text(
            text
        )

        if not text:
            return []

        chunks: list[dict] = []

        chunk_size = (
            self.settings.chunk_size
        )

        overlap = (
            self.settings.chunk_overlap
        )

        step = (
            chunk_size
            - overlap
        )

        if step <= 0:
            raise ValueError(
                "CHUNK_OVERLAP must be smaller "
                "than CHUNK_SIZE."
            )

        # First try paragraph boundaries
        paragraphs = [
            paragraph.strip()
            for paragraph in re.split(
                r"\n\s*\n",
                text,
            )
            if paragraph.strip()
        ]

        current_chunk = ""

        for paragraph in paragraphs:
            candidate = (
                f"{current_chunk}\n\n"
                f"{paragraph}"
            ).strip()

            # Paragraph fits in current chunk
            if len(candidate) <= chunk_size:
                current_chunk = candidate
                continue

            # Save existing chunk
            if current_chunk:
                self._add_chunk(
                    chunks,
                    current_chunk,
                    source,
                )

            # ------------------------------------------
            # VERY LARGE PARAGRAPH
            # ------------------------------------------

            if len(paragraph) > chunk_size:
                start = 0

                while start < len(
                    paragraph
                ):
                    part = paragraph[
                        start:
                        start + chunk_size
                    ].strip()

                    self._add_chunk(
                        chunks,
                        part,
                        source,
                    )

                    start += step

                current_chunk = ""

            else:
                current_chunk = paragraph

        # Save final chunk
        if current_chunk:
            self._add_chunk(
                chunks,
                current_chunk,
                source,
            )

        return chunks

    # ==================================================
    # FIND KNOWLEDGE FILES
    # ==================================================

    def _knowledge_files(
        self,
    ):
        """
        Return all .txt files inside
        backend/knowledge.
        """

        return sorted(
            self.settings
            .knowledge_dir
            .rglob("*.txt")
        )

    # ==================================================
    # KNOWLEDGE BASE FINGERPRINT
    # ==================================================

    def _fingerprint(
        self,
    ) -> str:
        """
        Create a fingerprint of the knowledge
        files and RAG configuration.

        If anything changes, the FAISS index
        will automatically rebuild.
        """

        digest = hashlib.sha256()

        digest.update(
            self.settings
            .embedding_model
            .encode(
                "utf-8"
            )
        )

        digest.update(
            str(
                self.settings.chunk_size
            ).encode(
                "utf-8"
            )
        )

        digest.update(
            str(
                self.settings.chunk_overlap
            ).encode(
                "utf-8"
            )
        )

        for file in self._knowledge_files():
            relative_path = (
                file.relative_to(
                    self.settings
                    .knowledge_dir
                )
            )

            digest.update(
                str(
                    relative_path
                ).encode(
                    "utf-8"
                )
            )

            digest.update(
                file.read_bytes()
            )

        return digest.hexdigest()

    # ==================================================
    # LOAD RAG
    # ==================================================

    def load(
        self,
    ) -> None:
        """
        Load SentenceTransformer and either:
        - load cached FAISS index
        - or build a new index
        """

        files = (
            self._knowledge_files()
        )

        if not files:
            raise RuntimeError(
                "No sport-science .txt files "
                "were found inside "
                "backend/knowledge."
            )

        print(
            "Loading embedding model: "
            f"{self.settings.embedding_model}"
        )

        self.embedder = (
            SentenceTransformer(
                self.settings
                .embedding_model
            )
        )

        fingerprint = (
            self._fingerprint()
        )

        # ------------------------------------------
        # TRY CACHED INDEX
        # ------------------------------------------

        if (
            self.index_file.exists()
            and self.chunks_file.exists()
            and self.meta_file.exists()
        ):
            try:
                meta = json.loads(
                    self.meta_file
                    .read_text(
                        encoding="utf-8"
                    )
                )

                if (
                    meta.get(
                        "fingerprint"
                    )
                    == fingerprint
                ):
                    print(
                        "Loading cached "
                        "FAISS index..."
                    )

                    self.index = (
                        faiss.read_index(
                            str(
                                self.index_file
                            )
                        )
                    )

                    self.chunks = (
                        json.loads(
                            self.chunks_file
                            .read_text(
                                encoding="utf-8"
                            )
                        )
                    )

                    print(
                        "RAG ready: "
                        f"{len(self.chunks)} "
                        "chunks."
                    )

                    return

            except Exception as exc:
                print(
                    "Cached RAG index could "
                    "not be loaded."
                )

                print(
                    f"Reason: {exc}"
                )

        # Build fresh index
        self._build(
            fingerprint
        )

    # ==================================================
    # BUILD FAISS INDEX
    # ==================================================

    def _build(
        self,
        fingerprint: str,
    ) -> None:
        """
        Read all knowledge files, clean them,
        create chunks, create embeddings and
        save FAISS index.
        """

        if self.embedder is None:
            raise RuntimeError(
                "Embedding model is not loaded."
            )

        chunks: list[dict] = []

        files = (
            self._knowledge_files()
        )

        print(
            f"Reading {len(files)} "
            "knowledge files..."
        )

        # ------------------------------------------
        # CREATE CLEAN CHUNKS
        # ------------------------------------------

        for file in files:
            text = file.read_text(
                encoding="utf-8",
                errors="ignore",
            )

            if not text.strip():
                continue

            source = str(
                file.relative_to(
                    self.settings
                    .knowledge_dir
                )
            )

            file_chunks = (
                self._chunk_text(
                    text,
                    source,
                )
            )

            chunks.extend(
                file_chunks
            )

        if not chunks:
            raise RuntimeError(
                "Knowledge files were found, "
                "but no usable RAG chunks "
                "could be created."
            )

        print(
            "Clean chunks created: "
            f"{len(chunks)}"
        )

        print(
            "Creating embeddings..."
        )

        texts = [
            chunk["text"]
            for chunk in chunks
        ]

        # ------------------------------------------
        # EMBEDDINGS
        # ------------------------------------------

        if hasattr(
            self.embedder,
            "encode_document",
        ):
            embeddings = (
                self.embedder
                .encode_document(
                    texts,
                    batch_size=64,
                    show_progress_bar=True,
                    normalize_embeddings=True,
                    convert_to_numpy=True,
                )
            )

        else:
            # Compatibility fallback
            embeddings = (
                self.embedder.encode(
                    texts,
                    batch_size=64,
                    show_progress_bar=True,
                    normalize_embeddings=True,
                    convert_to_numpy=True,
                )
            )

        embeddings = np.asarray(
            embeddings,
            dtype="float32",
        )

        dimension = (
            embeddings.shape[1]
        )

        # Inner Product + normalized embeddings
        # = cosine similarity
        index = (
            faiss.IndexFlatIP(
                dimension
            )
        )

        index.add(
            embeddings
        )

        self.index = index
        self.chunks = chunks

        # ------------------------------------------
        # SAVE FAISS INDEX
        # ------------------------------------------

        faiss.write_index(
            index,
            str(
                self.index_file
            ),
        )

        # ------------------------------------------
        # SAVE CHUNK DATA
        # ------------------------------------------

        self.chunks_file.write_text(
            json.dumps(
                chunks,
                indent=2,
                ensure_ascii=False,
            ),
            encoding="utf-8",
        )

        # ------------------------------------------
        # SAVE METADATA
        # ------------------------------------------

        self.meta_file.write_text(
            json.dumps(
                {
                    "fingerprint":
                        fingerprint,

                    "embedding_model":
                        self.settings
                        .embedding_model,

                    "chunk_size":
                        self.settings
                        .chunk_size,

                    "chunk_overlap":
                        self.settings
                        .chunk_overlap,

                    "chunk_count":
                        len(chunks),
                },
                indent=2,
            ),
            encoding="utf-8",
        )

        print(
            "RAG index created: "
            f"{len(chunks)} chunks."
        )

    # ==================================================
    # RETRIEVE
    # ==================================================

    def retrieve(
        self,
        query: str,
        k: int | None = None,
    ) -> list[RagSource]:
        """
        Retrieve relevant chunks.

        Stage 1:
        FAISS semantic search.

        Stage 2:
        Simple lexical reranking to favor
        chunks containing query concepts.
        """

        if (
            self.embedder is None
            or self.index is None
        ):
            raise RuntimeError(
                "RAG service is not loaded."
            )

        if not self.chunks:
            return []

        query = query.strip()

        if not query:
            return []

        final_k = min(
            k or self.settings.top_k,
            len(self.chunks),
        )

        # Retrieve more candidates first
        candidate_k = min(
            max(
                final_k * 8,
                30,
            ),
            len(self.chunks),
        )

        # ------------------------------------------
        # QUERY EMBEDDING
        # ------------------------------------------

        if hasattr(
            self.embedder,
            "encode_query",
        ):
            query_embedding = (
                self.embedder
                .encode_query(
                    [query],
                    normalize_embeddings=True,
                    convert_to_numpy=True,
                )
            )

        else:
            query_embedding = (
                self.embedder.encode(
                    [query],
                    normalize_embeddings=True,
                    convert_to_numpy=True,
                )
            )

        query_embedding = np.asarray(
            query_embedding,
            dtype="float32",
        )

        # ------------------------------------------
        # FAISS SEARCH
        # ------------------------------------------

        scores, indices = (
            self.index.search(
                query_embedding,
                candidate_k,
            )
        )

        # ------------------------------------------
        # QUERY WORDS FOR LIGHT RERANKING
        # ------------------------------------------

        query_words = set(
            re.findall(
                r"\b[a-zA-Z]{3,}\b",
                query.lower(),
            )
        )

        ranked: list[
            tuple[
                float,
                float,
                dict,
            ]
        ] = []

        for (
            semantic_score,
            index_id,
        ) in zip(
            scores[0],
            indices[0],
        ):
            if index_id < 0:
                continue

            chunk = self.chunks[
                int(index_id)
            ]

            text = (
                chunk["text"]
            )

            # Extra safety check
            if not self._is_good_chunk(
                text
            ):
                continue

            text_words = set(
                re.findall(
                    r"\b[a-zA-Z]{3,}\b",
                    text.lower(),
                )
            )

            overlap_count = len(
                query_words
                & text_words
            )

            overlap_ratio = (
                overlap_count
                / max(
                    len(query_words),
                    1,
                )
            )

            # Semantic similarity remains
            # the main score.
            #
            # Keyword overlap gives a small
            # relevance boost.
            rerank_score = (
                float(
                    semantic_score
                )
                + (
                    overlap_ratio
                    * 0.20
                )
            )

            ranked.append(
                (
                    rerank_score,
                    float(
                        semantic_score
                    ),
                    chunk,
                )
            )

        # Highest score first
        ranked.sort(
            key=lambda item: item[0],
            reverse=True,
        )

        # ------------------------------------------
        # FINAL RESULTS
        # ------------------------------------------

        results: list[
            RagSource
        ] = []

        for (
            _rerank_score,
            semantic_score,
            chunk,
        ) in ranked[:final_k]:
            results.append(
                RagSource(
                    source=
                        chunk[
                            "source"
                        ],

                    chunk_id=
                        chunk[
                            "id"
                        ],

                    score=round(
                        semantic_score,
                        4,
                    ),

                    text=
                        chunk[
                            "text"
                        ],
                )
            )

        return results


# ======================================================
# FORMAT RAG CONTEXT FOR LLM
# ======================================================

def build_context(
    sources: list[RagSource],
) -> str:
    """
    Convert retrieved RAG chunks into
    readable evidence for the LLM.
    """

    if not sources:
        return (
            "No relevant sport-science "
            "knowledge was retrieved."
        )

    sections: list[str] = []

    for source in sources:
        sections.append(
            (
                f"[SOURCE: "
                f"{source.source} | "
                f"CHUNK: "
                f"{source.chunk_id}]\n"
                f"{source.text}"
            )
        )

    return "\n\n".join(
        sections
    )