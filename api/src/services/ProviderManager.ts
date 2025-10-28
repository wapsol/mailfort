/**
 * Provider Manager
 *
 * Manages multiple email providers with automatic failover, health tracking,
 * and load balancing. Core service for mail_gateway reliability.
 */

import { Pool } from 'pg';
import {
  EmailProvider,
  EmailRequest,
  EmailResponse,
  ProviderSettings,
  ProviderError,
} from '../providers/EmailProvider.interface';
import { BrevoProvider } from '../providers/BrevoProvider';
import { logger } from '../utils/logger';

export class ProviderManager {
  private providers: Map<string, EmailProvider> = new Map();
  private db: Pool;

  constructor(dbPool: Pool) {
    this.db = dbPool;
  }

  /**
   * Initialize all active providers from database
   */
  async initialize(): Promise<void> {
    try {
      // Load provider settings from database
      const result = await this.db.query<ProviderSettings>(`
        SELECT * FROM provider_settings
        WHERE is_active = true
        ORDER BY priority ASC
      `);

      const settings = result.rows;

      logger.info(`[ProviderManager] Loading ${settings.length} active providers`);

      for (const setting of settings) {
        await this.loadProvider(setting);
      }

      logger.info('[ProviderManager] All providers initialized');
    } catch (error) {
      logger.error('[ProviderManager] Initialization failed:', error);
      throw error;
    }
  }

  /**
   * Load and initialize a single provider
   */
  private async loadProvider(setting: ProviderSettings): Promise<void> {
    try {
      let provider: EmailProvider;

      // Create provider instance based on provider_name
      switch (setting.provider_name) {
        case 'brevo':
          provider = new BrevoProvider();
          break;
        // Future providers:
        // case 'sendgrid':
        //   provider = new SendGridProvider();
        //   break;
        // case 'aws_ses':
        //   provider = new AWSSESProvider();
        //   break;
        default:
          logger.warn(`[ProviderManager] Unknown provider: ${setting.provider_name}`);
          return;
      }

      // Initialize provider with config
      await provider.initialize({
        api_key: setting.api_key,
        api_endpoint: setting.api_endpoint,
        smtp_host: setting.smtp_host,
        smtp_port: setting.smtp_port,
        smtp_username: setting.smtp_username,
        smtp_password: setting.smtp_password,
        webhook_secret: setting.config?.webhook_secret,
        config: setting.config,
      });

      // Store provider
      this.providers.set(setting.provider_name, provider);

      logger.info(`[ProviderManager] Loaded provider: ${setting.provider_name}`);
    } catch (error) {
      logger.error(`[ProviderManager] Failed to load provider ${setting.provider_name}:`, error);
    }
  }

  /**
   * Send email with automatic failover
   *
   * Tries providers in priority order until one succeeds.
   * Updates provider health scores based on results.
   */
  async sendEmailWithFailover(email: EmailRequest): Promise<EmailResponse & { provider: string }> {
    const providers = await this.getActiveProviders();

    if (providers.length === 0) {
      throw new ProviderError('none', 'NO_PROVIDERS', 'No active email providers available');
    }

    let lastError: Error | null = null;

    for (const providerSetting of providers) {
      const provider = this.providers.get(providerSetting.provider_name);

      if (!provider) {
        continue;
      }

      try {
        logger.info(`[ProviderManager] Attempting to send via ${providerSetting.provider_name}`);

        const response = await provider.send(email);

        if (response.status === 'sent') {
          // Success! Update health
          await this.updateProviderHealth(providerSetting.provider_name, true);

          logger.info(`[ProviderManager] Email sent successfully via ${providerSetting.provider_name}`, {
            messageId: response.provider_message_id,
          });

          return {
            ...response,
            provider: providerSetting.provider_name,
          };
        } else if (response.status === 'failed' && response.error) {
          lastError = new Error(`${response.error.code}: ${response.error.message}`);
          await this.updateProviderHealth(providerSetting.provider_name, false);
          logger.warn(`[ProviderManager] Provider ${providerSetting.provider_name} failed:`, response.error);
          continue;
        }
      } catch (error: any) {
        lastError = error;
        await this.updateProviderHealth(providerSetting.provider_name, false);
        logger.error(`[ProviderManager] Provider ${providerSetting.provider_name} error:`, error);
        continue; // Try next provider
      }
    }

    // All providers failed
    logger.error('[ProviderManager] All providers failed');

    throw new ProviderError(
      'all',
      'ALL_PROVIDERS_FAILED',
      lastError?.message || 'All email providers failed'
    );
  }

