# Generate a migration based on SQLAlchemy models (via Docker or host with localhost DB)
docker compose exec backend alembic revision --autogenerate -m "create MVP tables"
# Or locally (with DATABASE_URL pointing to localhost:5432):
uv run alembic revision --autogenerate -m "create MVP tables"

# Apply the migration
docker compose exec backend alembic upgrade head
# Or locally:
uv run alembic upgrade head

# Check the current migration
docker compose exec backend alembic current
# Or locally:
uv run alembic current
