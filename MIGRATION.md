# Migrating to a new Firebase project

Your current project: **`backend-testing-d4ece`**
Project number: **`103971069446`**
Storage bucket: **`backend-testing-d4ece.firebasestorage.app`**
Hosting site: **`timesheet-manager`** → https://timesheet-manager.web.app

Throughout, replace `NEW_PROJECT_ID` with whatever you name the new project.

> **Read this first:** your current project is already on the Blaze plan — two
> v2 Cloud Functions are running, which Spark does not allow. If the only
> reason you are migrating is to run `firebase functions:secrets:set`, you do
> not need to migrate at all. Try that command first.

---

## Phase 0 — Back up before touching anything

Do this even if you abandon the migration. It is free and read-only.

**Install the Google Cloud CLI** (needed for Firestore export/import — the
Firebase CLI cannot do it):
https://cloud.google.com/sdk/docs/install → download the Windows installer.

Then, in a **new** terminal:

```bash
gcloud auth login
gcloud config set project backend-testing-d4ece
```

Find your Firestore region — you need the new project to match it:

```bash
gcloud firestore databases describe --format="value(locationId)"
```

Write that value down. Call it `OLD_REGION` (e.g. `nam5`, `eur3`,
`us-central1`).

Export everything:

```bash
gcloud firestore export gs://backend-testing-d4ece.firebasestorage.app/backup-2026-08-11
```

This takes a few minutes. When it finishes you have a complete, restorable
snapshot of every payroll record. **Do not delete it until the migration is
verified.**

---

## Phase 1 — Create the new project

1. https://console.firebase.google.com → **Add project**
2. Name it, finish the wizard
3. **Upgrade to Blaze**: gear icon → Usage and billing → Modify plan → Blaze,
   linked to the owner's billing account
4. **Firestore**: Build → Firestore Database → Create database → **choose the
   same region as `OLD_REGION`**. Getting this wrong means the import will
   fail and the region cannot be changed afterwards.
5. **Storage**: Build → Storage → Get started (only if you have uploaded
   worker photos or a company logo)
6. **Add a Web app**: gear → Project settings → Your apps → Web (`</>`).
   Register it. You do not need to copy the config by hand — step 5.1 does it.

---

## Phase 2 — Copy the Firestore data across

The export sits in the **old** project's bucket, so the **new** project needs
permission to read it.

Get the new project's number:

```bash
gcloud projects describe NEW_PROJECT_ID --format="value(projectNumber)"
```

Call it `NEW_NUMBER`. Now grant its Firestore service agent read access to the
backup (still pointed at the old project):

```bash
gcloud storage buckets add-iam-policy-binding gs://backend-testing-d4ece.firebasestorage.app --member="serviceAccount:service-NEW_NUMBER@gcp-sa-firestore.iam.gserviceaccount.com" --role="roles/storage.admin"
```

Then import into the new project:

```bash
gcloud config set project NEW_PROJECT_ID
gcloud firestore import gs://backend-testing-d4ece.firebasestorage.app/backup-2026-08-11
```

Watch it finish, then check in the Firebase Console that
`timesheet_manager/app/...` has your collections (`workers`, `paystubs`,
`weekly_submissions`, `payroll_inputs`, and so on).

---

## Phase 3 — Copy Storage files

**Skip this entirely if nobody has uploaded a profile photo or company logo.**

```bash
gcloud storage rsync -r gs://backend-testing-d4ece.firebasestorage.app gs://NEW_PROJECT_ID.firebasestorage.app
```

Note: this also copies the `backup-2026-08-11/` folder. Harmless — delete it
from the new bucket afterwards if you want it tidy.

---

## Phase 4 — Point the app at the new project

**4.1 Regenerate the Dart config**

```bash
cd C:/Users/Admin/Desktop/timesheetmanager
flutterfire configure --project=NEW_PROJECT_ID
```

Select **Web** when prompted. This rewrites `lib/firebase_options.dart` and
the `flutter` block in `firebase.json`.

**4.2 Hand-edit the service worker — `flutterfire configure` does NOT touch
this file, and missing it breaks push silently**

Open `web/firebase-messaging-sw.js` and replace the whole
`firebase.initializeApp({...})` block with the new project's values. You will
find them at Firebase Console → gear → Project settings → Your apps → the
`firebaseConfig` snippet. Every field must change: `apiKey`, `appId`,
`messagingSenderId`, `projectId`, `authDomain`, `storageBucket`.

**4.3 Get a new VAPID key**

Console → gear → Project settings → **Cloud Messaging** → Web configuration →
Web Push certificates → **Generate key pair**. Copy the key string.

FCM tokens are tied to a project, so **every worker's saved push registration
is now dead**. Delete the whole `device_tokens` collection in the new
project's Firestore — each person re-enables notifications once from Settings.

**4.4 Update the project alias**

Edit `.firebaserc` and replace `backend-testing-d4ece` with `NEW_PROJECT_ID`
in both places. Also pick a Hosting site: site IDs are globally unique, so
`timesheet-manager` is still held by the old project. Either release it there
first (old project → Hosting → site → Delete site) or choose a new ID and
update the `"timesheet"` target to match.

---

## Phase 5 — Deploy

```bash
cd C:/Users/Admin/Desktop/timesheetmanager
firebase use NEW_PROJECT_ID
firebase deploy --only firestore:rules,firestore:indexes,storage
```

Set the Resend secret and sender (the thing that started all this):

```bash
firebase functions:secrets:set RESEND_API_KEY
```

Create `functions/.env` containing:

```
RESEND_FROM=Onboarding <onboarding@yourdomain.com>
```

Then:

```bash
firebase deploy --only functions
flutter build web --release --dart-define=FCM_VAPID_KEY=YOUR_NEW_VAPID_KEY
firebase deploy --only hosting:timesheet
```

---

## Phase 6 — Fix the broken images

**Only needed if you did Phase 3.**

`getDownloadURL()` embeds the bucket name *and* a per-object token in the URL,
and those URLs are stored in Firestore as `photoUrl` on each worker and
`logoUrl` on the company profile. The files copied fine, but every saved URL
still points at the old bucket with a token that no longer exists — so
avatars and the company logo will render as broken/fallback.

Paystub PDFs are unaffected: they load the logo by `logoPath` through the SDK,
not by URL.

Two ways to fix:

- **Manual** (fine for a handful of people): each worker re-uploads their
  photo from Profile; you re-upload the logo in Admin → Profile.
- **Script**: ask and I will write a one-off script that walks `workers` and
  the company profile, re-reads each object's new download URL, and rewrites
  the field.

---

## Phase 7 — Verify before you decommission anything

- [ ] Admin can log in with the existing PIN
- [ ] A worker can log in with their existing worker code
- [ ] Payroll screen shows the right figures for a past week
- [ ] Payment History lists paystubs and a PDF downloads
- [ ] Bank Sheet export downloads
- [ ] Avatars and company logo appear (Phase 6)
- [ ] Push: enable notifications, mark someone paid, confirm it arrives
- [ ] Send an offer letter — confirm the email actually sends
- [ ] Schedule reminders: `firebase functions:list` shows both functions ACTIVE

**Keep the old project running until every box is ticked.** Nothing about
this is one-way while it still exists.

---

## If it goes wrong

Nothing here modifies the old project — it stays live and intact throughout.
To roll back: revert `.firebaserc`, `lib/firebase_options.dart` and
`web/firebase-messaging-sw.js`, rebuild with the *old* VAPID key, and
redeploy. Your Phase 0 export is also a full restore point.
