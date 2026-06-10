# Configuration profiles

Reference exports of recommended Settings Catalog profiles. Treat these as **starting points** — review every setting against your security baseline before deploying.

## Exporting

Intune admin center → **Devices → Configuration → [profile] → Export JSON**. Commit the JSON here (with secrets scrubbed) for version control and peer review.

## Recommended baseline set

- `macOS-Baseline-Privacy.json` — PPPC pre-approvals for Defender, EDR, backup tools
- `macOS-Baseline-LoginWindow.json` — Login window hardening
- `macOS-Baseline-Updates.json` — Software update cadence
- `macOS-Baseline-Firewall.json` — Application firewall + stealth mode
- `macOS-Baseline-Gatekeeper.json` — Gatekeeper to App Store + identified developers
- `macOS-PlatformSSO-SecureEnclave.json` — Platform SSO via Secure Enclave
- `macOS-FileVault.json` — FileVault enable + escrow
- `macOS-Wi-Fi-Corporate.json` — EAP-TLS Wi-Fi with cert
- `macOS-Cert-RootCA.json` — Trusted root chain
- `macOS-Cert-SCEP-User.json` — SCEP user cert for Wi-Fi/VPN
