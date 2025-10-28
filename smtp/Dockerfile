# MailFort SMTP Server Dockerfile
# Haraka SMTP server for inbound/outbound email

FROM node:20-alpine

# Install build dependencies for Haraka
RUN apk add --no-cache python3 make g++

# Install Haraka globally
RUN npm install -g Haraka

# Set working directory
WORKDIR /app

# Copy Haraka configuration
COPY config /etc/haraka

# Copy custom plugins
COPY plugins /etc/haraka/plugins

# Expose SMTP ports
EXPOSE 25 587

# Health check (test SMTP connection)
HEALTHCHECK --interval=30s --timeout=10s --start-period=40s --retries=3 \
    CMD nc -z localhost 25 || exit 1

# Start Haraka
CMD ["haraka", "-c", "/etc/haraka"]
