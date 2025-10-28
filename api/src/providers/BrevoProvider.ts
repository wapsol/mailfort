/**
 * Brevo Email Provider Implementation
 *
 * Primary email service provider for mail_gateway.
 * Uses Brevo SDK for transactional email delivery.
 */

import * as brevo from '@getbrevo/brevo';
import crypto from 'crypto';
import {
  EmailProvider,
  ProviderConfig,
  EmailRequest,
  EmailResponse,
  WebhookEvent,
  ProviderTestResult,
  ProviderStats,
  ProviderError,
  ProviderAuthError,
  WebhookEventType,
} from './EmailProvider.interface';
import { logger } from '../utils/logger';

export class BrevoProvider implements EmailProvider {
  readonly name = 'brevo';
  private apiKey!: string;
  private client!: brevo.TransactionalEmailsApi;
  private accountApi!: brevo.AccountApi;
  private webhookSecret?: string;
  private initialized = false;

  /**
   * Initialize Brevo provider with API credentials
   */
  async initialize(config: ProviderConfig): Promise<void> {
    try {
      this.apiKey = config.api_key;
      this.webhookSecret = config.webhook_secret;

      // Initialize Brevo SDK
      const apiInstance = new brevo.TransactionalEmailsApi();
      apiInstance.setApiKey(brevo.TransactionalEmailsApiApiKeys.apiKey, this.apiKey);
      this.client = apiInstance;

      // Initialize account API for stats
      const accountApiInstance = new brevo.AccountApi();
      accountApiInstance.setApiKey(brevo.AccountApiApiKeys.apiKey, this.apiKey);
      this.accountApi = accountApiInstance;

      this.initialized = true;
      logger.info('[BrevoProvider] Initialized successfully');
    } catch (error) {
      logger.error('[BrevoProvider] Initialization failed:', error);
      throw new ProviderAuthError('brevo', 'Failed to initialize Brevo provider', error);
    }
  }

  /**
   * Shutdown provider (cleanup resources)
   */
  async shutdown(): Promise<void> {
    this.initialized = false;
    logger.info('[BrevoProvider] Shutdown complete');
  }

  /**
   * Send single email via Brevo
   */
  async send(email: EmailRequest): Promise<EmailResponse> {
    if (!this.initialized) {
      throw new ProviderError('brevo', 'NOT_INITIALIZED', 'Provider not initialized');
    }

    try {
      const sendSmtpEmail = new brevo.SendSmtpEmail();

      // Sender
      sendSmtpEmail.sender = {
        email: email.from.email,
        name: email.from.name || email.from.email,
      };

      // Recipient
      sendSmtpEmail.to = [
        {
          email: email.to.email,
          name: email.to.name || email.to.email,
        },
      ];

      // Reply-to
      if (email.reply_to) {
        sendSmtpEmail.replyTo = { email: email.reply_to };
      }

      // Content
      sendSmtpEmail.subject = email.subject;
      sendSmtpEmail.htmlContent = email.body_html;
      sendSmtpEmail.textContent = email.body_text || this.stripHtml(email.body_html);

      // Template support
      if (email.template_id) {
        // Brevo requires numeric template IDs
        const templateId = parseInt(email.template_id, 10);
        if (!isNaN(templateId)) {
          sendSmtpEmail.templateId = templateId;
          sendSmtpEmail.params = email.template_vars || {};
        }
      }

      // Tags/metadata
      if (email.tags && email.tags.length > 0) {
        sendSmtpEmail.tags = email.tags;
      }

      // Send email
      const response = await this.client.sendTransacEmail(sendSmtpEmail);

      logger.info('[BrevoProvider] Email sent successfully', {
        messageId: response.messageId,
        to: email.to.email,
      });

      return {
        provider_message_id: response.messageId,
        status: 'sent',
      };
    } catch (error: any) {
      logger.error('[BrevoProvider] Send failed:', error);

      return {
        provider_message_id: null,
        status: 'failed',
        error: {
          code: error.response?.body?.code || error.code || 'UNKNOWN_ERROR',
          message: error.response?.body?.message || error.message || 'Unknown error',
        },
      };
    }
  }

