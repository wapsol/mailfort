# MailFort API - Simple Dockerfile
FROM node:20-slim

# Install system dependencies
RUN apt-get update && apt-get install -y \
    curl \
    && rm -rf /var/lib/apt/lists/*

# Set working directory
WORKDIR /app

# Copy package files
COPY api/package*.json ./

# Install dependencies (including dev dependencies for ts-node-dev)
RUN npm ci

# Copy application source
COPY api/ ./

# Create logs directory
RUN mkdir -p /logs

# Expose port
EXPOSE 3001

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=40s --retries=3 \
  CMD curl -f http://localhost:3001/health || exit 1

# Start application
CMD ["npm", "run", "dev"]
