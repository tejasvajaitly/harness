# Stytch Auth Setup

This app uses the stable Stytch iOS SDK package product `StytchCore` from
`https://github.com/stytchauth/stytch-ios`.

## Local iOS Configuration

The iOS target reads auth values from:

- `harness/Config/StytchAuth.xcconfig`
- ignored override file `harness/Config/StytchAuth.local.xcconfig`

Required local values:

```xcconfig
STYTCH_PUBLIC_TOKEN = public-token-test-...
```

`Info.plist` uses this as `StytchPublicToken`.

## Implemented App Flows

- SMS OTP: `StytchClient.otps.loginOrCreate(...)` sends the code, stores
  `methodId`, and `StytchClient.otps.authenticate(...)` verifies it with a
  525600 minute session.
- Biometrics: after successful SMS auth, the app attempts biometric
  registration. On startup, if no session is available and biometrics are
  registered, the app attempts biometric authentication.

## Dashboard Configuration Checklist

Project:

- Project ID: your Stytch consumer project
- Type: Consumer Authentication
- Environment: use a test project for development and a live project for release builds

SDK Configuration:

- Authorized bundle/application ID: `app.jaitly.harness`
- Enabled products: SMS passcodes, Biometrics
- Manage user data: enabled
- Max frontend session duration: `525600`

Disable Apple OAuth, Google OAuth, and other auth products in the Stytch
dashboard so SMS passcodes and Biometrics are the only enabled login methods.

## Backend Session Verification

The app sends `Authorization: Bearer <stytch_session_token>` on backend chat
requests. The sibling `harness-api` service verifies the token with Stytch before
calling the LLM. Its required local and Vercel environment variables are:

```bash
STYTCH_PROJECT_ID=project-test-...
STYTCH_SECRET_KEY=secret-...
```