  /**
   * Send batch of emails
   * Note: Brevo doesn't have native batch API, so we send individually
   */
  async sendBatch(emails: EmailRequest[]): Promise<EmailResponse[]> {
    logger.info(`[BrevoProvider] Sending batch of ${emails.length} emails`);

    const results: EmailResponse[] = [];

    for (const email of emails) {
      const result = await this.send(email);
      results.push(result);

      // Small delay to avoid rate limiting (10 emails/second)
      await this.sleep(100);
    }

    return results;
  }

  /**
   * Test connection to Brevo API
   */
  async testConnection(): Promise<ProviderTestResult> {
    try {
      const account = await this.accountApi.getAccount();

      logger.info('[BrevoProvider] Connection test successful', {
        email: account.email,
      });

      return {
        success: true,
        provider: 'brevo',
        account_email: account.email,
        daily_quota: account.plan?.[0]?.credits || 0,
        daily_used: account.plan?.[0]?.creditsUsed || 0,
        daily_remaining: (account.plan?.[0]?.credits || 0) - (account.plan?.[0]?.creditsUsed || 0),
      };
    } catch (error: any) {
      logger.error('[BrevoProvider] Connection test failed:', error);

      return {
        success: false,
        provider: 'brevo',
        error: error.message || 'Connection test failed',
      };
    }
  }

  /**
   * Get provider statistics
   */
  async getStats(): Promise<ProviderStats> {
    try {
      const account = await this.accountApi.getAccount();
      const dailyQuota = account.plan?.[0]?.credits || 0;
      const dailyUsed = account.plan?.[0]?.creditsUsed || 0;

      return {
        provider: 'brevo',
        emails_sent_today: dailyUsed,
        emails_sent_this_month: 0, // Not provided by Brevo API
        daily_quota: dailyQuota,
        daily_remaining: dailyQuota - dailyUsed,
        health_score: 1.0,
      };
    } catch (error: any) {
      logger.error('[BrevoProvider] Failed to get stats:', error);
      throw new ProviderError('brevo', 'STATS_ERROR', 'Failed to get provider stats', error);
    }
  }

  /**
   * Parse Brevo webhook event
   */
  parseWebhook(payload: any, signature?: string): WebhookEvent {
    const eventType = this.mapBrevoEvent(payload.event);

    return {
      event_type: eventType,
      provider_message_id: payload['message-id'] || payload.messageId,
      email: payload.email,
      timestamp: new Date((payload.ts_event || payload.date) * 1000),
      link: payload.link,
      reason: payload.reason,
      metadata: {
        tag: payload.tag,
        sending_ip: payload['sending_ip'] || payload.sending_ip,
        subject: payload.subject,
      },
    };
  }

  /**
   * Verify Brevo webhook signature
   */
  verifyWebhookSignature(payload: any, signature: string): boolean {
    if (!this.webhookSecret) {
      logger.warn('[BrevoProvider] No webhook secret configured, skipping verification');
      return true; // No signature verification if secret not configured
    }

    try {
      const computedSignature = crypto
        .createHmac('sha256', this.webhookSecret)
        .update(JSON.stringify(payload))
        .digest('hex');

      const isValid = crypto.timingSafeEqual(
        Buffer.from(signature),
        Buffer.from(computedSignature)
      );

      if (!isValid) {
        logger.warn('[BrevoProvider] Invalid webhook signature');
      }

      return isValid;
    } catch (error) {
      logger.error('[BrevoProvider] Signature verification failed:', error);
      return false;
    }
  }

  /**
   * Map Brevo event types to standard event types
   */
  private mapBrevoEvent(event: string): WebhookEventType {
    const mapping: Record<string, WebhookEventType> = {
      delivered: 'delivered',
      opened: 'opened',
      click: 'clicked',
      hard_bounce: 'bounced',
      soft_bounce: 'bounced',
      blocked: 'bounced',
      spam: 'complained',
      unsubscribed: 'unsubscribed',
    };

    return mapping[event] || 'delivered';
  }

  /**
   * Strip HTML tags to generate plain text
   */
  private stripHtml(html: string): string {
    return html
      .replace(/<style[^>]*>.*?<\/style>/gi, '')
      .replace(/<script[^>]*>.*?<\/script>/gi, '')
      .replace(/<[^>]+>/g, '')
      .replace(/\s+/g, ' ')
      .trim();
  }

  /**
   * Sleep helper for rate limiting
   */
  private sleep(ms: number): Promise<void> {
    return new Promise((resolve) => setTimeout(resolve, ms));
  }
}
