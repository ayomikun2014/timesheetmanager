/**
 * Turns an in-app notification into a web push.
 *
 * The client can only *receive* push; sending requires the FCM Admin SDK with
 * server credentials, which is why this has to live in a Cloud Function. The
 * app writes a notification document and this fans it out to every browser
 * registered for that recipient — which is what makes an alert arrive when
 * nobody has the site open.
 */

const { onDocumentCreated } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineSecret, defineString } = require('firebase-functions/params');
const { logger } = require('firebase-functions');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');

initializeApp();

const db = getFirestore();

/** Mirrors AppNotificationModel.adminAudience in the Dart code. */
const ADMIN_AUDIENCE = 'all_admins';

/** Namespace root, mirroring FirestoreService._appDoc. */
const APP_DOC = db.collection('timesheet_manager').doc('app');

/**
 * Resend credentials.
 *
 * The key is a secret, so it lives in Secret Manager and is only ever
 * materialised inside this function's runtime — never in the Flutter bundle,
 * which is where the previous implementation had it and where anyone could
 * read it out of main.dart.js.
 */
const RESEND_API_KEY = defineSecret('RESEND_API_KEY');

/**
 * The verified sender, e.g. `Onboarding <onboarding@yourdomain.com>`. Not a
 * secret — set it in functions/.env. Resend rejects anything that is not a
 * domain you have verified, apart from its own sandbox address.
 */
const RESEND_FROM = defineString('RESEND_FROM', {
  default: 'Onboarding <onboarding@resend.dev>',
});

/**
 * FCM rejects these when a browser has cleared its site data or the
 * registration has expired. The row is dead — delete it rather than retrying
 * it on every future notification.
 */
const DEAD_TOKEN_CODES = new Set([
  'messaging/invalid-registration-token',
  'messaging/registration-token-not-registered',
  'messaging/invalid-argument',
]);

exports.pushOnNotificationCreated = onDocumentCreated(
  {
    document: 'timesheet_manager/app/notifications/{notificationId}',
    region: 'us-central1',
  },
  async (event) => {
    const snapshot = event.data;
    if (!snapshot) return;

    const notification = snapshot.data() || {};
    const recipientId = notification.recipientId || ADMIN_AUDIENCE;
    const title = notification.title || 'Time Sheet Manager';
    const message = notification.message || '';

    const tokensSnapshot = await APP_DOC.collection('device_tokens')
      .where('recipientId', '==', recipientId)
      .get();

    const tokens = tokensSnapshot.docs
      .map((doc) => doc.get('token') || doc.id)
      .filter((token) => typeof token === 'string' && token.length > 0);

    if (tokens.length === 0) {
      logger.info(`No registered devices for ${recipientId}; nothing to push.`);
      return;
    }

    // Data-only on purpose. A `notification` block would be auto-displayed by
    // the browser *and* delivered to onBackgroundMessage in the service
    // worker, showing the same alert twice.
    const response = await getMessaging().sendEachForMulticast({
      tokens,
      data: {
        notificationId: event.params.notificationId,
        title,
        message,
        type: notification.type || 'general',
        referenceId: notification.referenceId || '',
        url: '/',
      },
      webpush: {
        headers: {
          Urgency: 'high',
          // Hold undelivered pushes for a day; past that the news is stale and
          // the in-app bell will have covered it anyway.
          TTL: '86400',
        },
      },
    });

    logger.info(
      `Pushed "${title}" to ${recipientId}: ` +
        `${response.successCount} delivered, ${response.failureCount} failed.`,
    );

    if (response.failureCount === 0) return;

    // Prune tokens that will never work again, so the list does not grow into
    // a pile of failures on every send.
    const deletions = [];
    response.responses.forEach((result, index) => {
      if (result.success) return;

      const code = result.error && result.error.code;
      logger.warn(`Push failed for token ${index}: ${code}`);

      if (DEAD_TOKEN_CODES.has(code)) {
        deletions.push(
          APP_DOC.collection('device_tokens').doc(tokens[index]).delete(),
        );
      }
    });

    await Promise.allSettled(deletions);
  },
);

