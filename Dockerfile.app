# MailFort Unified Application Container
# Combines all application services in a single container

FROM node:20-bullseye

# Install system dependencies
RUN apt-get update && apt-get install -y \
    nginx \
    supervisor \
    postgresql-client \
    redis-tools \
    curl \
    netcat \
    python3 \
    make \
    g++ \
    && rm -rf /var/lib/apt/lists/*

# Create application directories
RUN mkdir -p /app/api /app/worker /var/www/admin /var/www/tenant /app/logs

# Copy and build Admin frontend
WORKDIR /app/admin-build
COPY admin/package*.json ./
RUN npm ci
COPY admin/ ./
RUN npm run build && cp -r dist/* /var/www/admin/

# Copy and build Tenant frontend
WORKDIR /app/tenant-build
COPY tenant/package*.json ./
RUN npm ci
COPY tenant/ ./
RUN npm run build && cp -r dist/* /var/www/tenant/

# Install API dependencies
WORKDIR /app/api
COPY api/package*.json ./
RUN npm ci
COPY api/ ./

# Install Worker dependencies
WORKDIR /app/worker
COPY worker/package*.json ./
RUN npm ci
COPY worker/ ./

# Copy configuration files
COPY supervisord.conf /etc/supervisor/conf.d/mailfort.conf
COPY nginx-app.conf /etc/nginx/sites-available/mailfort
RUN ln -s /etc/nginx/sites-available/mailfort /etc/nginx/sites-enabled/ && \
    rm -f /etc/nginx/sites-enabled/default

# Create log directories
RUN mkdir -p /var/log/supervisor /app/logs

# Expose ports
EXPOSE 3001 8081 8082

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=40s --retries=3 \
    CMD curl -f http://localhost:3001/health || exit 1

# Start supervisor
CMD ["/usr/bin/supervisord", "-n", "-c", "/etc/supervisor/supervisord.conf"]
