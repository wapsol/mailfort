import express from 'express'
import cors from 'cors'
import helmet from 'helmet'
import compression from 'compression'
import { config } from 'dotenv'
import { BrevoProvider } from './providers/BrevoProvider'
import { EmailRequest } from './providers/EmailProvider.interface'
import { logger } from './utils/logger'

// Load environment variables
config()

const app = express()
const PORT = process.env.PORT || 3001

// Initialize Brevo provider
const brevoProvider = new BrevoProvider()

// Middleware
app.use(helmet())
app.use(cors())
app.use(compression())
app.use(express.json())
app.use(express.urlencoded({ extended: true }))

// Initialize provider on startup
async function initializeProviders() {
  try {
    if (!process.env.BREVO_API_KEY) {
      logger.warn('BREVO_API_KEY not configured - email sending will not work')
      return
    }

    await brevoProvider.initialize({
      api_key: process.env.BREVO_API_KEY,
      webhook_secret: process.env.BREVO_WEBHOOK_SECRET,
    })
    logger.info('✅ Brevo provider initialized successfully')
  } catch (error) {
    logger.error('❌ Failed to initialize Brevo provider:', error)
  }
}

// Health check endpoint
app.get('/health', (req, res) => {
  res.json({
    status: 'ok',
    service: 'mailfort-api',
    timestamp: new Date().toISOString(),
  })
})

// Root endpoint
app.get('/', (req, res) => {
  res.json({
    service: 'MailFort API',
    version: '1.0.0',
    status: 'running',
    endpoints: {
      health: 'GET /health',
      send_email: 'POST /api/send-email',
      test_connection: 'GET /api/test-connection',
    },
  })
})

// Test Brevo connection
app.get('/api/test-connection', async (req, res) => {
  try {
    const testResult = await brevoProvider.testConnection()
    res.json(testResult)
  } catch (error: any) {
    logger.error('Test connection failed:', error)
    res.status(500).json({
      success: false,
      error: error.message,
    })
  }
})

// Send email endpoint
app.post('/api/send-email', async (req, res) => {
  try {
    const {
      to,
      from,
      subject,
      body_html,
      body_text,
      reply_to,
      tags,
      template_id,
      template_vars,
    } = req.body

    // Validation
    if (!to || !to.email) {
      return res.status(400).json({
        success: false,
        error: 'Missing required field: to.email',
      })
    }

    if (!subject) {
      return res.status(400).json({
        success: false,
        error: 'Missing required field: subject',
      })
    }

    if (!body_html && !template_id) {
      return res.status(400).json({
        success: false,
        error: 'Either body_html or template_id is required',
      })
    }

    // Build email request
    const emailRequest: EmailRequest = {
      to: {
        email: to.email,
        name: to.name,
      },
      from: from || {
        email: process.env.BREVO_SENDER_EMAIL || 'noreply@yourdomain.com',
        name: process.env.BREVO_SENDER_NAME || 'MailFort',
      },
      subject,
      body_html: body_html || '',
      body_text,
      reply_to,
      tags,
      template_id,
      template_vars,
    }

    logger.info('Sending email:', {
      to: emailRequest.to.email,
      subject: emailRequest.subject,
    })

    // Send email via Brevo
    const response = await brevoProvider.send(emailRequest)

    if (response.status === 'sent') {
      res.json({
        success: true,
        message_id: response.provider_message_id,
        status: response.status,
      })
    } else {
      res.status(500).json({
        success: false,
        error: response.error,
        status: response.status,
      })
    }
  } catch (error: any) {
    logger.error('Send email failed:', error)
    res.status(500).json({
      success: false,
      error: error.message || 'Failed to send email',
    })
  }
})

// Brevo webhook endpoint
app.post('/api/webhooks/brevo', async (req, res) => {
  try {
    const signature = req.headers['x-brevo-signature'] as string
    const isValid = brevoProvider.verifyWebhookSignature(req.body, signature)

    if (!isValid && process.env.NODE_ENV === 'production') {
      return res.status(401).json({ error: 'Invalid signature' })
    }

    const webhookEvent = brevoProvider.parseWebhook(req.body, signature)

    logger.info('Webhook received:', {
      event_type: webhookEvent.event_type,
      email: webhookEvent.email,
      message_id: webhookEvent.provider_message_id,
    })

    // TODO: Store webhook event in database

    res.json({ success: true, event_type: webhookEvent.event_type })
  } catch (error: any) {
    logger.error('Webhook processing failed:', error)
    res.status(500).json({ error: error.message })
  }
})

// 404 handler
app.use((req, res) => {
  res.status(404).json({
    error: 'Not Found',
    message: `Route ${req.method} ${req.path} not found`,
  })
})

// Error handler
app.use((err: Error, req: express.Request, res: express.Response, next: express.NextFunction) => {
  logger.error('Error:', err)
  res.status(500).json({
    error: 'Internal Server Error',
    message: process.env.NODE_ENV === 'development' ? err.message : 'An error occurred',
  })
})

// Start server
async function startServer() {
  await initializeProviders()

  app.listen(PORT, () => {
    logger.info(`✅ MailFort API server running on port ${PORT}`)
    logger.info(`📡 Health check: http://localhost:${PORT}/health`)
    logger.info(`📧 Send email: POST http://localhost:${PORT}/api/send-email`)
    logger.info(`🌍 Environment: ${process.env.NODE_ENV || 'development'}`)
  })
}

startServer().catch((error) => {
  logger.error('Failed to start server:', error)
  process.exit(1)
})

export default app
