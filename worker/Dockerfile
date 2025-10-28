# MailFort Worker Dockerfile
# BullMQ worker for email sending jobs

FROM node:20-alpine AS base

# Install dependencies
RUN apk add --no-cache \
    python3 \
    make \
    g++

# Set working directory
WORKDIR /app

# Copy package files
COPY package*.json ./

# Install dependencies
RUN npm ci --only=production && npm cache clean --force

# Development stage
FROM base AS development
ENV NODE_ENV=development

# Install dev dependencies
RUN npm ci

# Copy source code
COPY . .

# Start worker with hot reload
CMD ["npm", "run", "dev"]

# Production stage
FROM base AS production
ENV NODE_ENV=production

# Copy source code
COPY . .

# Build TypeScript
RUN npm run build

# Remove dev dependencies
RUN npm prune --production

# Start production worker
CMD ["npm", "start"]
