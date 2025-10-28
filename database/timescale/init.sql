-- ============================================================================
-- MailFort TimescaleDB Schema
-- ============================================================================
-- Time-series database for billing and analytics
-- Based on spec: specs/14f-mail-fort.md

CREATE SCHEMA IF NOT EXISTS email_gateway;

-- ============================================================================
-- HYPERTABLE: Email Usage Events
-- ============================================================================

CREATE TABLE email_gateway.email_usage_events (
  event_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL,
  timestamp        TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  email_id         UUID NOT NULL,
  provider         VARCHAR(50) NOT NULL,
  email_type       VARCHAR(50) NOT NULL,

  cost_euros       DECIMAL(10, 6) NOT NULL,
  billed           BOOLEAN DEFAULT FALSE,
  billing_period   VARCHAR(7) NOT NULL,  -- YYYY-MM

  metadata         JSONB
);

-- Convert to hypertable
SELECT create_hypertable('email_gateway.email_usage_events', 'timestamp');

-- Create indexes
CREATE INDEX idx_usage_tenant ON email_gateway.email_usage_events (tenant_id, timestamp DESC);
CREATE INDEX idx_usage_billing ON email_gateway.email_usage_events (billing_period, billed);
CREATE INDEX idx_usage_provider ON email_gateway.email_usage_events (provider, timestamp DESC);

-- ============================================================================
-- CONTINUOUS AGGREGATES
-- ============================================================================

-- Daily aggregate
CREATE MATERIALIZED VIEW email_gateway.email_usage_daily
WITH (timescaledb.continuous) AS
SELECT
  tenant_id,
  time_bucket('1 day', timestamp) AS day,
  COUNT(*) AS email_count,
  SUM(cost_euros) AS total_cost,
  COUNT(DISTINCT provider) AS providers_used,
  COUNT(DISTINCT email_type) AS email_types
FROM email_gateway.email_usage_events
GROUP BY tenant_id, day;

-- Monthly aggregate
CREATE MATERIALIZED VIEW email_gateway.email_usage_monthly
WITH (timescaledb.continuous) AS
SELECT
  tenant_id,
  billing_period,
  COUNT(*) AS email_count,
  SUM(cost_euros) AS total_cost,
  MIN(timestamp) AS period_start,
  MAX(timestamp) AS period_end
FROM email_gateway.email_usage_events
GROUP BY tenant_id, billing_period;

-- Provider performance aggregate (hourly)
CREATE MATERIALIZED VIEW email_gateway.provider_performance_hourly
WITH (timescaledb.continuous) AS
SELECT
  provider,
  time_bucket('1 hour', timestamp) AS hour,
  COUNT(*) AS email_count,
  AVG(cost_euros) AS avg_cost
FROM email_gateway.email_usage_events
GROUP BY provider, hour;

-- ============================================================================
-- REFRESH POLICIES
-- ============================================================================

-- Refresh daily aggregate every hour
SELECT add_continuous_aggregate_policy('email_gateway.email_usage_daily',
  start_offset => INTERVAL '3 days',
  end_offset => INTERVAL '1 hour',
  schedule_interval => INTERVAL '1 hour');

-- Refresh monthly aggregate daily
SELECT add_continuous_aggregate_policy('email_gateway.email_usage_monthly',
  start_offset => INTERVAL '60 days',
  end_offset => INTERVAL '1 day',
  schedule_interval => INTERVAL '1 day');

-- Refresh provider performance every 15 minutes
SELECT add_continuous_aggregate_policy('email_gateway.provider_performance_hourly',
  start_offset => INTERVAL '2 days',
  end_offset => INTERVAL '15 minutes',
  schedule_interval => INTERVAL '15 minutes');

-- ============================================================================
-- DATA RETENTION POLICY
-- ============================================================================

-- Keep raw events for 90 days, then drop
SELECT add_retention_policy('email_gateway.email_usage_events', INTERVAL '90 days');

-- ============================================================================
-- HELPER FUNCTIONS
-- ============================================================================

-- Function to get current month usage for a tenant
CREATE OR REPLACE FUNCTION email_gateway.get_tenant_current_month_usage(p_tenant_id UUID)
RETURNS TABLE(
  email_count BIGINT,
  total_cost NUMERIC,
  billing_period VARCHAR
) AS $$
BEGIN
  RETURN QUERY
  SELECT
    COUNT(*)::BIGINT AS email_count,
    SUM(cost_euros)::NUMERIC AS total_cost,
    TO_CHAR(NOW(), 'YYYY-MM') AS billing_period
  FROM email_gateway.email_usage_events
  WHERE tenant_id = p_tenant_id
    AND timestamp >= DATE_TRUNC('month', NOW())
    AND timestamp < DATE_TRUNC('month', NOW()) + INTERVAL '1 month';
END;
$$ LANGUAGE plpgsql;

-- Function to get provider statistics
CREATE OR REPLACE FUNCTION email_gateway.get_provider_stats(p_provider VARCHAR, p_start_date TIMESTAMPTZ, p_end_date TIMESTAMPTZ)
RETURNS TABLE(
  total_emails BIGINT,
  total_revenue NUMERIC,
  avg_cost_per_email NUMERIC,
  unique_tenants BIGINT
) AS $$
BEGIN
  RETURN QUERY
  SELECT
    COUNT(*)::BIGINT AS total_emails,
    SUM(cost_euros)::NUMERIC AS total_revenue,
    AVG(cost_euros)::NUMERIC AS avg_cost_per_email,
    COUNT(DISTINCT tenant_id)::BIGINT AS unique_tenants
  FROM email_gateway.email_usage_events
  WHERE provider = p_provider
    AND timestamp >= p_start_date
    AND timestamp < p_end_date;
END;
$$ LANGUAGE plpgsql;

-- ============================================================================
-- COMPLETION MESSAGE
-- ============================================================================

DO $$
BEGIN
  RAISE NOTICE 'MailFort TimescaleDB schema created successfully';
  RAISE NOTICE 'Schema: email_gateway';
  RAISE NOTICE 'Hypertables: email_usage_events';
  RAISE NOTICE 'Continuous aggregates: email_usage_daily, email_usage_monthly, provider_performance_hourly';
END $$;
