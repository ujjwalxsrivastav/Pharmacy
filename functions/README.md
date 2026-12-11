# Pharmacy email OTP functions

Two callables send and check the 6-digit code the pharmacy app asks for
before it registers a new pharmacy:

- `sendPharmacyEmailOtp({email})` — sends the code with Resend
- `verifyPharmacyEmailOtp({email, code})` — checks the code, marks it used

The code lives in `pharmacyEmailOtps/{sha256(email)}` as a salted hash for
10 minutes. No Firestore rule matches that collection, so only these
functions (Admin SDK) can read or write it.

## Why a separate codebase

The customer app and the rider app deploy the shared `default` functions
codebase from `KLINIXYY/functions`. This folder deploys the `pharmacy`
codebase. `firebase deploy --only functions` from either repo therefore
cannot delete the other's functions.

## Deploy

The project must be on the Blaze plan (it already is — the welcome mail
function runs there).

```bash
firebase functions:secrets:set RESEND_API_KEY   # already set for the welcome mail
firebase deploy --only functions:pharmacy
```

Optional env values:

- `PHARMACY_EMAIL_FROM` — e.g. `Klinixy <support@klinixy.com>` (default).
  The domain must be verified in Resend.

If the `sendPharmacyEmailOtp` call returns `internal`, the Resend key or
the verified sender domain is wrong. Check the function log.
