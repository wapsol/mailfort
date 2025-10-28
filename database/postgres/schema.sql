-- ============================================================================
-- MailFort PostgreSQL Schema
-- ============================================================================
-- Complete database schema for MailFort email platform
-- Based on spec: specs/14f-mail-fort.md

CREATE SCHEMA IF NOT EXISTS mail_fort;

-- ============================================================================
-- TENANTS & USERS
-- ============================================================================

CREATE TABLE mail_fort.tenants (
  tenant_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name              VARCHAR(255) NOT NULL,
  status            VARCHAR(20) NOT NULL DEFAULT 'active',  -- active, suspended, deleted
  pricing_per_email DECIMAL(10, 6) DEFAULT 0.001,            -- €0.001 per email
  pricing_per_gb    DECIMAL(10, 2) DEFAULT 0.10,             -- €0.10 per GB/month
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE mail_fort.tenant_users (
  user_id        UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id      UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  email          VARCHAR(255) NOT NULL UNIQUE,
  password_hash  VARCHAR(255) NOT NULL,  -- Argon2 hash
  role           VARCHAR(50) NOT NULL DEFAULT 'admin',  -- admin, user
  totp_secret    VARCHAR(255),  -- For 2FA
  created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_login     TIMESTAMPTZ
);

CREATE TABLE mail_fort.tenant_quotas (
  tenant_id          UUID PRIMARY KEY REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  emails_per_hour    INTEGER NOT NULL DEFAULT 1000,
  storage_gb         INTEGER NOT NULL DEFAULT 50,
  mailbox_count      INTEGER NOT NULL DEFAULT 10,
  api_rate_limit     INTEGER NOT NULL DEFAULT 100,  -- requests/minute
  updated_at         TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- DOMAINS & MAILBOXES
-- ============================================================================

CREATE TABLE mail_fort.domains (
  domain_id        UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  domain_name      VARCHAR(255) NOT NULL,
  verified         BOOLEAN NOT NULL DEFAULT FALSE,
  verification_token VARCHAR(255),
  dkim_private_key TEXT,
  dkim_public_key  TEXT,
  dkim_selector    VARCHAR(50) DEFAULT 'mailfort',
  spf_record       TEXT,
  dmarc_policy     VARCHAR(20) DEFAULT 'none',  -- none, quarantine, reject
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(domain_name)
);

CREATE TABLE mail_fort.mailboxes (
  mailbox_id       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  domain_id        UUID NOT NULL REFERENCES mail_fort.domains(domain_id) ON DELETE CASCADE,
  local_part       VARCHAR(255) NOT NULL,  -- "user" in user@domain.com
  email            VARCHAR(255) NOT NULL UNIQUE,
  password_hash    VARCHAR(255) NOT NULL,
  quota_bytes      BIGINT NOT NULL DEFAULT 5368709120,  -- 5GB
  used_bytes       BIGINT NOT NULL DEFAULT 0,
  status           VARCHAR(20) NOT NULL DEFAULT 'active',  -- active, disabled, suspended
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_access      TIMESTAMPTZ
);

CREATE TABLE mail_fort.aliases (
  alias_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  alias_email      VARCHAR(255) NOT NULL,
  target_email     VARCHAR(255) NOT NULL,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(alias_email)
);

-- ============================================================================
-- API KEYS
-- ============================================================================

CREATE TABLE mail_fort.api_keys (
  key_id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  key_hash         VARCHAR(255) NOT NULL UNIQUE,  -- SHA256 hash
  key_prefix       VARCHAR(10) NOT NULL,  -- First 8 chars for display
  permissions      JSONB NOT NULL DEFAULT '["email:send"]',  -- Array of permissions
  last_used        TIMESTAMPTZ,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revoked_at       TIMESTAMPTZ
);

-- ============================================================================
-- OUTBOUND EMAIL
-- ============================================================================

CREATE TABLE mail_fort.outbound_logs (
  email_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  provider         VARCHAR(50) NOT NULL,  -- brevo, sendgrid, ses, postmark, mailgun
  message_id       VARCHAR(255),  -- Provider message ID
  from_email       VARCHAR(255) NOT NULL,
  to_emails        TEXT[] NOT NULL,
  cc_emails        TEXT[],
  bcc_emails       TEXT[],
  subject          TEXT,
  email_type       VARCHAR(50) NOT NULL,  -- transactional, marketing
  priority         VARCHAR(20) NOT NULL DEFAULT 'normal',  -- critical, high, normal, low
  status           VARCHAR(50) NOT NULL DEFAULT 'queued',  -- queued, sending, sent, delivered, bounced, failed
  sent_at          TIMESTAMPTZ,
  delivered_at     TIMESTAMPTZ,
  opened_at        TIMESTAMPTZ,
  clicked_at       TIMESTAMPTZ,
  bounced_at       TIMESTAMPTZ,
  metadata         JSONB,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_outbound_tenant ON mail_fort.outbound_logs(tenant_id, created_at DESC);
CREATE INDEX idx_outbound_status ON mail_fort.outbound_logs(status);

CREATE TABLE mail_fort.outbound_opens (
  open_id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email_id         UUID NOT NULL REFERENCES mail_fort.outbound_logs(email_id) ON DELETE CASCADE,
  opened_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  ip               INET,
  user_agent       TEXT,
  is_proxy         BOOLEAN NOT NULL DEFAULT FALSE,  -- Apple Privacy Relay, Gmail proxy
  is_first_open    BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE INDEX idx_opens_email ON mail_fort.outbound_opens(email_id);

CREATE TABLE mail_fort.outbound_clicks (
  click_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email_id         UUID NOT NULL REFERENCES mail_fort.outbound_logs(email_id) ON DELETE CASCADE,
  link_url         TEXT NOT NULL,
  clicked_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  ip               INET,
  user_agent       TEXT
);

CREATE INDEX idx_clicks_email ON mail_fort.outbound_clicks(email_id);

CREATE TABLE mail_fort.outbound_bounces (
  bounce_id        UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email_id         UUID NOT NULL REFERENCES mail_fort.outbound_logs(email_id) ON DELETE CASCADE,
  bounce_type      VARCHAR(20) NOT NULL,  -- hard, soft, block
  reason           TEXT,
  bounced_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE mail_fort.suppression_list (
  email            VARCHAR(255) PRIMARY KEY,
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  reason           VARCHAR(50) NOT NULL,  -- hard_bounce, spam_complaint, manual
  added_at         TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_suppression_tenant ON mail_fort.suppression_list(tenant_id);

CREATE TABLE mail_fort.provider_settings (
  setting_id       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  provider         VARCHAR(50) NOT NULL,
  credentials      JSONB NOT NULL,  -- Encrypted API keys
  is_active        BOOLEAN NOT NULL DEFAULT TRUE,
  priority_order   INTEGER NOT NULL DEFAULT 1,  -- 1 = primary, 2 = fallback
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(tenant_id, provider)
);

CREATE TABLE mail_fort.provider_health (
  provider         VARCHAR(50) PRIMARY KEY,
  status           VARCHAR(20) NOT NULL DEFAULT 'healthy',  -- healthy, degraded, down
  last_check       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  latency_ms       INTEGER,
  success_rate     DECIMAL(5, 2),  -- Percentage
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- INBOUND EMAIL
-- ============================================================================

CREATE TABLE mail_fort.inbound_logs (
  message_id       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  mailbox_id       UUID NOT NULL REFERENCES mail_fort.mailboxes(mailbox_id) ON DELETE CASCADE,
  sender_email     VARCHAR(255) NOT NULL,
  recipient_email  VARCHAR(255) NOT NULL,
  subject          TEXT,
  size_bytes       INTEGER NOT NULL,
  received_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  spf_result       VARCHAR(20),  -- pass, fail, softfail, neutral, none
  dkim_result      VARCHAR(20),  -- pass, fail, none
  dmarc_result     VARCHAR(20),  -- pass, fail, none
  spam_score       DECIMAL(5, 2),
  spam_action      VARCHAR(20),  -- deliver, mark_spam, quarantine, reject
  virus_scan       VARCHAR(20),  -- clean, infected, error
  virus_name       VARCHAR(255)
);

CREATE INDEX idx_inbound_mailbox ON mail_fort.inbound_logs(mailbox_id, received_at DESC);

CREATE TABLE mail_fort.mail_messages (
  message_id       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  mailbox_id       UUID NOT NULL REFERENCES mail_fort.mailboxes(mailbox_id) ON DELETE CASCADE,
  folder           VARCHAR(50) NOT NULL DEFAULT 'INBOX',
  maildir_path     TEXT NOT NULL,  -- MinIO path
  size_bytes       INTEGER NOT NULL,
  flags            TEXT[] DEFAULT '{}',  -- \Seen, \Answered, \Flagged, \Deleted, \Draft
  internal_date    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_messages_mailbox_folder ON mail_fort.mail_messages(mailbox_id, folder);

CREATE TABLE mail_fort.spam_whitelist (
  whitelist_id     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  email            VARCHAR(255),
  domain           VARCHAR(255),
  added_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (email IS NOT NULL OR domain IS NOT NULL)
);

CREATE TABLE mail_fort.spam_blacklist (
  blacklist_id     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  email            VARCHAR(255),
  domain           VARCHAR(255),
  added_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (email IS NOT NULL OR domain IS NOT NULL)
);

-- ============================================================================
-- ABUSE & MONITORING
-- ============================================================================

CREATE TABLE mail_fort.abuse_events (
  event_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  event_type       VARCHAR(50) NOT NULL,  -- high_bounce_rate, high_complaint_rate, blacklist_hit
  severity         VARCHAR(20) NOT NULL,  -- warning, critical
  details          JSONB,
  detected_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE mail_fort.abuse_suspensions (
  suspension_id    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  reason           TEXT NOT NULL,
  suspended_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  reinstated_at    TIMESTAMPTZ
);

CREATE TABLE mail_fort.reputation_scores (
  tenant_id        UUID PRIMARY KEY REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  bounce_rate      DECIMAL(5, 2) NOT NULL DEFAULT 0.0,  -- Percentage
  complaint_rate   DECIMAL(5, 2) NOT NULL DEFAULT 0.0,  -- Percentage
  score            INTEGER NOT NULL DEFAULT 100,  -- 0-100
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- BILLING
-- ============================================================================

CREATE TABLE mail_fort.billing_invoices (
  invoice_id       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  billing_period   VARCHAR(7) NOT NULL,  -- YYYY-MM
  email_count      INTEGER NOT NULL,
  storage_gb       DECIMAL(10, 2) NOT NULL,
  email_cost       DECIMAL(10, 2) NOT NULL,
  storage_cost     DECIMAL(10, 2) NOT NULL,
  total_amount     DECIMAL(10, 2) NOT NULL,
  status           VARCHAR(20) NOT NULL DEFAULT 'pending',  -- pending, paid, overdue
  due_date         DATE NOT NULL,
  paid_at          TIMESTAMPTZ,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_invoices_tenant ON mail_fort.billing_invoices(tenant_id, billing_period DESC);

-- ============================================================================
-- MIGRATION
-- ============================================================================

CREATE TABLE mail_fort.migration_jobs (
  job_id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID NOT NULL REFERENCES mail_fort.tenants(tenant_id) ON DELETE CASCADE,
  mailbox_id       UUID NOT NULL REFERENCES mail_fort.mailboxes(mailbox_id) ON DELETE CASCADE,
  source           VARCHAR(50) NOT NULL,  -- gmail, outlook, imap
  status           VARCHAR(20) NOT NULL DEFAULT 'pending',  -- pending, running, paused, completed, failed
  total_emails     INTEGER,
  imported_emails  INTEGER NOT NULL DEFAULT 0,
  failed_emails    INTEGER NOT NULL DEFAULT 0,
  progress_percent DECIMAL(5, 2),
  started_at       TIMESTAMPTZ,
  completed_at     TIMESTAMPTZ,
  error_message    TEXT,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- AUDIT LOGS
-- ============================================================================

CREATE TABLE mail_fort.audit_logs (
  log_id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        UUID REFERENCES mail_fort.tenants(tenant_id) ON DELETE SET NULL,
  user_id          UUID REFERENCES mail_fort.tenant_users(user_id) ON DELETE SET NULL,
  action           VARCHAR(100) NOT NULL,  -- login, email_sent, settings_changed
  entity_type      VARCHAR(50),  -- tenant, mailbox, domain
  entity_id        UUID,
  ip               INET,
  user_agent       TEXT,
  details          JSONB,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_audit_tenant ON mail_fort.audit_logs(tenant_id, created_at DESC);
CREATE INDEX idx_audit_user ON mail_fort.audit_logs(user_id, created_at DESC);

-- ============================================================================
-- SCHEMA COMPLETION MESSAGE
-- ============================================================================

DO $$
BEGIN
  RAISE NOTICE 'MailFort PostgreSQL schema created successfully';
  RAISE NOTICE 'Schema: mail_fort';
  RAISE NOTICE 'Tables created: %', (SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'mail_fort');
END $$;
