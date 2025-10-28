-- ============================================================================
-- MailFort PostgreSQL Database Initialization
-- ============================================================================
-- This script initializes the PostgreSQL database for MailFort
-- Run automatically by Docker on first container startup

-- Create extensions
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";  -- For fuzzy text search

-- Set timezone
SET timezone = 'UTC';

-- Create schema
CREATE SCHEMA IF NOT EXISTS mail_fort;

-- Grant permissions
GRANT ALL PRIVILEGES ON SCHEMA mail_fort TO postgres;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA mail_fort TO postgres;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA mail_fort TO postgres;

-- Log completion
DO $$
BEGIN
  RAISE NOTICE 'MailFort PostgreSQL database initialized successfully';
END $$;
