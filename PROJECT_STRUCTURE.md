# MailFort Project Structure

This document describes the complete structure of the MailFort project.

## Directory Tree

```
/Users/defaultuser/mail_fort/
├── README.md                    # Main documentation and setup guide
├── PROJECT_STRUCTURE.md         # This file
├── .gitignore                   # Git ignore rules
├── .env.example                 # Environment variables template
├── docker-compose.yml           # All 15 services configuration
├── Caddyfile                    # Reverse proxy configuration
│
├── api/                         # API Gateway (Fastify)
│   ├── Dockerfile
│   ├── package.json
│   ├── tsconfig.json
│   ├── .env.example
│   ├── src/
│   │   ├── providers/           # ESP provider implementations
│   │   ├── services/            # Business logic
│   │   └── utils/               # Helper functions
│   └── database/                # Database init scripts
│
├── worker/                      # BullMQ Worker
│   ├── Dockerfile
│   ├── package.json
│   ├── tsconfig.json
│   └── src/
│       ├── workers/             # Job processors
│       └── jobs/                # Job definitions
│
├── smtp/                        # SMTP Server (Haraka)
│   ├── Dockerfile
│   ├── config/                  # Haraka configuration
│   └── plugins/                 # Custom Haraka plugins
│
├── imap/                        # IMAP Server (Dovecot)
│   ├── Dockerfile
│   └── config/                  # Dovecot configuration
│
├── webmail/                     # Webmail UI (React)
│   ├── Dockerfile
│   ├── nginx.conf
│   ├── package.json
│   ├── tsconfig.json
│   ├── vite.config.ts
│   ├── index.html
│   └── src/
│       ├── components/          # React components
│       ├── pages/               # Page components
│       ├── services/            # API client
│       ├── hooks/               # Custom hooks
│       └── utils/               # Helper functions
│
├── admin/                       # Admin Portal (React)
│   ├── Dockerfile
│   ├── nginx.conf
│   ├── package.json
│   ├── tsconfig.json
│   ├── vite.config.ts
│   ├── index.html
│   └── src/
│       ├── components/
│       ├── pages/
│       ├── services/
│       ├── hooks/
│       └── utils/
│
├── tenant/                      # Tenant Portal (React)
│   ├── Dockerfile
│   ├── nginx.conf
│   ├── package.json
│   ├── tsconfig.json
│   ├── vite.config.ts
│   ├── index.html
│   └── src/
│       ├── components/
│       ├── pages/
│       ├── services/
│       ├── hooks/
│       └── utils/
│
├── database/                    # Database initialization
│   ├── postgres/
│   │   ├── init.sql             # Database setup
│   │   └── schema.sql           # Complete schema
│   └── timescale/
│       └── init.sql             # TimescaleDB schema
│
├── config/                      # Service configurations
│   ├── caddy/
│   │   └── Caddyfile
│   ├── rspamd/
│   │   ├── local.d/
│   │   └── override.d/
│   ├── dovecot/
│   │   ├── dovecot.conf
│   │   └── dovecot-sql.conf.ext
│   └── haraka/
│       └── config files
│
└── certs/                       # TLS certificates (Let's Encrypt)
    └── .gitkeep
```

## Services Overview

### 1. mailfort-api (Port 3001)
**Purpose**: REST API gateway for all MailFort operations
**Technology**: Node.js 20 + Fastify + TypeScript
**Dependencies**: postgres, redis, timescale, minio, meilisearch
**Key Features**:
- Email sending API
- Tenant management
- Webhook handling
- Analytics and reporting

### 2. mailfort-worker
**Purpose**: Background job processor for email sending
**Technology**: Node.js 20 + BullMQ + TypeScript
**Dependencies**: postgres, redis, ESP APIs
**Key Features**:
- Async email sending
- Retry logic
- Provider failover
- Queue management

### 3. mailfort-smtp (Ports 25, 587)
**Purpose**: SMTP server for sending/receiving emails
**Technology**: Haraka (Node.js SMTP server)
**Dependencies**: postgres, redis, rspamd, clamav, minio
**Key Features**:
- Inbound email reception
- Outbound email relay
- Spam filtering integration
- Virus scanning integration

### 4. mailfort-imap (Ports 143, 993)
**Purpose**: IMAP server for mailbox access
**Technology**: Dovecot
**Dependencies**: postgres, minio
**Key Features**:
- IMAP4rev1 protocol
- Maildir storage
- Quota management
- TLS encryption

### 5. mailfort-webmail (Port 8080)
**Purpose**: Modern webmail client
**Technology**: React 18 + Vite + TypeScript
**Dependencies**: mailfort-api
**Key Features**:
- Email reading/composing
- Rich text editor
- Folder management
- Search functionality

### 6. mailfort-admin (Port 8081)
**Purpose**: Admin portal for platform operators
**Technology**: React 18 + Vite + TypeScript
**Dependencies**: mailfort-api
**Key Features**:
- Tenant management
- Billing dashboard
- Abuse monitoring
- System analytics

### 7. mailfort-tenant (Port 8082)
**Purpose**: Self-service portal for tenants
**Technology**: React 18 + Vite + TypeScript
**Dependencies**: mailfort-api
**Key Features**:
- Domain management
- Mailbox creation
- API key generation
- Usage statistics

