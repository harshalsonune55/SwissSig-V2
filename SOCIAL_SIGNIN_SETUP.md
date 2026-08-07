# Apple and Google sign-in — what you still have to configure

The code is complete on both sides. These are the account-level settings only you can do,
because they need your Apple Developer and Google Cloud accounts.

## 1. Sign in with Apple

The app now ships the `com.apple.developer.applesignin` entitlement
(`SwissSig/Config/SwissSig.entitlements`) and the bundle identifier changed from
`chicksdontlikeme` to **`com.swisssig.app`**.

1. In the [Apple Developer portal](https://developer.apple.com/account/resources/identifiers/list),
   register an App ID for `com.swisssig.app` and tick **Sign in with Apple**.
2. In Xcode, select the SwissSig target → Signing & Capabilities, and confirm
   **Sign in with Apple** is listed. Automatic signing will pull the new profile.
3. Backend: set `APPLE_CLIENT_IDS=com.swisssig.app` in `backend/.env`.
   It is already set for local development.

Sign in with Apple does **not** work in the Simulator with a signed-out Apple account —
sign into iCloud in Simulator Settings first, or test on a device.

If you later add a web front end, register a Services ID too and add it to
`APPLE_CLIENT_IDS` as a comma-separated value.

## 2. Google Sign-In

The app talks to Google directly using OAuth 2.0 with PKCE
(`SwissSig/Features/Auth/GoogleSignInService.swift`) — no third-party SDK, so there is no
package to add.

1. In the [Google Cloud console](https://console.cloud.google.com/apis/credentials), create
   an **OAuth client ID** of type **iOS** with bundle ID `com.swisssig.app`.
2. Copy the client ID. It looks like `123456789-abcdef.apps.googleusercontent.com`.
3. In Xcode, set these two build settings on the SwissSig target (both Debug and Release):

   | Build setting | Value |
   |---|---|
   | `GOOGLE_OAUTH_CLIENT_ID` | `123456789-abcdef.apps.googleusercontent.com` |
   | `GOOGLE_OAUTH_REVERSED_CLIENT_ID` | `com.googleusercontent.apps.123456789-abcdef` |

   The reversed value is the client ID with the `.apps.googleusercontent.com` suffix
   removed and `com.googleusercontent.apps.` prefixed — Google requires it as the redirect
   URL scheme.
4. Backend: set `GOOGLE_CLIENT_IDS` in `backend/.env` to the same client ID.

**Until `GOOGLE_OAUTH_CLIENT_ID` is set, the "Continue with Google" button is hidden on
purpose** — a button that cannot complete is worse than no button. The Apple button is
unaffected.

## 3. How verification works

The app performs the sign-in and sends only the resulting **identity token** to
`POST /api/auth/apple` or `POST /api/auth/google`. The backend then:

- fetches the provider's public keys (JWKS) and verifies the token's **signature**;
- checks the **issuer** is Apple/Google and the **audience** is one of your own client IDs
  — this is what stops a token minted for someone else's app being replayed here;
- pins the algorithm to RS256, so an unsigned or HMAC-signed token is rejected.

Nothing in the request body is trusted: the account is keyed on the provider's `sub`
claim, not the email address, because Apple lets people hide their real address and the
address it reports can change.

If `APPLE_CLIENT_IDS` / `GOOGLE_CLIENT_IDS` are empty the endpoint fails closed with
`PROVIDER_NOT_CONFIGURED` rather than skipping the audience check.

## 4. Account linking

Signing in with Google using an address that already has a password account **links** to
that existing account rather than colliding. Linking requires the provider to have
verified the address; otherwise the API returns `EMAIL_TAKEN` and asks the user to sign in
with their password first.

`GET /api/auth/me` returns `providers: ["PASSWORD", "GOOGLE", ...]` so the profile screen
can show what is attached.

## 5. API base URL

The hardcoded LAN address is gone. The base URL now comes from the `API_BASE_URL` build
setting, surfaced through Info.plist as `APIBaseURL`:

- **Debug** → `http://10.81.66.229:4000` (change this to your Mac's current LAN IP;
  `ipconfig getifaddr en0` prints it, and `http://localhost:4000` works in the Simulator)
- **Release** → `https://api.swisssig.app` (change to your real production host)

To add a Staging configuration, duplicate Release in Xcode (Project → Info → Configurations)
and give it its own `API_BASE_URL`. No code change is needed.
