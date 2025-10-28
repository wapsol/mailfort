-- ============================================================================
-- TimescaleDB Schema for mail_gateway Billing & Usage Tracking
-- Shared TimescaleDB instance with llm-service
-- Database: recloud_billing
-- Schema: email_gateway
-- ============================================================================

-- Create schema
CREATE SCHEMA IF NOT EXISTS email_gateway;

-- ============================================================================
-- Hypertable: email_usage_events
-- Time-series data for email usage and billing
-- ============================================================================

CREATE TABLE email_gateway.email_usage_events (
  event_id        UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id       UUID NOT NULL,                    -- Customer/tenant identifier
  timestamp       TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  -- Email details
  email_id        UUID NOT NULL,                    -- Reference to email_logs
  provider        VARCHAR(50) NOT NULL,             -- 'brevo', 'sendgrid', 'aws_ses', 'postmark', 'mailgun'
  email_type      VARCHAR(50) NOT NULL,             -- 'transactional', 'marketing', 'drip', 'automation', 'followup'
  template_id     VARCHAR(100),
  campaign_id     UUID,

  -- Billing
  cost_euros      DECIMAL(10, 6) DEFAULT 0.001,     -- €0.001 per email
  billed          BOOLEAN DEFAULT FALSE,
  billing_period  VARCHAR(7),                        -- 'YYYY-MM' for monthly aggregation

  -- Status
  status          VARCHAR(50) NOT NULL,             -- 'queued', 'sent', 'delivered', 'bounced', 'failed'
  error_code      VARCHAR(50),
  error_message   TEXT,

  -- Tracking
  sent_at         TIMESTAMPTZ,
  delivered_at    TIMESTAMPTZ,
  opened_at       TIMESTAMPTZ,
  clicked_at      TIMESTAMPTZ,
  bounced_at      TIMESTAMPTZ,

  -- Metadata
  metadata        JSONB,                            -- Additional context (subject, to_email, etc.)

  -- Constraints
  CONSTRAINT valid_status CHECK (status IN ('queued', 'sent', 'delivered', 'bounced', 'failed', 'complained'))
);

-- Create hypertable (partition by timestamp)
SELECT create_hypertable('email_gateway.email_usage_events', 'timestamp');

-- ============================================================================
-- Indexes for Performance
-- ============================================================================

CREATE INDEX idx_email_usage_tenant ON email_gateway.email_usage_events(tenant_id, timestamp DESC);
CREATE INDEX idx_email_usage_billing ON email_gateway.email_usage_events(tenant_id, billed, timestamp);
CREATE INDEX idx_email_usage_status ON email_gateway.email_usage_events(status, timestamp);
CREATE INDEX idx_email_usage_campaign ON email_gateway.email_usage_events(campaign_id, timestamp) WHERE campaign_id IS NOT NULL;
CREATE INDEX idx_email_usage_email_id ON email_gateway.email_usage_events(email_id);

-- ============================================================================
-- Retention Policy (keep 2 years of data)
-- ============================================================================

SELECT add_retention_policy('email_gateway.email_usage_events', INTERVAL '2 years');

-- ============================================================================
-- Continuous Aggregate: Monthly Billing
-- ============================================================================

CREATE MATERIALIZED VIEW email_gateway.email_usage_monthly
WITH (timescaledb.continuous) AS
SELECT
  tenant_id,
  time_bucket('1 month', timestamp) AS month,
  COUNT(*) AS emails_sent,
  COUNT(*) FILTER (WHERE status = 'sent') AS emails_processed,
  COUNT(*) FILTER (WHERE status = 'delivered') AS emails_delivered,
  COUNT(*) FILTER (WHERE status = 'bounced') AS emails_bounced,
  COUNT(*) FILTER (WHERE status = 'failed') AS emails_failed,
  COUNT(*) FILTER (WHERE opened_at IS NOT NULL) AS emails_opened,
  COUNT(*) FILTER (WHERE clicked_at IS NOT NULL) AS emails_clicked,
  SUM(cost_euros) AS total_cost,
  provider,
  email_type
