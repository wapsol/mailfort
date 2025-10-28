import { Worker } from 'bullmq'
import { config } from 'dotenv'
import Redis from 'ioredis'

// Load environment variables
config()

const REDIS_URL = process.env.REDIS_URL || 'redis://localhost:6379'

// Create Redis connection
const connection = new Redis(REDIS_URL, {
  maxRetriesPerRequest: null,
})

// Email sending job processor
async function processEmailJob(job: any) {
  console.log(`📧 Processing email job ${job.id}`)
  console.log(`To: ${job.data.to}`)
  console.log(`Subject: ${job.data.subject}`)

  // TODO: Implement actual email sending logic with ESP providers
  // For now, just simulate processing
  await new Promise(resolve => setTimeout(resolve, 1000))

  console.log(`✅ Email job ${job.id} completed`)

  return { status: 'sent', jobId: job.id }
}

// Create BullMQ worker
const worker = new Worker('email-queue', processEmailJob, {
  connection,
  concurrency: parseInt(process.env.WORKER_CONCURRENCY || '10'),
  removeOnComplete: { count: 1000 },
  removeOnFail: { count: 5000 },
})

// Event handlers
worker.on('completed', (job) => {
  console.log(`✅ Job ${job.id} completed successfully`)
})

worker.on('failed', (job, err) => {
  console.error(`❌ Job ${job?.id} failed:`, err.message)
})

worker.on('error', (err) => {
  console.error('❌ Worker error:', err)
})

// Graceful shutdown
process.on('SIGTERM', async () => {
  console.log('🛑 SIGTERM received, closing worker...')
  await worker.close()
  await connection.quit()
  process.exit(0)
})

process.on('SIGINT', async () => {
  console.log('🛑 SIGINT received, closing worker...')
  await worker.close()
  await connection.quit()
  process.exit(0)
})

console.log('🚀 MailFort Worker started')
console.log(`📊 Concurrency: ${worker.opts.concurrency}`)
console.log(`🔗 Redis: ${REDIS_URL}`)