/**
 * Working-schedule reminders — 5 minutes before a shift starts/ends, and at
 * the exact moment it starts/ends.
 *
 * This has to run server-side rather than in the Flutter app: a worker's
 * phone or an admin's laptop is not reliably open at the moment a shift
 * starts, so nothing client-side can be trusted to fire on time. Every shift
 * is dateless — just a daily (startMinute, endMinute) pair, wall-clock in the
 * company's own `scheduleTimeZone` (see CompanyProfileModel.scheduleTimeZone)
 * — so "when does this actually happen in UTC, today" has to be computed
 * fresh on every tick rather than read off a stored timestamp.
 */

const SCHEDULES_REF = APP_DOC.collection('schedules');
const NOTIFICATIONS_REF = APP_DOC.collection('notifications');
const COMPANY_PROFILE_DOC = APP_DOC.collection('admin').doc('company_profile');

const DEFAULT_SCHEDULE_TIME_ZONE = 'Africa/Lagos';
const REMINDER_LEAD_MINUTES = 5;

/** Title-cases a normalized username — mirrors NameUtils.display in Dart. */
function displayName(username) {
  const normalized = (username || '').trim().toLowerCase();
  if (!normalized) return '';
  return normalized
    .split(' ')
    .map((w) => (w ? w[0].toUpperCase() + w.slice(1) : w))
    .join(' ');
}

/**
 * How far [timeZone]'s wall clock reads ahead of UTC at [utcMillisGuess], in
 * minutes. Read via Intl rather than a bundled tz database — every runtime
 * Cloud Functions ships (Node 18+) carries full ICU, so this needs no extra
 * npm dependency.
 */
function offsetMinutesAt(utcMillisGuess, timeZone) {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone,
    hourCycle: 'h23',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  }).formatToParts(new Date(utcMillisGuess));

  const map = {};
  for (const p of parts) map[p.type] = p.value;
  const hour = map.hour === '24' ? 0 : Number(map.hour);
  const asUtc = Date.UTC(
    Number(map.year),
    Number(map.month) - 1,
    Number(map.day),
    hour,
    Number(map.minute),
    Number(map.second),
  );
  return Math.round((asUtc - utcMillisGuess) / 60000);
}

/** [year, month, day] of [date] as read on a wall clock in [timeZone]. */
function zonedDateParts(date, timeZone) {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(date);
  const map = {};
  for (const p of parts) map[p.type] = p.value;
  return {
    year: Number(map.year),
    month: Number(map.month),
    day: Number(map.day),
  };
}

/**
 * The UTC instant a civil wall-clock time in [timeZone] represents. Two
 * passes converge even across a DST transition (irrelevant for Lagos, which
 * has none, but this stays correct for whatever zone the admin picks).
 */
function zonedWallTimeToUtcMillis(year, month, day, minuteOfDay, timeZone) {
  const hour = Math.floor(minuteOfDay / 60) % 24;
  const minute = minuteOfDay % 60;
  let guess = Date.UTC(year, month - 1, day, hour, minute, 0);
  for (let i = 0; i < 2; i++) {
    const offset = offsetMinutesAt(guess, timeZone);
    guess = Date.UTC(year, month - 1, day, hour, minute, 0) - offset * 60000;
  }
  return guess;
}

/**
 * This shift's start/end as UTC millis, for the occurrence closest to `now`
 * — checking yesterday/today/tomorrow (in `timeZone`) so an overnight shift
 * that started yesterday evening is still found after midnight.
 */
function occurrenceNear(shift, nowMillis, timeZone) {
  const startMinute = shift.startMinute;
  const endMinute = shift.endMinute;
  const crossesMidnight = endMinute <= startMinute;

  let best = null;
  for (const dayOffset of [0, -1, 1]) {
    const probe = new Date(nowMillis + dayOffset * 86400000);
    const { year, month, day } = zonedDateParts(probe, timeZone);

    const startMillis = zonedWallTimeToUtcMillis(
      year,
      month,
      day,
      startMinute,
      timeZone,
    );
    let endMillis = zonedWallTimeToUtcMillis(
      year,
      month,
      day,
      endMinute,
      timeZone,
    );
    if (crossesMidnight) endMillis += 86400000;

    if (nowMillis >= startMillis && nowMillis < endMillis) {
      return { startMillis, endMillis };
    }
    if (!best || Math.abs(startMillis - nowMillis) < Math.abs(best.startMillis - nowMillis)) {
      best = { startMillis, endMillis };
    }
  }
  return best;
}

