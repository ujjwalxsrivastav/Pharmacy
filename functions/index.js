'use strict';

/**
 * Klinixy pharmacy — email OTP for pharmacy sign-up.
 *
 * WHY A FUNCTION: the Resend API key is a secret. It can never live in the
 * Flutter app (a web build would ship it to every visitor), so the app asks
 * this callable to send the code, and asks it again to check the code.
 *
 * CONTRACT
 *   * One 6-digit code per email, valid 10 minutes, single use.
 *   * A code can be requested again after 60 seconds, and at most 8 times
 *     per email per rolling 24 hours.
 *   * 5 wrong tries burn the code — the user must request a new one.
 *   * The code is stored only as a salted SHA-256 hash, in
 *     `pharmacyEmailOtps/{sha256(email)}`. No Firestore rule matches that
 *     collection, so no client can read or write it; only this function
 *     (Admin SDK, which bypasses rules) touches it.
 *   * No secret, no code and no full email address is ever logged.
 *
 *   * `markPharmacyEmailVerified` flips `emailVerified` on the new auth user
 *     after the code was checked, so the login gate reads a server-written
 *     flag and not a client one.
 *   * `purgeUnverifiedPharmacies` runs every day and deletes a pharmacy
 *     account that still has `emailVerified: false` 5 days after sign-up.
 *   * `onPharmacyApprovalChange` sends a Resend mail when an admin approves
 *     or rejects a pharmacy. A rejected account is deleted after the mail,
 *     and the admin's `rejectionReason` is in the mail.
 *
 * DEPLOY (this repo, separate codebase so it cannot delete the shared
 * `default` functions that the customer and rider apps deploy):
 *   firebase functions:secrets:set RESEND_API_KEY   # already set for welcome mail
 *   firebase deploy --only functions:pharmacy
 */

const crypto = require('crypto');
const {onCall, HttpsError} = require('firebase-functions/v2/https');
const {onSchedule} = require('firebase-functions/v2/scheduler');
const {onDocumentUpdated} = require('firebase-functions/v2/firestore');
const {defineSecret} = require('firebase-functions/params');
const {logger} = require('firebase-functions');
const admin = require('firebase-admin');

admin.initializeApp();
const db = admin.firestore();

const REGION = 'us-central1';
const RESEND_API_KEY = defineSecret('RESEND_API_KEY');

// Fast2SMS key for the mobile-number OTP. It must never reach the app, so
// only these functions read it:
//   firebase functions:secrets:set FAST2SMS_API_KEY
const FAST2SMS_API_KEY = defineSecret('FAST2SMS_API_KEY');
const FAST2SMS_ENDPOINT = 'https://www.fast2sms.com/dev/bulkV2';

const OTP_COLLECTION = 'pharmacyEmailOtps';
const PHONE_OTP_COLLECTION = 'pharmacyPhoneOtps';
const CODE_TTL_MS = 10 * 60 * 1000;
const RESEND_COOLDOWN_MS = 60 * 1000;
const MAX_ATTEMPTS = 5;
const MAX_SENDS_PER_DAY = 8;

// A pharmacy that is still unverified after this long is deleted.
const VERIFY_GRACE_MS = 5 * 24 * 60 * 60 * 1000;
// How long a checked code lets the app confirm the new auth account.
const MARK_WINDOW_MS = 60 * 60 * 1000;
const MARKED_COLLECTION = 'deletedPharmacyAccounts';

const RESEND_ENDPOINT = 'https://api.resend.com/emails';
const DEFAULT_FROM = 'Klinixy <support@klinixy.com>';
const SUPPORT_EMAIL = 'support@klinixy.com';

/**
 * A valid Indian mobile as its 10 digits, or null. `+91`, `91` and a trunk
 * `0` are accepted and stripped; the number must start with 6, 7, 8 or 9.
 */
function normalizePhone(raw) {
  const digits = String(raw ?? '').replace(/\D/g, '');
  let ten;
  if (digits.length === 10) {
    ten = digits;
  } else if (digits.length === 12 && digits.startsWith('91')) {
    ten = digits.slice(2);
  } else if (digits.length === 11 && digits.startsWith('0')) {
    ten = digits.slice(1);
  } else {
    return null;
  }
  return /^[6-9]\d{9}$/.test(ten) ? ten : null;
}

/** Masks a phone for logs: `98*****210`. */
function maskPhone(phone) {
  return `${phone.slice(0, 2)}*****${phone.slice(-3)}`;
}

