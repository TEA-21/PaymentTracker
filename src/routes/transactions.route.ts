/**
 * transactions.route.ts
 *
 * Zero-Trust Financial Telemetry System — Transaction Retrieval & Override
 *
 * GET  /api/transactions       — paginated ciphertext retrieval
 * PATCH /api/transactions/:id  — persist AI/manual category override
 *
 * Security model: the server stores and returns raw ciphertext.
 * The PATCH endpoint only accepts a plaintext category string —
 * no financial amounts or merchant data are ever written by this route.
 */

import { Router, Request, Response } from 'express';
import { z } from 'zod';
import prisma from '../lib/prisma.js';

const router = Router();

// ── GET /api/transactions ───────────────────────────────────────

router.get('/', async (req: Request, res: Response) => {
  const page  = Math.max(1, parseInt((req.query.page  as string) ?? '1',  10) || 1);
  const limit = Math.min(200, Math.max(1, parseInt((req.query.limit as string) ?? '50', 10) || 50));
  const skip  = (page - 1) * limit;

  try {
    const [records, total] = await prisma.$transaction([
      prisma.transaction.findMany({
        orderBy: { createdAt: 'desc' },
        skip,
        take: limit,
        select: {
          id:            true,
          createdAt:     true,
          updatedAt:     true,
          isEncrypted:   true,
          encryptedData: true,
          iv:            true,
          authTag:       true,
          amount:        true,
          merchant:      true,
          category:      true,
          notes:         true,
        },
      }),
      prisma.transaction.count(),
    ]);

    return res.status(200).json({
      status: 'ok',
      data: records,
      pagination: { page, limit, total, totalPages: Math.ceil(total / limit) },
    });
  } catch (err) {
    console.error('[transactions] DB read error:', err);
    return res.status(500).json({
      status: 'error',
      code: 'DB_READ_ERROR',
      message: 'Failed to retrieve transactions.',
    });
  }
});

// ── PATCH /api/transactions/:id ─────────────────────────────────

const PatchBody = z.object({
  category: z.string().min(1).max(64),
});

router.patch('/:id', async (req: Request, res: Response) => {
  const { id } = req.params;

  const parsed = PatchBody.safeParse(req.body);
  if (!parsed.success) {
    return res.status(400).json({
      status: 'error',
      code: 'VALIDATION_ERROR',
      issues: parsed.error.issues,
    });
  }

  try {
    const updated = await prisma.transaction.update({
      where: { id },
      data:  { category: parsed.data.category },
      select: { id: true, category: true, updatedAt: true },
    });
    return res.status(200).json({ status: 'ok', data: updated });
  } catch (err: unknown) {
    const isNotFound =
      typeof err === 'object' && err !== null &&
      'code' in err && (err as { code: string }).code === 'P2025';
    if (isNotFound) {
      return res.status(404).json({
        status: 'error',
        code: 'NOT_FOUND',
        message: `Transaction ${id} not found.`,
      });
    }
    console.error('[transactions] PATCH error:', err);
    return res.status(500).json({
      status: 'error',
      code: 'DB_WRITE_ERROR',
      message: 'Failed to update category.',
    });
  }
});

// ── DELETE /api/transactions/bulk ──────────────────────────────
// Post-decryption archival: desktop sends IDs it has successfully
// decrypted and persisted locally. Server purges those ciphertext
// records to minimise the stored attack surface.

const AckBody = z.object({
  ids: z.array(z.string().uuid()).min(1).max(200),
});

router.delete('/bulk', async (req: Request, res: Response) => {
  const parsed = AckBody.safeParse(req.body);
  if (!parsed.success) {
    return res.status(400).json({
      status: 'error',
      code:   'VALIDATION_ERROR',
      issues: parsed.error.issues,
    });
  }

  try {
    const { count } = await prisma.transaction.deleteMany({
      where: { id: { in: parsed.data.ids } },
    });
    return res.status(200).json({ status: 'ok', deleted: count });
  } catch (err) {
    console.error('[transactions] bulk-delete error:', err);
    return res.status(500).json({
      status: 'error',
      code:   'DB_DELETE_ERROR',
      message: 'Failed to purge records.',
    });
  }
});

export default router;
