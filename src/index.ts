/**
 * Zero-Trust Financial Telemetry System — Express Server
 *
 * Entry point.  Wires together:
 *   - Body parsing middleware
 *   - Route mounting
 *   - Global error handler
 *   - Graceful shutdown (disconnects Prisma on SIGTERM / SIGINT)
 */

import express, { Request, Response, NextFunction } from 'express';
import ingestRouter       from './routes/ingest.route.js';
import transactionsRouter from './routes/transactions.route.js';
import prisma from './lib/prisma.js';

const app = express();
const PORT = process.env.PORT ?? 3000;

// ── Middleware ─────────────────────────────────────────────────
app.use(express.json({ limit: '1mb' }));         // parse JSON bodies
app.use(express.urlencoded({ extended: false })); // safety net for form posts

// ── Health check ───────────────────────────────────────────────
// Lightweight liveness probe — does NOT query the DB so it stays
// fast even when Prisma is warming up.
app.get('/health', (_req: Request, res: Response) => {
  res.json({ status: 'ok', timestamp: new Date().toISOString() });
});

// ── Routes ─────────────────────────────────────────────────────
app.use('/api/ingest',       ingestRouter);
app.use('/api/transactions', transactionsRouter);

// ── 404 handler ────────────────────────────────────────────────
app.use((_req: Request, res: Response) => {
  res.status(404).json({
    status: 'error',
    code: 'NOT_FOUND',
    message: 'The requested route does not exist on this server.',
  });
});

// ── Global error handler ───────────────────────────────────────
// Catches any unhandled errors thrown inside route handlers.
// Never leaks stack traces to the client.
// eslint-disable-next-line @typescript-eslint/no-unused-vars
app.use((err: Error, _req: Request, res: Response, _next: NextFunction) => {
  console.error('[server] Unhandled error:', err);
  res.status(500).json({
    status: 'error',
    code: 'INTERNAL_ERROR',
    message: 'An unexpected error occurred.',
  });
});

// ── Start ──────────────────────────────────────────────────────
const server = app.listen(PORT, () => {
  console.log(`\n🚀  Telemetry ingest server running on http://localhost:${PORT}`);
  console.log(`    POST http://localhost:${PORT}/api/ingest`);
  console.log(`    GET  http://localhost:${PORT}/health\n`);
});

// ── Graceful shutdown ──────────────────────────────────────────
// Ensures Prisma's connection pool is cleanly released so the
// SQLite file is not left in a locked/WAL state.
async function shutdown(signal: string) {
  console.log(`\n[server] ${signal} received — shutting down gracefully…`);
  server.close(async () => {
    await prisma.$disconnect();
    console.log('[server] Prisma disconnected. Bye.');
    process.exit(0);
  });
}

process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT',  () => shutdown('SIGINT'));

export default app;
