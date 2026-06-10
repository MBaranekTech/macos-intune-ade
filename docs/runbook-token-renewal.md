# Runbook: Apple Token Renewal

Quarterly review. Three tokens, three different consequences if you miss the window.

## The three tokens

| Token | Where | Lifetime | Miss consequence |
| --- | --- | --- | --- |
| **Apple MDM Push Certificate (APNs)** | Intune → Enrollment → Apple → Apple MDM push certificate | 1 year | All Apple devices stop checking in. If grace expires, **all Apple devices must be re-enrolled**. |
| **ADE Enrollment Token** (`.p7m`) | Intune → Enrollment → Enrollment Program Tokens | 1 year | New devices cannot enroll via ADE. Existing devices keep working. |
| **VPP / Location Token** (`.vpptoken`) | Intune → Tenant administration → Connectors and tokens → Apple VPP Tokens | 1 year | App assignments halt. Existing installs keep working. Licenses freeze. |

## Calendar entries to create

- **T-90 days:** Inform Intune team. Confirm dedicated Apple ID (`apple-mdm@contoso.com`) credentials are still in the password vault and 2FA recovery codes are valid.
- **T-60 days:** Begin renewal of all three tokens. Do them on three different days to isolate failure modes.
- **T-30 days:** If anything is still un-renewed, escalate to manager and start a war room.
- **T-7 days:** Hard stop — token must be renewed.

## Renewal procedures

### APNs certificate

1. Sign in to Intune admin center → **Devices → Enrollment → Apple → Apple MDM Push certificate → Renew**.
2. ✅ Grant Microsoft permission.
3. **Download CSR** (`IntuneCSR.csr`).
4. Open <https://identity.apple.com/pushcert> in a private window.
5. Sign in with the **same Apple ID** that originally created the cert. **This is critical** — a different Apple ID forces a re-enrollment of every Apple device.
6. Find the existing certificate → **Renew** → upload CSR.
7. Download the new `.pem`. Upload to Intune in the same dialog. Confirm new expiry date.

### ADE enrollment token

1. ABM → **Preferences → MDM Servers → `Intune — macOS` → Download Token**. Save fresh `.p7m`.
2. Intune admin center → **Enrollment Program Tokens → [token] → Renew Token**.
3. ✅ Grant permission.
4. Upload the new `.p7m`. **Do NOT click Create new — that orphans your existing device assignments.**

### VPP location token

1. ABM → **Preferences → Payments and Billing → [Location] → Download Server Token**. Save fresh `.vpptoken`.
2. Intune admin center → **Tenant administration → Connectors and tokens → Apple VPP Tokens → [token] → Renew**.
3. Upload the new `.vpptoken`. **Do NOT create a new VPP token entry — every app assignment will duplicate.**

## Validation

After all three:

- Intune admin center → Enrollment overview → all three show **Active** with **>11 months** to expiry.
- Enroll a test Mac via ADE — it should complete normally.
- Push a VPP app to a test device — install should report success in <30 min.
