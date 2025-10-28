# MailFort - Simple Mail Sending Service

MailFort is a lightweight mail-sending API service that forwards emails to Brevo (formerly Sendinblue). Built with Node.js, Express, and Docker.

## Features

- Simple REST API for sending emails
- Brevo integration for reliable email delivery
- Email tracking and logging with PostgreSQL
- Redis queue for reliable delivery
- Docker-based deployment
- Webhook support for delivery status updates

## Architecture

- **API Service**: Node.js/Express/TypeScript API with Brevo SDK
- **PostgreSQL**: Email logs and tracking database
- **Redis**: Message queue for reliable email delivery

## Quick Start

### 1. Prerequisites

- Docker and Docker Compose
- Brevo API key (get one at https://app.brevo.com/settings/keys/api)

### 2. Configuration

Copy the example environment file and add your Brevo API key:

```bash
cp .env.example .env
```

Edit `.env` and set your Brevo API key:

```env
BREVO_API_KEY=your_actual_api_key_here
BREVO_SENDER_EMAIL=noreply@yourdomain.com
BREVO_SENDER_NAME=Your App Name
```

### 3. Start Services

```bash
docker-compose up -d
```

This will start:
- **mailfort-api** on port 3001
- **PostgreSQL** on port 5436
- **Redis** on port 6380

### 4. Verify Setup

Check if services are running:

```bash
docker-compose ps
```

Test the API:

```bash
curl http://localhost:3001/health
```

## API Usage

### Send Email

**Endpoint**: `POST /api/send-email`

**Example Request**:

```bash
curl -X POST http://localhost:3001/api/send-email \
  -H "Content-Type: application/json" \
  -d '{
    "to": {
      "email": "recipient@example.com",
      "name": "John Doe"
    },
    "subject": "Welcome to MailFort",
    "body_html": "<h1>Hello!</h1><p>Welcome to our service.</p>",
    "body_text": "Hello! Welcome to our service.",
    "tags": ["welcome", "onboarding"]
  }'
```

**Response** (success):

```json
{
  "success": true,
  "message_id": "<unique-message-id>",
  "status": "sent"
}
```

**Response** (error):

```json
{
  "success": false,
  "error": {
    "code": "ERROR_CODE",
    "message": "Error description"
  },
  "status": "failed"
}
```

### Test Brevo Connection

**Endpoint**: `GET /api/test-connection`

```bash
curl http://localhost:3001/api/test-connection
```

**Response**:

```json
{
  "success": true,
  "provider": "brevo",
  "account_email": "your-brevo-account@example.com",
  "daily_quota": 300,
  "daily_used": 5,
  "daily_remaining": 295
}
```

### Health Check

**Endpoint**: `GET /health`

```bash
curl http://localhost:3001/health
```

**Response**:

```json
{
  "status": "ok",
  "service": "mailfort-api",
  "timestamp": "2025-10-27T18:20:04.433Z"
}
```

## API Parameters

### Send Email Parameters

| Parameter | Type | Required | Description |
|-----------|------|----------|-------------|
| `to.email` | string | Yes | Recipient email address |
| `to.name` | string | No | Recipient name |
| `from.email` | string | No | Sender email (defaults to BREVO_SENDER_EMAIL) |
| `from.name` | string | No | Sender name (defaults to BREVO_SENDER_NAME) |
| `subject` | string | Yes | Email subject |
| `body_html` | string | Yes* | HTML email body |
| `body_text` | string | No | Plain text email body |
| `reply_to` | string | No | Reply-to email address |
| `tags` | array | No | Tags for email categorization |
| `template_id` | string | No | Brevo template ID (alternative to body_html) |
| `template_vars` | object | No | Template variables (when using template_id) |

*Either `body_html` or `template_id` is required

## Development

### View Logs

```bash
# All services
docker-compose logs -f

# API only
docker-compose logs -f mailfort-api

# Database only
docker-compose logs -f mailfort-db
```

### Rebuild After Code Changes

```bash
docker-compose up -d --build
```

### Stop Services

```bash
docker-compose down
```

### Connect to Database

```bash
docker exec -it mailfort-db psql -U postgres -d mailfort
```

## Database Schema

The PostgreSQL database includes tables for:

- `email_logs`: Email sending history and status
- `webhook_events`: Delivery status updates from Brevo

## Webhook Integration

MailFort supports Brevo webhooks for tracking delivery events.

**Endpoint**: `POST /api/webhooks/brevo`

Configure this URL in your Brevo account settings to receive:
- Delivery confirmations
- Opens and clicks
- Bounces and complaints
- Unsubscribes

## Ports

- **3001**: MailFort API
- **5436**: PostgreSQL (external)
- **6380**: Redis (external)

## License

MIT

## Support

For issues or questions, please open an issue on GitHub.
