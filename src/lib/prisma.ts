/**
 * Prisma Client Singleton — Prisma v7 + SQLite via better-sqlite3
 *
 * Zero-Trust Financial Telemetry System
 *
 * Prisma v7 Architecture Note
 * ────────────────────────────
 * Prisma v7 ships with a "client" engine that requires an explicit
 * database adapter rather than the legacy binary engine.  For SQLite
 * we use `@prisma/adapter-better-sqlite3` which wraps the well-tested
 * `better-sqlite3` native module.
 *
 * Why a singleton?
 * ────────────────
 * `better-sqlite3` opens a synchronous connection to the SQLite file;
 * creating multiple instances in the same process causes file-lock
 * contention and "database is locked" errors.  We cache one instance
 * on `globalThis` to survive hot-module-reloads in development
 * (tsx --watch) while keeping production code clean.
 *
 * Usage:
 *   import prisma from '@/lib/prisma';
 *   const records = await prisma.transaction.findMany();
 */

import Database from 'better-sqlite3';
import { PrismaClient } from '@prisma/client';
import { PrismaBetterSqlite3 } from '@prisma/adapter-better-sqlite3';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

// ── Resolve the database file path ────────────────────────────
// Honour the DATABASE_URL env var if set; fall back to ./dev.db
// relative to the project root (two directories above this file).
const __dirname = path.dirname(fileURLToPath(import.meta.url));

function resolveDbPath(): string {
  const envUrl = process.env.DATABASE_URL ?? '';
  // Strip the "file:" prefix if present (e.g. "file:./dev.db")
  const raw = envUrl.startsWith('file:') ? envUrl.slice(5) : envUrl;
  if (raw) return path.resolve(raw);
  // Default: <project-root>/dev.db
  return path.resolve(__dirname, '../../dev.db');
}

// ── Type augmentation so TypeScript knows about our cache key ──
declare global {
  // eslint-disable-next-line no-var
  var __prisma: PrismaClient | undefined;
}

// ── Singleton factory ──────────────────────────────────────────
function createPrismaClient(): PrismaClient {
  const dbPath = resolveDbPath();
  // The adapter accepts either a config object { url } or a Database instance.
  // We pass the resolved file path directly as { url } per the v7 adapter API.
  const adapter = new PrismaBetterSqlite3({ url: dbPath });

  return new PrismaClient({
    adapter,
    log:
      process.env.NODE_ENV === 'development'
        ? ['query', 'info', 'warn', 'error']
        : ['warn', 'error'],
  });
}

const prisma: PrismaClient =
  globalThis.__prisma ?? createPrismaClient();

// Cache the instance in development only (hot-reload guard)
if (process.env.NODE_ENV !== 'production') {
  globalThis.__prisma = prisma;
}

export default prisma;
