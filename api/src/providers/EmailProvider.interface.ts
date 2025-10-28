/**
 * Email Provider Interface
 *
 * Unified interface for all email service providers (ESP).
 * Each provider (Brevo, SendGrid, AWS SES, etc.) implements this interface.
 */

// ============================================================================
// Provider Configuration
// ============================================================================

export interface ProviderConfig {
  api_key: string;
  api_endpoint?: string;
  smtp_host?: string;
  smtp_port?: number;
  smtp_username?: string;
  smtp_password?: string;
  webhook_secret?: string;
  config?: Record<string, any>;  // Provider-specific settings
}

// ============================================================================
// Email Request & Response
// ============================================================================

export interface EmailRecipient {
  email: string;
  name?: string;
}

export interface EmailRequest {
  to: EmailRecipient;
  from: EmailRecipient;
  reply_to?: string;
  subject: string;
  body_html: string;
  body_text?: string;
  template_id?: string;
  template_vars?: Record<string, any>;
  track_opens?: boolean;
  track_clicks?: boolean;
  metadata?: Record<string, any>;
  tags?: string[];
}

export interface EmailResponse {
  provider_message_id: string | null;
  status: 'sent' | 'queued' | 'failed';
  error?: {
    code: string;
    message: string;
  };
}

// ============================================================================
// Webhook Event
// ============================================================================

export type WebhookEventType =
  | 'delivered'
  | 'opened'
  | 'clicked'
  | 'bounced'
  | 'complained'
  | 'unsubscribed';

export interface WebhookEvent {
  event_type: WebhookEventType;
  provider_message_id: string;
  email: string;
  timestamp: Date;
  link?: string;         // For 'clicked' events
  reason?: string;       // For 'bounced' events
  metadata?: Record<string, any>;
}

// ============================================================================
// Provider Testing & Stats
// ============================================================================

export interface ProviderTestResult {
  success: boolean;
  provider: string;
  account_email?: string;
  daily_quota?: number;
  daily_used?: number;
  daily_remaining?: number;
  verified_domains?: string[];
  error?: string;
}

export interface ProviderStats {
  provider: string;
  emails_sent_today: number;
  emails_sent_this_month: number;
  daily_quota: number;
  daily_remaining: number;
  health_score: number;  // 0.0 to 1.0
}

// ============================================================================
// Email Provider Interface
// ============================================================================

export interface EmailProvider {
  // Provider identification
  readonly name: string;

  // Lifecycle methods
  initialize(config: ProviderConfig): Promise<void>;
  shutdown(): Promise<void>;

  // Email sending
  send(email: EmailRequest): Promise<EmailResponse>;
  sendBatch(emails: EmailRequest[]): Promise<EmailResponse[]>;

  // Health & testing
  testConnection(): Promise<ProviderTestResult>;
  getStats(): Promise<ProviderStats>;

  // Webhook handling
  parseWebhook(payload: any, signature?: string): WebhookEvent;
  verifyWebhookSignature(payload: any, signature: string): boolean;
}

// ============================================================================
// Provider Manager Types
// ============================================================================

export interface ProviderHealth {
  provider_name: string;
  is_active: boolean;
  health_score: number;
  success_count: number;
  failure_count: number;
  last_success_at?: Date;
  last_failure_at?: Date;
  tested_at?: Date;
}

export interface ProviderSettings {
  provider_id: number;
  provider_name: string;
  api_key: string;
  api_endpoint?: string;
  smtp_host?: string;
  smtp_port?: number;
  smtp_username?: string;
  smtp_password?: string;
  is_active: boolean;
  is_default: boolean;
  priority: number;
  daily_limit?: number;
  hourly_limit?: number;
  rate_limit?: number;
  success_count: number;
  failure_count: number;
  health_score: number;
  config?: Record<string, any>;
  tested_at?: Date;
  last_success_at?: Date;
  last_failure_at?: Date;
}

// ============================================================================
// Error Types
// ============================================================================

export class ProviderError extends Error {
  constructor(
    public provider: string,
    public code: string,
    message: string,
    public originalError?: any
  ) {
    super(message);
    this.name = 'ProviderError';
  }
}

export class ProviderConnectionError extends ProviderError {
  constructor(provider: string, message: string, originalError?: any) {
    super(provider, 'CONNECTION_ERROR', message, originalError);
    this.name = 'ProviderConnectionError';
  }
}

export class ProviderAuthError extends ProviderError {
  constructor(provider: string, message: string, originalError?: any) {
    super(provider, 'AUTH_ERROR', message, originalError);
    this.name = 'ProviderAuthError';
  }
}

export class ProviderRateLimitError extends ProviderError {
  constructor(provider: string, message: string, originalError?: any) {
    super(provider, 'RATE_LIMIT_ERROR', message, originalError);
    this.name = 'ProviderRateLimitError';
  }
}