function normalizeEmail(raw) {
  const email = String(raw ?? '').trim().toLowerCase();
  if (email.length === 0 || email.length > 254) return null;
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) return null;
  return email;
}

function maskEmail(email) {
  const [name, domain] = email.split('@');
  const head = name.slice(0, 2);
  return `${head}***@${domain ?? ''}`;
}

function docIdFor(email) {
  return crypto.createHash('sha256').update(email).digest('hex');
}

function hashCode(salt, email, code) {
  return crypto
    .createHash('sha256')
    .update(`${salt}|${email}|${code}`)
    .digest('hex');
}

function escapeHtml(value) {
  return String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function buildOtpEmail({code}) {
  const subject = 'Your Klinixy pharmacy verification code';
  const text = [
    'Verify your pharmacy email',
    '',
    `Your Klinixy verification code is: ${code}`,
    '',
    'The code is valid for 10 minutes and works once.',
    'If you did not ask for this code, ignore this email.',
    '',
    `Need help? ${SUPPORT_EMAIL}`,
    '',
    '— Team Klinixy',
  ].join('\n');

  const html = `<!doctype html>
<html>
  <body style="margin:0;padding:24px;background:#f5f7fa;font-family:Arial,Helvetica,sans-serif;color:#1f2937;">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:480px;margin:0 auto;background:#ffffff;border:1px solid #e5e7eb;border-radius:10px;">
      <tr>
        <td style="padding:24px;">
          <div style="font-size:18px;font-weight:700;color:#0f766e;">Klinixy</div>
          <p style="font-size:15px;line-height:1.6;margin:16px 0 0;">Verify your pharmacy email</p>
          <p style="font-size:13px;line-height:1.6;margin:8px 0 0;color:#4b5563;">Enter this code in the app:</p>
          <div style="font-size:30px;font-weight:700;letter-spacing:8px;color:#0f766e;margin:16px 0;padding:12px;background:#f0fdfa;border-radius:8px;text-align:center;">${escapeHtml(code)}</div>
          <p style="font-size:13px;line-height:1.6;margin:8px 0 0;color:#4b5563;">
            The code is valid for 10 minutes and works once.
            If you did not ask for this code, ignore this email.
          </p>
          <p style="font-size:13px;line-height:1.6;margin:16px 0 0;color:#4b5563;">
            Need help? <a href="mailto:${SUPPORT_EMAIL}" style="color:#0f766e;">${SUPPORT_EMAIL}</a>
          </p>
        </td>
      </tr>
    </table>
  </body>
</html>`;

  return {subject, html, text};
}

function buildApprovedEmail({pharmacyName}) {
  const name = String(pharmacyName || 'your pharmacy');
  const subject = 'Your Klinixy pharmacy account is approved';
  const text = [
    `Hello ${name},`,
    '',
    'Good news. An admin approved your Klinixy pharmacy account.',
    'You can now sign in to the Klinixy Pharmacy app and add your stock.',
    '',
    `Need help? ${SUPPORT_EMAIL}`,
    '',
    '— Team Klinixy',
  ].join('\n');

  const html = `<!doctype html>
<html>
  <body style="margin:0;padding:24px;background:#f5f7fa;font-family:Arial,Helvetica,sans-serif;color:#1f2937;">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:480px;margin:0 auto;background:#ffffff;border:1px solid #e5e7eb;border-radius:10px;">
      <tr>
        <td style="padding:24px;">
          <div style="font-size:18px;font-weight:700;color:#0f766e;">Klinixy</div>
          <p style="font-size:15px;line-height:1.6;margin:16px 0 0;">Hello ${escapeHtml(name)},</p>
          <p style="font-size:14px;line-height:1.6;margin:8px 0 0;">
            Good news. An admin approved your Klinixy pharmacy account.
            You can now sign in to the Klinixy Pharmacy app and add your stock.
          </p>
          <p style="font-size:13px;line-height:1.6;margin:16px 0 0;color:#4b5563;">
            Need help? <a href="mailto:${SUPPORT_EMAIL}" style="color:#0f766e;">${SUPPORT_EMAIL}</a>
          </p>
        </td>
      </tr>
    </table>
  </body>
</html>`;

  return {subject, html, text};
}

function buildRejectedEmail({pharmacyName, reason}) {
  const name = String(pharmacyName || 'your pharmacy');
  const why = String(reason || '').trim() || 'The details did not pass our check.';
  const subject = 'Your Klinixy pharmacy account was not approved';
  const text = [
    `Hello ${name},`,
    '',
    'An admin did not approve your Klinixy pharmacy account.',
    `Reason: ${why}`,
    '',
    'The account has been deleted. You can register again with correct details.',
    '',
    `Need help? ${SUPPORT_EMAIL}`,
    '',
    '— Team Klinixy',
  ].join('\n');

  const html = `<!doctype html>
<html>
  <body style="margin:0;padding:24px;background:#f5f7fa;font-family:Arial,Helvetica,sans-serif;color:#1f2937;">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:480px;margin:0 auto;background:#ffffff;border:1px solid #e5e7eb;border-radius:10px;">
      <tr>
        <td style="padding:24px;">
          <div style="font-size:18px;font-weight:700;color:#0f766e;">Klinixy</div>
          <p style="font-size:15px;line-height:1.6;margin:16px 0 0;">Hello ${escapeHtml(name)},</p>
          <p style="font-size:14px;line-height:1.6;margin:8px 0 0;">
            An admin did not approve your Klinixy pharmacy account.
          </p>
          <div style="font-size:13px;line-height:1.6;margin:12px 0;padding:12px;background:#fef2f2;border-radius:8px;color:#7f1d1d;">
            <b>Reason:</b> ${escapeHtml(why)}
          </div>
          <p style="font-size:13px;line-height:1.6;margin:8px 0 0;color:#4b5563;">
            The account has been deleted. You can register again with correct details.
          </p>
          <p style="font-size:13px;line-height:1.6;margin:16px 0 0;color:#4b5563;">
            Need help? <a href="mailto:${SUPPORT_EMAIL}" style="color:#0f766e;">${SUPPORT_EMAIL}</a>
          </p>
        </td>
      </tr>
    </table>
  </body>
</html>`;

  return {subject, html, text};
}

function buildDeletedEmail({pharmacyName, reason}) {
  const name = String(pharmacyName || 'your pharmacy');
  const why = String(reason || '').trim() || 'An admin removed the account.';
  const subject = 'Your Klinixy pharmacy account was deleted';
  const text = [
    `Hello ${name},`,
    '',
    'An admin deleted your Klinixy pharmacy account.',
    `Reason: ${why}`,
    '',
    'Your pharmacy no longer appears in the Klinixy app.',
    'If you think this is a mistake, write to us.',
    '',
    `Need help? ${SUPPORT_EMAIL}`,
    '',
    '— Team Klinixy',
  ].join('\n');

  const html = `<!doctype html>
<html>
  <body style="margin:0;padding:24px;background:#f5f7fa;font-family:Arial,Helvetica,sans-serif;color:#1f2937;">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:480px;margin:0 auto;background:#ffffff;border:1px solid #e5e7eb;border-radius:10px;">
      <tr>
        <td style="padding:24px;">
          <div style="font-size:18px;font-weight:700;color:#0f766e;">Klinixy</div>
          <p style="font-size:15px;line-height:1.6;margin:16px 0 0;">Hello ${escapeHtml(name)},</p>
          <p style="font-size:14px;line-height:1.6;margin:8px 0 0;">
            An admin deleted your Klinixy pharmacy account.
          </p>
          <div style="font-size:13px;line-height:1.6;margin:12px 0;padding:12px;background:#fef2f2;border-radius:8px;color:#7f1d1d;">
            <b>Reason:</b> ${escapeHtml(why)}
          </div>
          <p style="font-size:13px;line-height:1.6;margin:8px 0 0;color:#4b5563;">
            Your pharmacy no longer appears in the Klinixy app.
            If you think this is a mistake, write to us.
          </p>
          <p style="font-size:13px;line-height:1.6;margin:16px 0 0;color:#4b5563;">
            Need help? <a href="mailto:${SUPPORT_EMAIL}" style="color:#0f766e;">${SUPPORT_EMAIL}</a>
          </p>
        </td>
      </tr>
    </table>
  </body>
</html>`;

  return {subject, html, text};
}

async function sendResendEmail({apiKey, to, code, subject, html, text}) {
  if (code) {
    ({subject, html, text} = buildOtpEmail({code}));
  }
  let response;
  let body = {};
  try {
    response = await fetch(RESEND_ENDPOINT, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        from: process.env.PHARMACY_EMAIL_FROM || DEFAULT_FROM,
        to: [to],
        subject,
        html,
        text,
      }),
    });
    body = await response.json().catch(() => ({}));
  } catch (_) {
    return {sent: false, error: 'network error'};
  }
  if (!response.ok) {
    return {sent: false, error: String(body?.message ?? `HTTP ${response.status}`).slice(0, 200)};
  }
  return {sent: true};
}

