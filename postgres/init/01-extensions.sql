-- Runs once, on first database initialization only.
-- To re-run: docker compose down -v (destroys data) and start again.

-- AI / RAG: vector similarity with HNSW + IVFFlat index support.
CREATE EXTENSION IF NOT EXISTS vector;

-- Fuzzy text search, useful alongside embeddings.
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Query statistics (shared_preload_libraries is set in docker-compose.yml).
CREATE EXTENSION IF NOT EXISTS pg_stat_statements;

-- Stable UUID generation for application tables.
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- Deterministic timestamps for migrations and logs.
SELECT format('ALTER DATABASE %I SET timezone TO %L', current_database(), 'UTC') \gexec

-- Sanity check printed in the Postgres container log on first boot.
SELECT extname, extversion FROM pg_extension ORDER BY extname;
