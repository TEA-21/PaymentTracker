/**
 * TelemetryEnvelope — Zod Validation Schema
 *
 * Describes the shape of an encrypted payload arriving from the
 * mobile edge client.  All three fields are required; the backend
 * never inspects their semantic content — it only validates that
 * structurally valid base64 strings are present before persisting.
 *
 * AES-256-GCM reference sizes (raw bytes → base64 characters):
 *   encryptedData : variable length ciphertext
 *   iv            : 12 bytes  → 16 base64 chars
 *   authTag       : 16 bytes  → 24 base64 chars
 *
 * We validate approximate base64 format and minimum length to
 * reject obviously malformed payloads early without attempting
 * any decryption (zero-trust: we CAN'T decrypt anyway).
 */

import { z } from 'zod';

// ── Reusable base64 refinement ─────────────────────────────────
// Accepts standard base64 and URL-safe base64 (RFC 4648 §5).
// Note: Zod v4 uses `{ error: '...' }` (not `required_error`).
const base64String = (label: string, minLen = 4) =>
  z
    .string({ error: `${label} is required` })
    .min(minLen, `${label} is too short to be a valid base64 value`)
    .regex(
      /^[A-Za-z0-9+/\-_]+=*$/,
      `${label} must be a valid base64 or base64url string`,
    );

// ── TelemetryEnvelope ──────────────────────────────────────────
export const TelemetryEnvelopeSchema = z.object({
  /**
   * AES-256-GCM ciphertext — base64-encoded.
   * The full encrypted transaction object lives here.
   */
  encryptedData: base64String('encryptedData'),

  /**
   * Initialisation Vector — base64-encoded, 12-byte nonce.
   * Expected base64 length: 16 characters.
   */
  iv: base64String('iv', 16),

  /**
   * GCM Authentication Tag — base64-encoded, 16-byte tag.
   * Expected base64 length: 24 characters.
   */
  authTag: base64String('authTag', 24),
});

// ── Inferred TypeScript type ───────────────────────────────────
export type TelemetryEnvelope = z.infer<typeof TelemetryEnvelopeSchema>;