/** Writes a notification once per (shift, kind, minute) — a retried tick
 * must not double up on the same reminder. */
async function notifyOnce(id, data) {
  try {
    await NOTIFICATIONS_REF.doc(id).create(data);
  } catch (e) {
    const alreadyExists =
      e.code === 6 || /already exists/i.test(e.message || '');
    if (!alreadyExists) throw e;
  }
}

function notificationDoc({ recipientId, type, title, message, referenceId }) {
  return {
    recipientId,
    type,
    title,
    message,
    referenceId: referenceId || '',
    readBy: [],
    timestamp: FieldValue.serverTimestamp(),
  };
}

exports.checkScheduleReminders = onSchedule(
  { schedule: 'every 1 minutes', region: 'us-central1' },
  async () => {
    const [companySnap, shiftsSnap] = await Promise.all([
      COMPANY_PROFILE_DOC.get(),
      SCHEDULES_REF.get(),
    ]);
    if (shiftsSnap.empty) return;

    const timeZone =
      (companySnap.data() || {}).scheduleTimeZone || DEFAULT_SCHEDULE_TIME_ZONE;

    const now = Date.now();
    const nowBucket = Math.floor(now / 60000) * 60000;
    const writes = [];

    for (const doc of shiftsSnap.docs) {
      const shift = doc.data();
      if (
        typeof shift.startMinute !== 'number' ||
        typeof shift.endMinute !== 'number' ||
        !shift.workerId
      ) {
        continue;
      }

      const occurrence = occurrenceNear(shift, now, timeZone);
      if (!occurrence) continue;

      const name = displayName(shift.workerName);
      const account = shift.account || 'their account';
      const leadMillis = REMINDER_LEAD_MINUTES * 60000;

      const triggers = [
        {
          at: occurrence.startMillis - leadMillis,
          kind: 'startingSoon',
        },
        { at: occurrence.startMillis, kind: 'started' },
        {
          at: occurrence.endMillis - leadMillis,
          kind: 'endingSoon',
        },
        { at: occurrence.endMillis, kind: 'ended' },
      ];

      for (const trigger of triggers) {
        const bucket = Math.floor(trigger.at / 60000) * 60000;
        if (bucket !== nowBucket) continue;

        const idBase = `${doc.id}_${trigger.kind}_${bucket}`;

        if (trigger.kind === 'startingSoon') {
          writes.push(
            notifyOnce(
              `${idBase}_worker`,
              notificationDoc({
                recipientId: shift.workerId,
                type: 'shiftStartingSoon',
                title: 'Shift starting soon',
                message: `Your ${account} shift starts in ${REMINDER_LEAD_MINUTES} minutes.`,
                referenceId: doc.id,
              }),
            ),
          );
          writes.push(
            notifyOnce(
              `${idBase}_admin`,
              notificationDoc({
                recipientId: ADMIN_AUDIENCE,
                type: 'shiftStartingSoon',
                title: 'Shift starting soon',
                message: `${name}'s ${account} shift starts in ${REMINDER_LEAD_MINUTES} minutes.`,
                referenceId: doc.id,
              }),
            ),
          );
        } else if (trigger.kind === 'endingSoon') {
          writes.push(
            notifyOnce(
              `${idBase}_worker`,
              notificationDoc({
                recipientId: shift.workerId,
                type: 'shiftEndingSoon',
                title: 'Shift ending soon',
                message: `Your ${account} shift ends in ${REMINDER_LEAD_MINUTES} minutes.`,
                referenceId: doc.id,
              }),
            ),
          );
          writes.push(
            notifyOnce(
              `${idBase}_admin`,
              notificationDoc({
                recipientId: ADMIN_AUDIENCE,
                type: 'shiftEndingSoon',
                title: 'Shift ending soon',
                message: `${name}'s ${account} shift ends in ${REMINDER_LEAD_MINUTES} minutes.`,
                referenceId: doc.id,
              }),
            ),
          );
        } else if (trigger.kind === 'started') {
          writes.push(
            notifyOnce(
              `${idBase}_admin`,
              notificationDoc({
                recipientId: ADMIN_AUDIENCE,
                type: 'shiftStarted',
                title: 'Shift started',
                message: `${name} started their ${account} shift.`,
                referenceId: doc.id,
              }),
            ),
          );
        } else if (trigger.kind === 'ended') {
          writes.push(
            notifyOnce(
              `${idBase}_admin`,
              notificationDoc({
                recipientId: ADMIN_AUDIENCE,
                type: 'shiftEnded',
                title: 'Shift ended',
                message: `${name} finished their ${account} shift.`,
                referenceId: doc.id,
              }),
            ),
          );
        }
      }
    }

    if (writes.length === 0) return;
    const results = await Promise.allSettled(writes);
    const failed = results.filter((r) => r.status === 'rejected');
    if (failed.length > 0) {
      logger.warn(`${failed.length}/${writes.length} schedule reminders failed to write.`);
    }
  },
);