FROM email_gateway.email_usage_events
GROUP BY tenant_id, month, provider, email_type;

-- Refresh policy (refresh hourly)
SELECT add_continuous_aggregate_policy('email_gateway.email_usage_monthly',
  start_offset => INTERVAL '1 month',
  end_offset => INTERVAL '1 hour',
  schedule_interval => INTERVAL '1 hour');

-- ============================================================================
-- Continuous Aggregate: Daily Usage
-- ============================================================================

CREATE MATERIALIZED VIEW email_gateway.email_usage_daily
WITH (timescaledb.continuous) AS
SELECT
  tenant_id,
  time_bucket('1 day', timestamp) AS day,
  COUNT(*) AS emails_sent,
  COUNT(*) FILTER (WHERE status = 'delivered') AS emails_delivered,
  SUM(cost_euros) AS total_cost,
  provider,
  email_type
FROM email_gateway.email_usage_events
GROUP BY tenant_id, day, provider, email_type;

-- Refresh policy (refresh every 15 minutes)
SELECT add_continuous_aggregate_policy('email_gateway.email_usage_daily',
  start_offset => INTERVAL '7 days',
  end_offset => INTERVAL '15 minutes',
  schedule_interval => INTERVAL '15 minutes');

-- ============================================================================
-- Helper Functions
-- ============================================================================

-- Function to get monthly usage for a tenant
CREATE OR REPLACE FUNCTION email_gateway.get_monthly_usage(
  p_tenant_id UUID,
  p_month VARCHAR(7)  -- Format: YYYY-MM
)
RETURNS TABLE(
  emails_sent BIGINT,
  emails_delivered BIGINT,
  emails_bounced BIGINT,
  total_cost NUMERIC,
  by_provider JSONB,
  by_email_type JSONB
) AS $$
BEGIN
  RETURN QUERY
  SELECT
    SUM(e.emails_sent)::BIGINT AS emails_sent,
    SUM(e.emails_delivered)::BIGINT AS emails_delivered,
    SUM(e.emails_bounced)::BIGINT AS emails_bounced,
    SUM(e.total_cost) AS total_cost,
    (
      SELECT jsonb_agg(jsonb_build_object(
        'provider', provider,
        'emails_sent', emails_sent,
        'cost', total_cost
      ))
      FROM email_gateway.email_usage_monthly
      WHERE tenant_id = p_tenant_id
        AND to_char(month, 'YYYY-MM') = p_month
    ) AS by_provider,
    (
      SELECT jsonb_agg(jsonb_build_object(
        'email_type', email_type,
        'emails_sent', emails_sent,
        'cost', total_cost
      ))
      FROM email_gateway.email_usage_monthly
      WHERE tenant_id = p_tenant_id
        AND to_char(month, 'YYYY-MM') = p_month
    ) AS by_email_type
  FROM email_gateway.email_usage_monthly e
  WHERE e.tenant_id = p_tenant_id
    AND to_char(e.month, 'YYYY-MM') = p_month;
END;
$$ LANGUAGE plpgsql;

-- ============================================================================
-- Grants (adjust as needed for your security model)
-- ============================================================================

-- Grant read/write access to mail_gateway service user
-- GRANT ALL PRIVILEGES ON SCHEMA email_gateway TO mail_gateway_user;
-- GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA email_gateway TO mail_gateway_user;

-- ============================================================================
-- End of TimescaleDB Schema
-- ============================================================================

-- Usage Examples:
--
-- 1. Insert usage event:
--    INSERT INTO email_gateway.email_usage_events (tenant_id, email_id, provider, email_type, status)
--    VALUES ('550e8400-e29b-41d4-a716-446655440000', 'email-uuid', 'brevo', 'transactional', 'sent');
--
-- 2. Get monthly usage:
--    SELECT * FROM email_gateway.get_monthly_usage('tenant-uuid', '2025-01');
--
-- 3. Get daily breakdown:
--    SELECT day, emails_sent, total_cost
--    FROM email_gateway.email_usage_daily
--    WHERE tenant_id = 'tenant-uuid' AND day >= NOW() - INTERVAL '30 days'
--    ORDER BY day DESC;
