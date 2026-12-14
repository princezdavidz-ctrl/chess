# Mobile authentication session UX

The player Account tab now loads the authenticated profile, presents a sign-out action, and keeps the player inside the persistent navigation shell after login or registration.

## Session handling

- Access and refresh tokens are stored using Flutter Secure Storage.
- Authenticated API calls attempt one refresh when the access token is missing or rejected with HTTP 401.
- Refresh requests rotate the refresh token; both newly issued tokens replace the stored values.
- If the server rejects the refresh token, local tokens are cleared and the user must sign in again.
- Sign out revokes the server refresh token and clears local tokens.

## Still required before public release

- Email verification with expiring, single-use OTP codes and resend throttling.
- Password reset with single-use, expiring recovery tokens.
- Account deletion/export and retention policy.
- Login, registration and OTP rate limits, abuse detection and device/session management.
- Consistent forced re-login behavior across open online matches and app resume.
- Verified email enforcement before enabling public competition.

The current backend does not yet implement OTP verification, password recovery or account deletion. The Account screen explicitly identifies email verification as unavailable rather than implying the account is verified.
