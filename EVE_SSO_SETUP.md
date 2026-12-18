# Rigauth EVE Online sign-in

Rigauth uses EVE Online SSO for browser sign-in.

In the EVE Developer Portal, register a confidential application with this callback URL:

`https://auth.triglavianconsortium.com/auth/eve/callback`

Set the resulting client ID and client secret in `/opt/rigauth/.env`:

```dotenv
EVE_SSO_CLIENT_ID=your-client-id
EVE_SSO_CLIENT_SECRET=your-client-secret
EVE_SSO_REDIRECT_URI=https://auth.triglavianconsortium.com/auth/eve/callback
RIGAUTH_ADMIN_CHARACTER_IDS=123456789
```

Replace the example character ID with the numeric character ID of each Rigauth administrator, separated by commas. Keep credentials and the application encryption key private.

For basic browser sign-in, `EVE_SSO_SCOPES` may be empty. Add ESI scopes only when the deployed core has a feature that consumes them.
