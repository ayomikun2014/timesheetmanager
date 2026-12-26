# TimeSheetManager

A workforce time tracking, scheduling, and payroll management app built with Flutter and Firebase.

## Features

- **Worker Portal:** Submit work logs and job hours, view shift schedules, track payment history, and manage banking/employment profiles.
- **Admin Dashboard:** Review worker submissions, manage projects and pay periods, schedule shifts, and send company-wide broadcasts.
- **Payroll & Reporting:** Calculate weekly payouts and lost hours, generate PDF paystubs and offer letters, and export payroll reports to Excel.
- **Notifications:** Real-time alerts and web push notifications via Firebase Cloud Messaging.

## Tech Stack

- **Frontend:** Flutter, Dart, Provider
- **Backend:** Firebase (Authentication, Cloud Firestore, Cloud Storage, Cloud Functions, Cloud Messaging)
- **Exports:** `pdf`, `printing`, `excel`

## Setup

1. Clone the repository and install dependencies:
   ```bash
   flutter pub get
   ```

2. Configure environment variables:
   ```bash
   cp .env.example .env
   ```
   Fill in your `FIREBASE_WEB_API_KEY` in `.env`, and update the placeholder `apiKey` in `web/firebase-messaging-sw.js` with your Firebase web API key if using web push notifications.

3. Run the app:
   ```bash
   flutter run --dart-define-from-file=.env
   ```