### 8. rspamd (Ports 11333, 11334)
**Purpose**: Modern spam filter
**Technology**: Rspamd
**Dependencies**: redis
**Key Features**:
- Machine learning spam detection
- Bayesian filtering
- DNS blacklist checking
- Custom rules

### 9. clamav (Port 3310)
**Purpose**: Virus scanner
**Technology**: ClamAV
**Dependencies**: none
**Key Features**:
- Real-time virus scanning
- Automatic definition updates
- Attachment scanning
- Quarantine support

### 10. postgres (Port 5432)
**Purpose**: Primary database for metadata
**Technology**: PostgreSQL 16
**Dependencies**: none
**Key Features**:
- Tenants, domains, mailboxes
- Email logs
- API keys
- Audit logs

### 11. timescale (Port 5433)
**Purpose**: Time-series database for billing
**Technology**: TimescaleDB (PostgreSQL 15 extension)
**Dependencies**: none
**Key Features**:
- Usage-based billing
- Analytics aggregates
- Historical reporting
- Data retention policies

### 12. redis (Port 6379)
**Purpose**: Cache and job queue
**Technology**: Redis 7
**Dependencies**: none
**Key Features**:
- BullMQ job queue
- Session storage
- Rate limiting
- Caching

### 13. minio (Ports 9000, 9001)
**Purpose**: S3-compatible object storage
**Technology**: MinIO
**Dependencies**: none
**Key Features**:
- Email storage (Maildir)
- Attachment storage
- Backup storage
- Web console

### 14. meilisearch (Port 7700)
**Purpose**: Full-text search engine
**Technology**: Meilisearch 1.6
**Dependencies**: none
**Key Features**:
- Instant email search
- Typo-tolerant
- Lightweight
- RESTful API

### 15. caddy (Ports 80, 443)
**Purpose**: Reverse proxy with automatic HTTPS
**Technology**: Caddy 2
**Dependencies**: all web services
**Key Features**:
- Automatic Let's Encrypt
- HTTP/2 and HTTP/3
- Load balancing
- TLS termination

## Ports Summary

| Service | Port(s) | Protocol | External Access |
|---------|---------|----------|-----------------|
| caddy | 80, 443 | HTTP/HTTPS | Yes |
| mailfort-api | 3001 | HTTP | Via Caddy |
| mailfort-smtp | 25, 587 | SMTP | Yes |
| mailfort-imap | 143, 993 | IMAP | Yes |
| mailfort-webmail | 8080 | HTTP | Via Caddy |
| mailfort-admin | 8081 | HTTP | Via Caddy |
| mailfort-tenant | 8082 | HTTP | Via Caddy |
| postgres | 5432 | PostgreSQL | No |
| timescale | 5433 | PostgreSQL | No |
| redis | 6379 | Redis | No |
| minio | 9000, 9001 | S3 API, Web | No (9001 optional) |
| meilisearch | 7700 | HTTP | No |
| rspamd | 11333, 11334 | HTTP | No (11333 optional) |
| clamav | 3310 | TCP | No |

## Data Volumes

All persistent data is stored in Docker volumes:

- `postgres_data` - PostgreSQL database
- `timescale_data` - TimescaleDB database
- `redis_data` - Redis persistence
- `minio_data` - Email and file storage
- `meilisearch_data` - Search indexes
- `rspamd_data` - Rspamd learning data
- `clamav_data` - Virus definitions
- `dovecot_data` - Dovecot indexes
- `caddy_data` - Caddy certificates
- `caddy_config` - Caddy configuration

## Development Workflow

### Starting the Platform

```bash
# 1. Configure environment
cp .env.example .env
nano .env

# 2. Start all services
docker-compose up -d

# 3. Check status
docker-compose ps
```

### Developing Individual Services

**API**:
```bash
cd api
npm install
npm run dev
```

**Worker**:
```bash
cd worker
npm install
npm run dev
```

**Webmail**:
```bash
cd webmail
npm install
npm run dev
```

### Database Migrations

**PostgreSQL**:
```bash
docker-compose exec postgres psql -U postgres -d mailfort -f /path/to/migration.sql
```

**TimescaleDB**:
```bash
docker-compose exec timescale psql -U postgres -d recloud_billing -f /path/to/migration.sql
```

### Logs and Debugging

**View all logs**:
```bash
docker-compose logs -f
```

**View specific service**:
```bash
docker-compose logs -f mailfort-api
docker-compose logs -f mailfort-worker
```

### Testing

**Unit tests**:
```bash
cd api && npm test
cd worker && npm test
```

**Integration tests**:
```bash
cd api && npm run test:integration
```

## Next Steps

1. ✅ Project structure created
2. ✅ Docker Compose configured
3. ✅ Database schemas defined
4. ⏭️ Implement API endpoints (TIER 1 Feature #1)
5. ⏭️ Build Admin UI
6. ⏭️ Build Tenant Portal
7. ⏭️ Implement email sending
8. ⏭️ Add email tracking

## Documentation

- **Main README**: `README.md`
- **Full Specification**: `/Users/defaultuser/rc4_web/specs/14f-mail-fort.md`
- **API Documentation**: Coming soon
- **Deployment Guide**: Coming soon

## Support

For questions or issues:
- Review README.md for setup instructions
- Check docker-compose logs for errors
- Consult the specification in `/Users/defaultuser/rc4_web/specs/14f-mail-fort.md`