/**
 * Sends a queued outbound email through Resend.
 *
 * Triggered by a document write rather than exposed as an HTTP endpoint, for
 * the same reason `pushOnNotificationCreated` is: the browser cannot hold the
 * credential. Resend refuses browser-origin requests outright (no CORS
 * headers, by design) precisely because a key reachable from a browser is a
 * public key — so the send has to happen server-side regardless. Going
 * through Firestore also means no new HTTP surface to authenticate or
 * rate-limit, and it reuses a path the app already writes to.
 *
 * The document is updated in place with the outcome, which is what the client
 * watches to report success or failure.
 */
exports.sendOutboundEmail = onDocumentCreated(
  {
    document: 'timesheet_manager/app/outbound_emails/{emailId}',
    region: 'us-central1',
    secrets: [RESEND_API_KEY],
  },
  async (event) => {
    const snapshot = event.data;
    if (!snapshot) return;

    const payload = snapshot.data() || {};

    // Only act on freshly queued work. Without this an update written by this
    // very function could re-trigger a send on retry and mail the candidate
    // twice.
    if (payload.status && payload.status !== 'pending') {
      logger.info('Skipping email already in state:', payload.status);
      return;
    }

    const recipient = (payload.recipientEmail || '').trim();
    if (!recipient) {
      await snapshot.ref.update({
        status: 'failed',
        error: 'No recipient email on the request.',
        completedAt: FieldValue.serverTimestamp(),
      });
      return;
    }

    const attachments = [];
    if (payload.pdfBase64) {
      attachments.push({
        filename: payload.pdfFilename || 'Offer_Letter.pdf',
        content: payload.pdfBase64,
      });
    }

    try {
      const response = await fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${RESEND_API_KEY.value()}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          from: RESEND_FROM.value(),
          to: [recipient],
          subject: payload.subject || 'Employment Offer',
          html: payload.html || '',
          ...(attachments.length > 0 ? { attachments } : {}),
        }),
      });

      const bodyText = await response.text();

      if (!response.ok) {
        // Resend's message field explains the common setup mistakes far
        // better than a bare status code — an unverified sending domain, or
        // the sandbox address refusing a third-party recipient.
        let detail = `HTTP ${response.status}`;
        try {
          const parsed = JSON.parse(bodyText);
          if (parsed.message) detail = parsed.message;
        } catch (_) {
          if (bodyText) detail = bodyText.slice(0, 300);
        }

        logger.error('Resend rejected the send:', detail);
        await snapshot.ref.update({
          status: 'failed',
          error: detail,
          completedAt: FieldValue.serverTimestamp(),
        });
        return;
      }

      let emailId = null;
      try {
        emailId = JSON.parse(bodyText).id || null;
      } catch (_) {
        // A 2xx with an unparseable body still means it was accepted.
      }

      logger.info('Email accepted by Resend:', emailId);
      await snapshot.ref.update({
        status: 'sent',
        emailId,
        error: FieldValue.delete(),
        completedAt: FieldValue.serverTimestamp(),
      });
    } catch (error) {
      logger.error('Email dispatch threw:', error);
      await snapshot.ref.update({
        status: 'failed',
        error: String(error && error.message ? error.message : error),
        completedAt: FieldValue.serverTimestamp(),
      });
    }
  },
);
