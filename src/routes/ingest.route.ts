/**
 * POST /api/ingest
 *
 * Zero-Trust Telemetry Ingestion Endpoint
 * ────────────────────────────────────────
 * Receives an AES-256-GCM encrypted payload from the mobile edge
 * client and blindly persists it into the Transaction table.
 *
 * This handler deliberately:
 *   - Performs NO decryption
 *   - Performs NO semantic validation of financial data
 *   - Stores only opaque ciphertext blobs
 *
 * The endpoint is intentionally unauthenticated at the transport
 * layer (authentication / rate-limiting sits at the gateway or
 * reverse-proxy level outside this service).
 *
 * Flow:
 *   1. Parse & validate the request body against TelemetryEnvelopeSchema
 *   2. On schema error → 422 Unprocessable Entity with field details
 *   3. Blind-persist into Transaction (isEncrypted=true by DB default)
 *   4. On DB error → 503 Service Unavailable (never leaks DB internals)
 *   5. On success → 201 Created with the new record's id + timestamps
 */

import { Router, Request, Response } from 'express';
import { ZodError } from 'zod';
import { TelemetryEnvelopeSchema } from '../schemas/telemetry.schema.js';
import prisma from '../lib/prisma.js';

const router = Router();

// ── POST /api/ingest ───────────────────────────────────────────
router.post('/', async (req: Request, res: Response): Promise<void> => {
  // ── Step 1: Validate the incoming envelope ───────────────
  const parseResult = TelemetryEnvelopeSchema.safeParse(req.body);

  if (!parseResult.success) {
    const formatted = (parseResult.error as ZodError).flatten();
    res.status(422).json({
      status: 'error',
      code: 'VALIDATION_FAILED',
      message: 'Request body failed schema validation.',
      errors: formatted.fieldErrors,
    });
    return;
  }

  const { encryptedData, iv, authTag } = parseResult.data;

  // ── Step 2: Blind persist ────────────────────────────────
  // isEncrypted defaults to `true` in the schema; we set it
  // explicitly here for clarity and future-proofing.
  try {
    const record = await prisma.transaction.create({
      data: {
        isEncrypted: true,
        encryptedData,
        iv,
        authTag,
      },
      // Return only the metadata — never echo ciphertext back
      select: {
        id: true,
        createdAt: true,
        isEncrypted: true,
      },
    });

    res.status(201).json({
      status: 'ok',
      message: 'Telemetry envelope persisted.',
      data: record,
    });
  } catch (error) {
    // ── Step 3: Handle DB errors safely ─────────────────────
    // Log the real error server-side but never expose DB
    // internals (table names, column names, SQL) to the client.
    console.error('[ingest] Database write failed:', error);

    res.status(503).json({
      status: 'error',
      code: 'STORAGE_UNAVAILABLE',
      message:
        'The storage backend is temporarily unavailable. ' +
        'Please retry after a short delay.',
    });
  }
});

export default router;