exports.sendPharmacyEmailOtp = onCall(
  {region: REGION, secrets: [RESEND_API_KEY], timeoutSeconds: 30},
  async request => {
    const email = normalizeEmail(request.data?.email);
    if (!email) {
      throw new HttpsError('invalid-argument', 'Enter a valid email address.');
    }

    const ref = db.collection(OTP_COLLECTION).doc(docIdFor(email));
    const snap = await ref.get();
    const data = snap.exists ? snap.data() ?? {} : {};
    const now = Date.now();

    const lastSentMs = data.lastSentAt?.toMillis?.() ?? 0;
    if (now - lastSentMs < RESEND_COOLDOWN_MS) {
      throw new HttpsError(
        'resource-exhausted',
        'Wait a minute before requesting a new code.',
      );
    }

    const windowStartMs = data.sendWindowStart?.toMillis?.() ?? 0;
    let sendCount = Number(data.sendCount ?? 0);
    if (now - windowStartMs > 24 * 60 * 60 * 1000) sendCount = 0;
    if (sendCount >= MAX_SENDS_PER_DAY) {
      throw new HttpsError(
        'resource-exhausted',
        'Too many codes requested for this email today. Try again tomorrow.',
      );
    }

    const code = String(crypto.randomInt(0, 1000000)).padStart(6, '0');
    const salt = crypto.randomBytes(16).toString('hex');

    const result = await sendResendEmail({
      apiKey: RESEND_API_KEY.value(),
      to: email,
      code,
    });
    if (!result.sent) {
      logger.error(`[pharmacy-otp] send failed for ${maskEmail(email)}: ${result.error}`);
      throw new HttpsError('internal', 'Could not send the email. Try again.');
    }

    await ref.set(
      {
        email,
        codeHash: hashCode(salt, email, code),
        salt,
        attempts: 0,
        expiresAt: admin.firestore.Timestamp.fromMillis(now + CODE_TTL_MS),
        lastSentAt: admin.firestore.Timestamp.fromMillis(now),
        sendWindowStart:
          sendCount === 0
            ? admin.firestore.Timestamp.fromMillis(now)
            : data.sendWindowStart ?? admin.firestore.Timestamp.fromMillis(now),
        sendCount: sendCount + 1,
        verifiedAt: admin.firestore.FieldValue.delete(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      {merge: true},
    );

    logger.info(`[pharmacy-otp] code sent to ${maskEmail(email)}`);
    return {ok: true, expiresInSeconds: Math.round(CODE_TTL_MS / 1000)};
  },
);

exports.verifyPharmacyEmailOtp = onCall(
  {region: REGION, timeoutSeconds: 30},
  async request => {
    const email = normalizeEmail(request.data?.email);
    const code = String(request.data?.code ?? '').trim();

    if (!email) {
      throw new HttpsError('invalid-argument', 'Enter a valid email address.');
    }
    if (!/^\d{6}$/.test(code)) {
      throw new HttpsError('invalid-argument', 'Enter the 6-digit code.');
    }

    const ref = db.collection(OTP_COLLECTION).doc(docIdFor(email));
    const snap = await ref.get();
    if (!snap.exists) {
      throw new HttpsError('failed-precondition', 'Request a new code.');
    }

    const data = snap.data() ?? {};
    if (!data.codeHash) {
      throw new HttpsError('failed-precondition', 'Request a new code.');
    }

    const expiresMs = data.expiresAt?.toMillis?.() ?? 0;
    if (Date.now() > expiresMs) {
      throw new HttpsError(
        'failed-precondition',
        'This code expired. Request a new one.',
      );
    }

    const attempts = Number(data.attempts ?? 0);
    if (attempts >= MAX_ATTEMPTS) {
      throw new HttpsError(
        'resource-exhausted',
        'Too many wrong tries. Request a new code.',
      );
    }

    const expected = String(data.codeHash);
    const actual = hashCode(String(data.salt ?? ''), email, code);
    const matches =
      expected.length === actual.length &&
      crypto.timingSafeEqual(
        Buffer.from(expected, 'hex'),
        Buffer.from(actual, 'hex'),
      );

    if (!matches) {
      await ref.set(
        {
          attempts: attempts + 1,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        {merge: true},
      );
      throw new HttpsError('invalid-argument', 'Incorrect code.');
    }

    await ref.set(
      {
        verifiedAt: admin.firestore.FieldValue.serverTimestamp(),
        codeHash: admin.firestore.FieldValue.delete(),
        salt: admin.firestore.FieldValue.delete(),
        attempts: 0,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      {merge: true},
    );

    logger.info(`[pharmacy-otp] verified ${maskEmail(email)}`);
    return {ok: true, verified: true, email};
  },
);

/**
 * Sends a 6-digit code by SMS (Fast2SMS) to the mobile number typed on the
 * sign-up form. No auth: the account does not exist yet.
 *
 * Same limits as the email code: valid 10 minutes, one code per number,
 * 60s between sends, 8 sends per number per day, 5 wrong tries burn it.
 * Only a salted hash is stored in `pharmacyPhoneOtps/{sha256(phone)}`,
 * a collection no Firestore rule matches.
 */
async function deliverPhoneOtp({apiKey, phone, code}) {
  let response;
  try {
    response = await fetch(FAST2SMS_ENDPOINT, {
      method: 'POST',
      headers: {
        authorization: apiKey,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        route: 'otp',
        variables_values: code,
        numbers: phone,
        flash: 0,
      }),
      signal: AbortSignal.timeout(8000),
    });
  } catch (_) {
    return {sent: false, error: 'network error'};
  }
  const body = await response.json().catch(() => ({}));
  if (!response.ok || body?.return !== true) {
    return {sent: false, error: `HTTP ${response.status}`};
  }
  return {sent: true};
}

exports.sendPharmacyPhoneOtp = onCall(
  {region: REGION, secrets: [FAST2SMS_API_KEY], timeoutSeconds: 30},
  async request => {
    const phone = normalizePhone(request.data?.phone);
    if (!phone) {
      throw new HttpsError(
        'invalid-argument',
        'Enter a valid 10-digit Indian mobile number.',
      );
    }

    const apiKey = String(FAST2SMS_API_KEY.value() ?? '').trim();
    if (apiKey.length === 0) {
      throw new HttpsError(
        'failed-precondition',
        'SMS verification is not set up on the server yet.',
      );
    }

    const ref = db.collection(PHONE_OTP_COLLECTION).doc(docIdFor(phone));
    const snap = await ref.get();
    const data = snap.exists ? snap.data() ?? {} : {};
    const now = Date.now();

    const lastSentMs = data.lastSentAt?.toMillis?.() ?? 0;
    if (now - lastSentMs < RESEND_COOLDOWN_MS) {
      throw new HttpsError(
        'resource-exhausted',
        'Wait a minute before requesting a new code.',
      );
    }

    const windowStartMs = data.sendWindowStart?.toMillis?.() ?? 0;
    let sendCount = Number(data.sendCount ?? 0);
    if (now - windowStartMs > 24 * 60 * 60 * 1000) sendCount = 0;
    if (sendCount >= MAX_SENDS_PER_DAY) {
      throw new HttpsError(
        'resource-exhausted',
        'Too many codes requested for this number today. Try again tomorrow.',
      );
    }

    const code = String(crypto.randomInt(0, 1000000)).padStart(6, '0');
    const salt = crypto.randomBytes(16).toString('hex');

    const result = await deliverPhoneOtp({apiKey, phone, code});
    if (!result.sent) {
      logger.error(
        `[pharmacy-phone-otp] send failed for ${maskPhone(phone)}: ${result.error}`,
      );
      throw new HttpsError('internal', 'Could not send the SMS. Try again.');
    }

    await ref.set(
      {
        phone,
        codeHash: hashCode(salt, phone, code),
        salt,
        attempts: 0,
        expiresAt: admin.firestore.Timestamp.fromMillis(now + CODE_TTL_MS),
        lastSentAt: admin.firestore.Timestamp.fromMillis(now),
        sendWindowStart:
          sendCount === 0
            ? admin.firestore.Timestamp.fromMillis(now)
            : data.sendWindowStart ?? admin.firestore.Timestamp.fromMillis(now),
        sendCount: sendCount + 1,
        verifiedAt: admin.firestore.FieldValue.delete(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      {merge: true},
    );

    logger.info(`[pharmacy-phone-otp] code sent to ${maskPhone(phone)}`);
    return {ok: true, phone, expiresInSeconds: Math.round(CODE_TTL_MS / 1000)};
  },
);

exports.verifyPharmacyPhoneOtp = onCall(
  {region: REGION, timeoutSeconds: 30},
  async request => {
    const phone = normalizePhone(request.data?.phone);
    const code = String(request.data?.code ?? '').trim();

    if (!phone) {
      throw new HttpsError(
        'invalid-argument',
        'Enter a valid 10-digit Indian mobile number.',
      );
    }
    if (!/^\d{6}$/.test(code)) {
      throw new HttpsError('invalid-argument', 'Enter the 6-digit code.');
    }

    const ref = db.collection(PHONE_OTP_COLLECTION).doc(docIdFor(phone));
    const snap = await ref.get();
    if (!snap.exists) {
      throw new HttpsError('failed-precondition', 'Request a new code.');
    }

    const data = snap.data() ?? {};
    if (!data.codeHash) {
      throw new HttpsError('failed-precondition', 'Request a new code.');
    }

    const expiresMs = data.expiresAt?.toMillis?.() ?? 0;
    if (Date.now() > expiresMs) {
      throw new HttpsError(
        'failed-precondition',
        'This code expired. Request a new one.',
      );
    }

    const attempts = Number(data.attempts ?? 0);
    if (attempts >= MAX_ATTEMPTS) {
      throw new HttpsError(
        'resource-exhausted',
        'Too many wrong tries. Request a new code.',
      );
    }

    const expected = String(data.codeHash);
    const actual = hashCode(String(data.salt ?? ''), phone, code);
    const matches =
      expected.length === actual.length &&
      crypto.timingSafeEqual(
        Buffer.from(expected, 'hex'),
        Buffer.from(actual, 'hex'),
      );

    if (!matches) {
      await ref.set(
        {
          attempts: attempts + 1,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        {merge: true},
      );
      throw new HttpsError('invalid-argument', 'Incorrect code.');
    }

    await ref.set(
      {
        verifiedAt: admin.firestore.FieldValue.serverTimestamp(),
        codeHash: admin.firestore.FieldValue.delete(),
        salt: admin.firestore.FieldValue.delete(),
        attempts: 0,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      {merge: true},
    );

    logger.info(`[pharmacy-phone-otp] verified ${maskPhone(phone)}`);
    return {ok: true, verified: true, phone};
  },
);

/**
 * Called right after sign-up. The caller is the new pharmacy account and
 * must send the number it verified. The call succeeds only when that number
 * checked a code in the last hour, so a client cannot mark itself verified.
 * Writes `phoneVerified` on `users/{uid}` and on the pharmacy record.
 */
exports.markPharmacyPhoneVerified = onCall(
  {region: REGION, timeoutSeconds: 30},
  async request => {
    const uid = String(request.auth?.uid ?? '');
    if (uid.length === 0) {
      throw new HttpsError('unauthenticated', 'Sign in first.');
    }
    const phone = normalizePhone(request.data?.phone);
    if (!phone) {
      throw new HttpsError(
        'invalid-argument',
        'Enter a valid 10-digit Indian mobile number.',
      );
    }

    const otpSnap = await db
      .collection(PHONE_OTP_COLLECTION)
      .doc(docIdFor(phone))
      .get();
    const verifiedMs = otpSnap.exists
      ? (otpSnap.get('verifiedAt')?.toMillis?.() ?? 0)
      : 0;
    if (Date.now() - verifiedMs > MARK_WINDOW_MS) {
      throw new HttpsError(
        'failed-precondition',
        'Verify the code again, then sign up.',
      );
    }

    const now = admin.firestore.Timestamp.now();
    await db.collection('users').doc(uid).set(
      {
        phone,
        phoneVerified: true,
        verifiedPhone: phone,
        phoneVerifiedAt: now,
        updatedAt: now,
      },
      {merge: true},
    );

    try {
      const userSnap = await db.collection('users').doc(uid).get();
      const pharmacyId = String(userSnap.get('pharmacyId') ?? '').trim();
      if (pharmacyId.length > 0) {
        await db.collection('pharmacies').doc(pharmacyId).set(
          {phone, phoneVerified: true, phoneVerifiedAt: now, updatedAt: now},
          {merge: true},
        );
      }
    } catch (error) {
      logger.warn(
        `[pharmacy-phone-verify] pharmacy doc flag failed for ${uid}: ${error?.message ?? error}`,
      );
    }

    logger.info(`[pharmacy-phone-verify] ${uid} marked verified`);
    return {ok: true, verified: true, phone};
  },
);

/**
 * Called by the app right after sign-up. The caller is the new pharmacy
 * account. The call succeeds only when that email checked a code in the last
 * hour, so a client cannot mark itself verified on its own.
 */
exports.markPharmacyEmailVerified = onCall(
  {region: REGION, timeoutSeconds: 30},
  async request => {
    const uid = String(request.auth?.uid ?? '');
    let email = normalizeEmail(request.auth?.token?.email);
    if (uid.length === 0) {
      throw new HttpsError('unauthenticated', 'Sign in first.');
    }
    if (!email) {
      try {
        const user = await admin.auth().getUser(uid);
        email = normalizeEmail(user.email);
      } catch (_) {
        email = null;
      }
    }
    if (!email) {
      throw new HttpsError('failed-precondition', 'This account has no email address.');
    }

    const otpSnap = await db.collection(OTP_COLLECTION).doc(docIdFor(email)).get();
    const verifiedMs = otpSnap.exists
      ? (otpSnap.get('verifiedAt')?.toMillis?.() ?? 0)
      : 0;
    if (Date.now() - verifiedMs > MARK_WINDOW_MS) {
      throw new HttpsError(
        'failed-precondition',
        'Verify the code again, then sign up.',
      );
    }

    await admin.auth().updateUser(uid, {emailVerified: true});

    const now = admin.firestore.Timestamp.now();
    await db.collection('users').doc(uid).set(
      {
        emailVerified: true,
        emailVerifiedAt: now,
        emailVerificationDeadline: admin.firestore.FieldValue.delete(),
        updatedAt: now,
      },
      {merge: true},
    );

    // Mirror the flag on the pharmacy record when we can find it.
    try {
      const userSnap = await db.collection('users').doc(uid).get();
      const pharmacyId = String(userSnap.get('pharmacyId') ?? '').trim();
      if (pharmacyId.length > 0) {
        await db.collection('pharmacies').doc(pharmacyId).set(
          {emailVerified: true, emailVerifiedAt: now, updatedAt: now},
          {merge: true},
        );
      }
    } catch (error) {
      logger.warn(`[pharmacy-verify] pharmacy doc flag failed for ${uid}: ${error?.message ?? error}`);
    }

    logger.info(`[pharmacy-verify] ${uid} marked verified`);
    return {ok: true, verified: true};
  },
);

/**
 * Deletes a pharmacy account that never verified its email within 5 days.
 * Runs once a day. Only accounts created by the new sign-up flow carry
 * `emailVerified: false`, so older accounts are left alone.
 */
exports.purgeUnverifiedPharmacies = onSchedule(
  {schedule: 'every day 03:00', timeZone: 'Asia/Kolkata', region: REGION, timeoutSeconds: 540},
  async () => {
    const now = Date.now();
    let removed = 0;
    let pageToken;

    do {
      const page = await admin.auth().listUsers(1000, pageToken);
      pageToken = page.pageToken;

      for (const user of page.users) {
        if (user.emailVerified) continue;

        const createdMs = Date.parse(user.metadata?.creationTime ?? '');
        if (!Number.isFinite(createdMs)) continue;
        if (now - createdMs < VERIFY_GRACE_MS) continue;

        const userRef = db.collection('users').doc(user.uid);
        const userSnap = await userRef.get();
        if (!userSnap.exists) continue;

        const data = userSnap.data() ?? {};
        if (data.emailVerified !== false) continue;
        if (String(data.role ?? '').toLowerCase() !== 'pharmacy') continue;

        try {
          await deletePharmacyAccount({
            uid: user.uid,
            data,
            reason: 'email not verified within 5 days',
          });
          removed += 1;
          logger.info(`[pharmacy-purge] deleted unverified account ${user.uid}`);
        } catch (error) {
          logger.error(`[pharmacy-purge] failed for ${user.uid}: ${error?.message ?? error}`);
        }
      }
    } while (pageToken);

    logger.info(`[pharmacy-purge] removed ${removed} unverified account(s)`);
    return {ok: true, removed};
  },
);

async function deletePharmacyAccount({uid, data, reason}) {
  const pharmacyId = String(data.pharmacyId ?? '').trim();
  const now = admin.firestore.Timestamp.now();

  const batch = db.batch();
  batch.delete(db.collection('users').doc(uid));
  batch.delete(db.collection('pharmacyIndex').doc(uid));

  if (pharmacyId.length > 0) {
    batch.delete(db.collection('pharmacyIndex').doc(pharmacyId));
    batch.delete(db.collection('pharmacies').doc(pharmacyId));
  }

  for (const field of ['ownerUid', 'uid']) {
    const snap = await db.collection('pharmacies').where(field, '==', uid).limit(50).get();
    for (const doc of snap.docs) {
      batch.delete(doc.ref);
      batch.delete(db.collection('pharmacyIndex').doc(doc.id));
    }
  }

  // Mirrors under cities/{city}/areas/{area}/pharmacies and areas/{area}/pharmacies.
  try {
    const mirrors = await db
      .collectionGroup('pharmacies')
      .where('ownerUid', '==', uid)
      .limit(50)
      .get();
    for (const doc of mirrors.docs) batch.delete(doc.ref);
  } catch (error) {
    logger.warn(`[pharmacy-purge] mirror lookup skipped for ${uid}: ${error?.message ?? error}`);
  }

  // Keep a small audit row: no email address, no password, no personal data.
  if (uid.length > 0) {
    batch.set(db.collection(MARKED_COLLECTION).doc(uid), {
      uid,
      pharmacyId,
      reason: String(reason || 'deleted'),
      deletedAt: now,
    });
  }

  await batch.commit();
  if (uid.length > 0) {
    try {
      await admin.auth().deleteUser(uid);
    } catch (error) {
      if (error?.code !== 'auth/user-not-found') throw error;
    }
  }
}

// ─── Admin decision on a pharmacy ───
// The admin console sets `approved: true` to keep the account,
// `approvalStatus: 'rejected'` plus `rejectionReason` to refuse a new one, or
// `deletionRequested: true` plus `deletionReason` to remove an existing one.
// This trigger sends the mail in every case, and deletes the account after
// the mail is on its way.
exports.onPharmacyApprovalChange = onDocumentUpdated(
  {
    document: 'pharmacies/{pharmacyId}',
    region: REGION,
    secrets: [RESEND_API_KEY],
    timeoutSeconds: 60,
  },
  async event => {
    const before = event.data?.before?.data() ?? {};
    const after = event.data?.after?.data() ?? {};

    const approved = after.approved === true && before.approved !== true;
    const rejected =
      after.approvalStatus === 'rejected' &&
      before.approvalStatus !== 'rejected';
    const removed =
      after.deletionRequested === true &&
      before.deletionRequested !== true;
    if (!approved && !rejected && !removed) return;

    const to = normalizeEmail(after.email ?? before.email);
    if (!to) {
      logger.warn(`[pharmacy-approval] ${event.params.pharmacyId} has no email`);
      return;
    }

    const pharmacyName = String(
      after.pharmacyName ?? after.name ?? event.params.pharmacyId,
    );
    // The app reads the approval flag from `users/{uid}`, so find the owner
    // before we send the mail.
    let uid = String(after.ownerUid ?? after.uid ?? '').trim();
    if (uid.length === 0) {
      try {
        const owner = await db
          .collection('users')
          .where('pharmacyId', '==', event.params.pharmacyId)
          .limit(1)
          .get();
        uid = owner.docs[0]?.id ?? '';
      } catch (_) {
        uid = '';
      }
    }

    const mail = approved
      ? buildApprovedEmail({pharmacyName})
      : removed
        ? buildDeletedEmail({pharmacyName, reason: after.deletionReason})
        : buildRejectedEmail({pharmacyName, reason: after.rejectionReason});

    const result = await sendResendEmail({
      apiKey: RESEND_API_KEY.value(),
      to,
      ...mail,
    });
    if (!result.sent) {
      logger.error(
        `[pharmacy-approval] mail failed for ${maskEmail(to)}: ${result.error}`,
      );
    }

    if (approved) {
      // Let the app open for this account. A mail failure must not lock an
      // approved pharmacy out.
      if (uid.length > 0) {
        await db.collection('users').doc(uid).set(
          {
            approved: true,
            approvalStatus: 'approved',
            approvedAt: admin.firestore.Timestamp.now(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          {merge: true},
        );
      }
      logger.info(`[pharmacy-approval] ${event.params.pharmacyId} approved`);
      return;
    }

    if (!result.sent) {
      // Do not delete an account whose owner never got the reason.
      await event.data.after.ref.set(
        {
          approvalMailFailed: true,
          deletionMailFailed: removed,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        {merge: true},
      );
      return;
    }

    await deletePharmacyAccount({
      uid,
      data: {...after, pharmacyId: event.params.pharmacyId},
      reason: removed ? 'deleted by admin' : 'rejected by admin',
    });
    logger.info(
      `[pharmacy-approval] ${event.params.pharmacyId} ${removed ? 'deleted' : 'rejected'} and removed`,
    );
  },
);