  /**
   * Get active providers sorted by priority and health
   */
  private async getActiveProviders(): Promise<ProviderSettings[]> {
    const result = await this.db.query<ProviderSettings>(`
      SELECT * FROM provider_settings
      WHERE is_active = true AND health_score > 0.3
      ORDER BY priority ASC, health_score DESC
    `);

    return result.rows;
  }

  /**
   * Update provider health score
   *
   * Increments success/failure counters and adjusts health score.
   * Automatically deactivates providers with very low health.
   */
  private async updateProviderHealth(providerName: string, success: boolean): Promise<void> {
    try {
      if (success) {
        await this.db.query(`
          UPDATE provider_settings
          SET
            success_count = success_count + 1,
            last_success_at = NOW(),
            health_score = LEAST(1.0, health_score + 0.01)
          WHERE provider_name = $1
        `, [providerName]);

        logger.debug(`[ProviderManager] Increased health for ${providerName}`);
      } else {
        await this.db.query(`
          UPDATE provider_settings
          SET
            failure_count = failure_count + 1,
            last_failure_at = NOW(),
            health_score = GREATEST(0.0, health_score - 0.05)
          WHERE provider_name = $1
        `, [providerName]);

        logger.warn(`[ProviderManager] Decreased health for ${providerName}`);

        // Check if provider should be auto-disabled
        const result = await this.db.query<{ health_score: number }>(`
          SELECT health_score FROM provider_settings
          WHERE provider_name = $1
        `, [providerName]);

        const healthScore = result.rows[0]?.health_score || 1.0;

        if (healthScore < 0.3) {
          logger.error(`[ProviderManager] Auto-disabling ${providerName} due to low health: ${healthScore}`);

          await this.db.query(`
            UPDATE provider_settings
            SET is_active = false
            WHERE provider_name = $1
          `, [providerName]);

          // TODO: Send alert to admins
        }
      }
    } catch (error) {
      logger.error('[ProviderManager] Failed to update provider health:', error);
    }
  }

  /**
   * Get provider by name
   */
  getProvider(providerName: string): EmailProvider | undefined {
    return this.providers.get(providerName);
  }

  /**
   * Get all loaded providers
   */
  getAllProviders(): Map<string, EmailProvider> {
    return this.providers;
  }

  /**
   * Reload provider settings from database
   */
  async reloadProviders(): Promise<void> {
    logger.info('[ProviderManager] Reloading providers from database');

    // Shutdown existing providers
    for (const [name, provider] of this.providers.entries()) {
      try {
        await provider.shutdown();
        logger.info(`[ProviderManager] Shutdown provider: ${name}`);
      } catch (error) {
        logger.error(`[ProviderManager] Error shutting down ${name}:`, error);
      }
    }

    // Clear existing providers
    this.providers.clear();

    // Reinitialize
    await this.initialize();
  }

  /**
   * Test connection to all providers
   */
  async testAllProviders(): Promise<Record<string, any>> {
    const results: Record<string, any> = {};

    for (const [name, provider] of this.providers.entries()) {
      try {
        const testResult = await provider.testConnection();
        results[name] = testResult;

        // Update tested_at timestamp
        await this.db.query(`
          UPDATE provider_settings
          SET tested_at = NOW()
          WHERE provider_name = $1
        `, [name]);
      } catch (error: any) {
        results[name] = {
          success: false,
          provider: name,
          error: error.message,
        };
      }
    }

    return results;
  }

  /**
   * Shutdown all providers
   */
  async shutdown(): Promise<void> {
    logger.info('[ProviderManager] Shutting down all providers');

    for (const [name, provider] of this.providers.entries()) {
      try {
        await provider.shutdown();
        logger.info(`[ProviderManager] Shutdown provider: ${name}`);
      } catch (error) {
        logger.error(`[ProviderManager] Error shutting down ${name}:`, error);
      }
    }

    this.providers.clear();
  }
}
