# macintune — Zero-Touch macOS Enrollment with Microsoft Intune (2026 Edition)

> A production-grade, end-to-end guide for IT administrators who want to deploy corporate Macs at scale with Microsoft Intune, Apple Business Manager, and Microsoft Entra ID — Apple's equivalent of Windows Autopilot.

**Last updated:** May 2026 · **Target platforms:** macOS 14 Sonoma, macOS 15 Sequoia, macOS 26 Tahoe · **MDM:** Microsoft Intune (Microsoft Endpoint Manager)

---

## ⚠️ A Quick Note on Terminology

There is **no such thing as "Intune Autopilot for macOS"** — Windows Autopilot is Windows-only. On Apple platforms, the equivalent zero-touch enrollment flow is called **Apple Automated Device Enrollment (ADE)** (historically known as DEP, the Device Enrollment Program). This guide covers ADE end-to-end with Microsoft Intune as the MDM authority.

If a teammate asks about "Mac Autopilot" — they mean **ADE**.

---

## Table of Contents

1. [What you'll build](#1-what-youll-build)
2. [Architecture overview](#2-architecture-overview)
3. [Prerequisites & licensing](#3-prerequisites--licensing)
4. [Phase 1 — Apple Business Manager (ABM)](#phase-1--apple-business-manager-abm)
5. [Phase 2 — Federate ABM with Microsoft Entra ID](#phase-2--federate-abm-with-microsoft-entra-id)
6. [Phase 3 — Connect Intune to Apple](#phase-3--connect-intune-to-apple)
7. [Phase 4 — Build the ADE enrollment profile](#phase-4--build-the-ade-enrollment-profile)
8. [Phase 5 — Platform SSO during Setup Assistant (NEW: May 2026)](#phase-5--platform-sso-during-setup-assistant-new-may-2026)
9. [Phase 6 — Configuration profiles & security baseline](#phase-6--configuration-profiles--security-baseline)
10. [Phase 7 — FileVault disk encryption](#phase-7--filevault-disk-encryption)
11. [Phase 8 — Compliance policies & Conditional Access](#phase-8--compliance-policies--conditional-access)
12. [Phase 9 — App deployment (VPP, PKG, DMG)](#phase-9--app-deployment-vpp-pkg-dmg)
13. [Phase 10 — Shell scripts & custom automation](#phase-10--shell-scripts--custom-automation)
14. [Phase 11 — Microsoft Defender for Endpoint](#phase-11--microsoft-defender-for-endpoint)
15. [End-user enrollment experience](#16-end-user-enrollment-experience)
16. [Operations & lifecycle](#17-operations--lifecycle)
17. [Troubleshooting playbook](#18-troubleshooting-playbook)
18. [Appendix A — RBAC](#appendix-a--rbac)
19. [Appendix B — Naming conventions](#appendix-b--naming-conventions)
20. [References](#references)

---

## 1. What you'll build

By the end of this guide, a brand-new Mac shipped directly from Apple (or a reseller) to an end user's home will:

1. Power on, connect to Wi-Fi, see your company logo on the **Remote Management** screen.
2. Prompt the user to sign in with their **Microsoft Entra ID** account (federated through ABM).
3. Register Platform SSO with hardware-bound Secure Enclave keys **during** Setup Assistant — no post-enrollment dance.
4. Create a local account that mirrors the Entra ID identity.
5. Automatically encrypt with FileVault, escrow the recovery key to Intune, install required apps, configure Wi-Fi/VPN/certs, and onboard to Microsoft Defender for Endpoint.
6. Land on the desktop in a **compliant** state, with immediate access to Microsoft 365, internal apps, and Conditional Access–gated resources — without IT ever touching the device.

That is true zero-touch deployment for macOS in 2026.

---

## 2. Architecture overview

```
┌────────────────────┐     federated auth      ┌────────────────────┐
│  Microsoft Entra ID│ ◀─────────────────────▶ │ Apple Business Mgr │
│   (tenant.com)     │                          │   (ABM)            │
└──────────┬─────────┘                          └─────────┬──────────┘
           │                                              │
           │ identity                          ADE token  │ device assignments
           ▼                                              ▼
┌────────────────────────────────────────────────────────────────┐
│                     Microsoft Intune                            │
│  ┌──────────────┐ ┌──────────────┐ ┌──────────────┐            │
│  │ ADE token    │ │ APNs cert    │ │ VPP tokens   │            │
│  └──────────────┘ └──────────────┘ └──────────────┘            │
│  ┌──────────────┐ ┌──────────────┐ ┌──────────────┐            │
│  │ Enrollment   │ │ Config       │ │ Compliance   │            │
│  │ profiles     │ │ profiles     │ │ policies     │            │
│  └──────────────┘ └──────────────┘ └──────────────┘            │
└────────────────────────────────────────────────────────────────┘
                              │
                              │ MDM commands over APNs
                              ▼
                       ┌──────────────┐
                       │   macOS Mac  │  ← supervised, user-affinity
                       └──────────────┘
```

**Trust chain (one-time, all annual renewals):**

| Token / certificate | Issued by | Lifetime | Consequence of expiry |
| --- | --- | --- | --- |
| Apple MDM Push Certificate (APNs) | Apple | 1 year | All Apple devices stop checking in; **re-enrollment required** if grace expires |
| ADE Enrollment Token (`.p7m`) | Apple Business Manager | 1 year | New devices can't enroll; existing devices unaffected |
| VPP / Location Token | Apple Business Manager | 1 year | App assignments stop; existing installs remain |

Set calendar reminders **60 and 30 days** before each expiry.

---

## 3. Prerequisites & licensing

### Required licenses

- **Microsoft Intune Plan 1** (included in Microsoft 365 E3/E5, EMS E3/E5, Business Premium).
- **Microsoft Entra ID P1** (required for Conditional Access and device-based policies).
- **Apple Developer Program** account ($99/year) — only if you plan to deploy custom LOB `.pkg` apps that need an *Installer signing certificate*.

### Required roles

- **Microsoft Entra ID:** Global Administrator (one-time, only for ABM federation hand-shake).
- **Intune:** Intune Service Administrator or custom RBAC with Enrollment + App + Compliance permissions.
- **Apple Business Manager:** Administrator (one-time setup), then delegate to People Manager / Device Enrollment Manager.

### Required infrastructure

- A verified custom domain (e.g. `contoso.com`) in **both** Entra ID and ABM — they **must match** for federation.
- Network egress to Apple and Microsoft endpoints (see [Apple/Intune network requirements](https://learn.microsoft.com/en-us/intune/intune-service/fundamentals/intune-endpoints)).
- A reseller relationship with Apple or an Apple-authorized reseller that supports **device enrollment** assignments to your ABM organization ID.

> **Pitfall:** consumer Macs bought from apple.com retail or BestBuy cannot be added to ABM by serial number unless purchased through your reseller's business channel. If you have legacy devices, use **Apple Configurator 2** for manual ABM injection.

---

## Phase 1 — Apple Business Manager (ABM)

### 1.1 Enroll your organization in ABM

1. Go to **<https://business.apple.com>** and click **Enroll now**.
2. Provide:
   - Legal business name and address (must match D-U-N-S record).
   - **D-U-N-S Number** (free lookup at <https://www.dnb.com/duns-number/lookup.html>).
   - A **verifier** — a senior employee Apple can call to confirm enrollment authority.
3. Apple typically approves within **5 business days**.

### 1.2 Lock down ABM access

Once approved, immediately:

- Create at least **two** Administrator accounts — never operate with a single break-glass admin.
- Require **2FA** on all ABM accounts.
- Create a dedicated **Device Enrollment Manager** role for day-to-day device assignment (least privilege).

### 1.3 Add your MDM server

In ABM → **Preferences → MDM Servers → Add MDM Server**:

- **Name:** `Intune — macOS` (one server per platform makes troubleshooting cleaner).
- **Allow this MDM server to release devices:** ✅ (lets you remove a device from MDM via ABM).
- **Default Device Assignment:** Set the *macOS* default to your `Intune — macOS` MDM server. New device shipments will auto-assign.

> **Tip:** Use a **separate MDM server entry per platform** (`Intune — macOS`, `Intune — iOS`, `Intune — iPadOS`). This isolates token expirations and avoids cross-platform blast radius.

### 1.4 Link your reseller

ABM → **Preferences → Device Purchases → Add Reseller**. Provide your **Reseller ID** (Apple ID DEP Number for Apple direct, or a 7-digit ID for third-party resellers). Future hardware purchases auto-populate in ABM within 24 hours of order shipment.

---

## Phase 2 — Federate ABM with Microsoft Entra ID

This step lets users sign in to Setup Assistant with their corporate Entra ID credentials instead of personal Apple IDs.

> **Heads-up:** After federation, users on the federated domain can **no longer create new personal Apple IDs** on that domain. Personal Apple IDs already in use will be converted to **Managed Apple Accounts** within a 60-day grace period. Communicate this to users **before** flipping the switch.

### 2.1 Pre-flight checklist

- Confirm your domain is **verified in Entra ID** (Entra admin center → Custom domain names).
- Confirm the **same domain** is verified in ABM (ABM → Preferences → Accounts → Domains).
- Inventory any users who use that domain as their personal Apple ID — they will need to rename their personal Apple ID before federation. Apple offers a self-service flow at <https://appleid.apple.com>.

### 2.2 Establish the trust

1. In **ABM**, sign in as an Administrator, click your name (bottom of sidebar) → **Preferences → Managed Apple Accounts**.
2. Under **User sign-in and directory sync**, click **Get Started**.
3. Choose **Microsoft Entra ID** and click **Continue**.
4. Click **Sign in with Microsoft** — use an Entra **Global Administrator** account.
5. Consent to the **Apple Business Manager** enterprise application permissions (one-time).
6. ABM verifies domain ownership via the existing Entra trust. Status flips to **Connected**.

### 2.3 Enable directory sync (recommended)

ABM → **Preferences → Directory Sync** → enable **Microsoft Entra ID sync**. Choose:

- **Sync scope:** specific Entra groups (preferred) or whole tenant.
- **Sync interval:** 4 hours is the default and reasonable.

Synced users automatically receive Managed Apple Accounts. This is required if you plan to use **Managed Apple Accounts for iCloud Drive, Notes, etc.** in a managed context.

---

## Phase 3 — Connect Intune to Apple

You need **three** Apple trust artifacts uploaded to Intune. Do them **in this order** — APNs first, ADE token second, VPP last.

### 3.0 Set the Mobile Device Management Authority

Before any device can enroll, Intune must be set as your tenant's MDM authority. This is a one-time configuration.

1. In the Intune portal → **Tenant administration**, select the orange banner to open the **Mobile Device Management Authority** setting.

   > **Note:** The orange banner only appears if the MDM authority has **not yet** been configured.

2. Under **Mobile Device Management Authority**, choose **Intune MDM Authority**.

   If you are unable to see the orange banner, access the setting directly via [the Choose MDM Authority blade](https://intune.microsoft.com/#view/Microsoft_Intune_Enrollment/ChooseMDMAuthorityBlade) (sign in with your Intune Admin or Global Admin account).

3. Once you select **Intune MDM Authority**, you should receive a confirmation message indicating the configuration has been successfully updated.

![Choose MDM Authority blade in the Intune admin center](assets/phase3-choose-mdm-authority.png)

### 3.1 Apple MDM Push Certificate (APNs)

Without this, **no Apple device can talk to Intune** — not just macOS.

1. Intune admin center → **Devices → Enrollment → Apple → Apple MDM Push certificate**.
2. ✅ **Grant Microsoft permission** to send Apple user/device info.
3. **Download the CSR** (`IntuneCSR.csr`). Save it; you will reuse it for renewals.
4. Click **Create your MDM push certificate** — opens <https://identity.apple.com/pushcert>.
5. Sign in with a **dedicated, service-style Apple ID** (e.g. `apple-mdm@contoso.com`) — **never** a personal Apple ID and never an employee's. Enable 2FA and store recovery codes in your password manager.
6. Upload the CSR, download the resulting `MDM_<companyname>_Certificate.pem`.
7. Back in Intune, enter the same Apple ID for record-keeping, upload the `.pem`, click **Upload**.

> **Critical:** Document the Apple ID used for APNs in your **runbook**. If that Apple ID is lost (account terminated, password unrecoverable), you **cannot renew** the certificate — you must create a new one, which forces re-enrollment of every Apple device.

### 3.2 ADE enrollment token

1. In **ABM** → **Preferences → MDM Servers → `Intune — macOS` → Download Token**. Save the `.p7m` file (treat it as a secret — anyone with this file plus a CSR can register devices to your tenant).
2. Intune admin center → **Devices → Enrollment → Apple → Enrollment Program Tokens → Add**.
3. ✅ Grant Microsoft permission.
4. Download the public-key file Intune generates — upload it to ABM as the MDM server's **public key**.
5. Re-download the `.p7m` from ABM (now bound to Intune's key) and upload it to Intune.
6. Provide the same Apple ID used for the APNs certificate, click **Create**.

### 3.3 Location tokens for VPP (App Store apps)

1. In **ABM** → **Preferences → Payments and Billing → Location** → click your location → **Download Server Token**.
2. Intune admin center → **Tenant administration → Connectors and tokens → Apple VPP Tokens → Create**.
3. Upload the `.vpptoken`, choose:
   - **Token name:** match the ABM location (e.g. `Contoso — HQ Location`).
   - **Default VPP account for app sync:** ✅ (if this is your primary location).
   - **Apple ID:** the dedicated service Apple ID (same as APNs/ADE).
   - **Automatic app updates:** ✅ — apps stay current without admin action.

### 3.4 Verify the trust chain

Intune admin center → **Devices → Enrollment → Apple**. All three artifacts should show **Active** with **>11 months** until expiry. If not, troubleshoot **now** — production deployments are not the time.

---

## Phase 4 — Build the ADE enrollment profile

This is the profile that controls what the user sees in Setup Assistant.

### 4.1 Create the profile

Intune admin center → **Devices → Enrollment → Apple → Enrollment Program Tokens** → click your macOS token → **Profiles → Create profile → macOS**.

**Basics tab:**
- **Name:** `macOS-ADE-Standard` (avoid spaces; you'll reference this in audit logs).
- **Description:** purpose, owner, last-reviewed date.

**Management settings tab:**

| Setting | Recommended | Why |
| --- | --- | --- |
| **User affinity** | Enroll with user affinity | Required for user-targeted apps, Conditional Access, Platform SSO. |
| **Authentication method** | **Setup Assistant with modern authentication** | Modern auth is the **only** option that works with Platform SSO during ADE. Legacy auth is deprecated. |
| **Install Company Portal** | Yes | Required (5.2604+) for Platform SSO and self-service apps. |
| **Run Company Portal in single app mode until authentication** | Yes | Prevents user skipping enrollment. |
| **Locked enrollment** | Yes | User cannot unenroll without admin token — non-negotiable for corporate devices. |
| **Sync devices without user affinity (Shared iPad-like)** | No | macOS rarely benefits from this. |
| **Await final configuration** | **Yes** | **Required** for Platform SSO during ADE. Holds the user at the Setup Assistant complete screen until critical profiles arrive (~2–5 min). |
| **Pair certificate** | None | Skip unless you use Apple Configurator. |

**Setup Assistant customization tab:**

Hide everything that isn't business-relevant. At minimum, **hide** these panes (they cause user confusion or expose personal services on corporate hardware):

- Apple ID
- iCloud Documents and Desktop
- iCloud Storage
- Privacy
- Restore from backup / Migration from another Mac
- Siri (debate this internally — many orgs hide it)
- Screen Time
- Tap to Setup (Apple Watch)
- Display tone
- Get Started

**Keep visible:**

- Location services (or set via Configuration Profile)
- Touch ID / biometrics
- Accessibility (regulatory accessibility risk if hidden)
- Terms and conditions (if you customize)

**Department and support phone:** populate both — they appear on the **Remote Management** screen and on the **About → Device Management** pane. Use a real support phone the user can call from Setup Assistant if enrollment fails.

### 4.2 Choose the certificate protocol

Under **Token settings**, ensure **ACME** is enabled for new tokens (default since late 2025). ACME provides robust validation against unauthorized certificate issuance and is the modern replacement for SCEP in the enrollment profile.

### 4.3 Assign devices

Two assignment strategies — pick one and document it:

**Strategy A — Static group per profile (simple, recommended for <500 devices).**
Create an Entra dynamic group `macOS-Corp-All` with rule `(device.deviceOSType -eq "MacMMP") and (device.enrollmentProfileName -eq "macOS-ADE-Standard")`. Assign the profile to that group.

**Strategy B — Per-department profiles (larger orgs).**
Build per-department enrollment profiles (`macOS-ADE-Engineering`, `macOS-ADE-Finance`) and use ABM device serial filters to assign. Useful when departments need different Setup Assistant branding or app baselines.

---

## Phase 5 — Platform SSO during Setup Assistant (NEW: May 2026)

This is the headline feature of 2026 macOS management. Before May 2026, Platform SSO registration happened **after** the user reached the desktop, via Company Portal or Notification Center — a friction-heavy step that often generated tickets. Now, registration completes **during** Setup Assistant.

### 5.1 Why Platform SSO + Secure Enclave?

Platform SSO with the **Secure Enclave** authentication method gives every Mac:

- **Hardware-bound credentials.** Cryptographic keys never leave the T2/Apple Silicon Secure Enclave. Even root cannot extract them.
- **Phishing-resistant MFA.** Meets NIST AAL3 and CISA phish-resistant guidance.
- **Password-less day-to-day.** Touch ID unlocks the SSO token for Microsoft 365, Entra-protected SaaS, and Conditional Access checks.
- **Local + cloud identity unified.** A new local user account is created during enrollment that mirrors the Entra UPN.

### 5.2 Requirements

| Component | Minimum version |
| --- | --- |
| macOS | 14.0+ for Platform SSO; **macOS 26+** for "registration during ADE" |
| Intune Company Portal | **5.2604** or newer (deployed via VPP — see Phase 9) |
| Microsoft Enterprise SSO extension | Bundled with Company Portal 5.2604+ |
| ADE profile | **Modern authentication** + **Await final configuration = Yes** |

### 5.3 Build the Platform SSO settings catalog policy

Intune admin center → **Devices → macOS → Configuration → Create → New Policy** → Profile type: **Settings catalog**.

Add settings from category **Authentication → Extensible Single Sign On (Platform SSO)**:

| Setting | Value |
| --- | --- |
| **Extension Identifier** | `com.microsoft.CompanyPortalMac.ssoextension` |
| **Team Identifier** | `UBF8T346G9` |
| **Type** | Redirect |
| **URLs** | `https://login.microsoftonline.com`, `https://login.microsoft.com`, `https://sts.windows.net` |
| **Registration Token** | `{{DEVICEREGISTRATION}}` (Intune variable — Entra device registration token) |
| **Screen Locked Behavior** | Do Not Handle |
| **Authentication Method** | **UserSecureEnclaveKey** (Secure Enclave — recommended) |
| **Use Shared Device Keys** | True |
| **Enable Create User At Login** | True |
| **New User Authorization Mode** | Standard |
| **User Authorization Mode** | Standard |
| **Enable Registration During Setup** | **Enabled** |
| **Account Display Name** | `Contoso` (shown in System Settings) |

Assign to `macOS-Corp-All`.

> **Alternative authentication methods:**
> - **Password** — local password syncs with Entra password. Easier rollback path; not phish-resistant. Avoid for new deployments.
> - **Smart Card** — for orgs that have already deployed PIV/CAC + YubiKey. Niche.

### 5.4 Attach Platform SSO to the ADE profile

Intune admin center → **Devices → Enrollment → Apple → Enrollment Program Tokens** → your token → **Profiles** → your ADE profile → **Properties → Platform SSO during Setup Assistant → Edit** → select your settings catalog policy from 5.3 → **Save**.

This is the magic step that makes registration happen during Setup Assistant, not after.

### 5.5 Validate with a test device

Erase a test Mac. During Setup Assistant, you should see a **Microsoft Sign-In** pane embedded in the Apple flow. After successful sign-in, the user is prompted for Touch ID enrollment, then the Mac proceeds to **Awaiting final configuration** for 1–5 minutes, then lands on the desktop with the user already signed in to Microsoft 365.

---

## Phase 6 — Configuration profiles & security baseline

Build these as **Settings Catalog** profiles. Avoid the legacy template editor — it's deprecated and will not see new settings.

### 6.1 Minimum baseline (assign to `macOS-Corp-All`)

| Profile | Critical settings |
| --- | --- |
| `macOS-Baseline-Privacy` (PPPC) | Pre-approve **Full Disk Access** for Microsoft Defender, your EDR agent, and any backup tool. Without this, security tools silently break. |
| `macOS-Baseline-LoginWindow` | Hide "Other" user, disable guest, force network user list, screensaver after 5 min with password. |
| `macOS-Baseline-Updates` | Software updates: defer major upgrades 30 days, minor 14 days, security 0 days. Enable **automatic install** at 02:00. |
| `macOS-Baseline-Firewall` | Enable firewall, enable stealth mode, block all incoming except signed apps. |
| `macOS-Baseline-Gatekeeper` | Allow apps from **App Store and identified developers** only. |
| `macOS-Baseline-Restrictions` | Block AirDrop on corporate Wi-Fi, block Time Machine encryption keys to non-managed disks, block iCloud Keychain. |
| `macOS-Wi-Fi-Corporate` | EAP-TLS with SCEP/PKCS certificate (see 6.2). |
| `macOS-VPN-Corporate` | Always-On VPN or per-app VPN depending on architecture. |
| `macOS-Cert-RootCA` | Your internal Root CA + Issuing CA chain. **Deploy this before any cert-dependent profile.** |
| `macOS-Cert-SCEP-User` | User certificate from SCEP/NDES for Wi-Fi/VPN. |

### 6.2 Certificate strategy for Wi-Fi/VPN

If you use cert-based Wi-Fi (you should — PSK does not scale):

1. Deploy **Trusted Root** profile first (assignment: all Macs).
2. Deploy **SCEP** profile second — subject `CN={{UserName}},OU=macOS,O=Contoso`.
3. Deploy **Wi-Fi** profile third — references the SCEP profile by name.

Assign **all three to the same group** at the same time. Intune installs them in dependency order; if you stagger them, the Wi-Fi profile will fail with a "missing identity" error.

> **Pitfall:** If using PKCS over SCEP, you need the **Intune Certificate Connector** running on a Windows server with line-of-sight to your CA. SCEP via Entra-integrated NDES is simpler if you're greenfield.

---

## Phase 7 — FileVault disk encryption

FileVault is non-negotiable for any corporate Mac. Configure it via **Settings Catalog**, not the legacy Endpoint Security template — the settings catalog avoids the classic policy conflicts that have burned admins for years.

### 7.1 The FileVault settings catalog profile

Intune admin center → **Devices → macOS → Configuration → Create → New Policy** → Settings catalog.

Add from category **Full Disk Encryption (FileVault)**:

| Setting | Value | Notes |
| --- | --- | --- |
| **Enable** | True | Turn on FileVault. |
| **Defer** | True | Defer enable until user signs out (typical) or until first sign-in. |
| **Defer Don't Ask At User Logout** | False | Force the prompt. |
| **Defer Force At User Login Max Bypass Attempts** | **2** | After 2 bypasses, user is forced to encrypt on next login. |
| **Show Recovery Key** | False | **Critical** — hide the personal recovery key from the user. Intune escrows it. |
| **Use Recovery Key** | True | Generate a personal recovery key. |
| **Output Path** | (leave blank) | Recovery key escrowed to Intune, not a local file. |
| **Destination** | computer | |
| **Encrypt** | True | |

Pair this with a **second** settings catalog policy that enables **Recovery Key Rotation** every 90 days (security baseline).

### 7.2 Recovery key recovery (helpdesk SOP)

When a user forgets their password:

1. Helpdesk verifies user identity per your standard procedure.
2. Intune admin center → **Devices → All devices → [device] → Recovery Keys → Show Recovery Key**.
3. Read the key over the phone (or display in a screen-share). Audit log captures the access.

For **end-user self-service**, deploy Company Portal — users can retrieve their own recovery key from `https://portal.manage.microsoft.com` after MFA.

### 7.3 Encryption timeline expectations

- New enrollment FileVault encryption: **30–90 minutes** depending on internal SSD size and activity.
- Compliance status reporting lag: macOS reports encryption status slowly; allow **24 hours** of grace in the compliance policy (see Phase 8).

---

## Phase 8 — Compliance policies & Conditional Access

### 8.1 Compliance policy: `macOS-Compliance-Standard`

Intune admin center → **Devices → Compliance → Create policy → macOS**.

**Required settings:**

| Category | Setting | Value |
| --- | --- | --- |
| Device Health | Require System Integrity Protection | Require |
| Device Properties | Min OS version | `15.0` (track Apple's –1 major release policy) |
| Device Properties | Max OS version | (blank — let users upgrade) |
| System Security | Require password to unlock | Require |
| System Security | Simple passwords | Block |
| System Security | Minimum length | 10 |
| System Security | Min character sets | 3 |
| System Security | Password type | Alphanumeric |
| System Security | Max minutes after lock | 5 |
| System Security | Password expiration (days) | 365 (or per policy — note NIST guidance) |
| System Security | Number of previous passwords | 5 |
| System Security | Encryption of data storage | **Require** ← FileVault gate |
| System Security | Firewall | Require |
| Microsoft Defender for Endpoint | Require device to be at or under machine risk score | **Medium** |

**Actions for noncompliance:**

| Action | Schedule |
| --- | --- |
| Send email to end user | Immediately, then daily for 7 days |
| Send push notification to end user | 1 day after noncompliant |
| Mark device noncompliant | **24 hours** (the FileVault encryption grace window) |
| Retire the noncompliant device | 30 days (last resort — wipe corporate data) |

> **Pitfall:** Setting "Mark noncompliant" to **0 hours** will flag every brand-new Mac as noncompliant for the 30–90 minute FileVault window. Don't do it.

### 8.2 Conditional Access

Entra admin center → **Protection → Conditional Access → New policy**.

| Lever | Setting |
| --- | --- |
| Name | `CA-macOS-Require-Compliant` |
| Users | All users (exclude break-glass + sync accounts) |
| Cloud apps | All cloud apps |
| Conditions → Device platforms | **macOS** |
| Conditions → Client apps | Browser + Mobile/desktop apps |
| Grant | **Require device to be marked as compliant** (and optionally **Require MFA**) |
| Enable policy | Report-only **for 7 days**, then On |

**Always pilot in report-only first.** Watch sign-in logs for the device-state stamp. If you flip this to On before Intune compliance lights green on real users, you will lock everyone out.

---

## Phase 9 — App deployment (VPP, PKG, DMG)

macOS app types in Intune (2026):

| Type | Use it for | Signing required |
| --- | --- | --- |
| **macOS app (Microsoft 365)** | Office, Teams, OneDrive | None (Intune-managed) |
| **macOS app (Microsoft Edge)** | Edge browser | None |
| **iOS store app (VPP)** for macOS | Apple Configurator, Xcode, anything on the Mac App Store | None — handled by Apple |
| **macOS LOB app — managed `.pkg`** | Vendor `.pkg` installers (Zoom, Chrome via download, internal apps) | **Developer ID Installer cert required** |
| **macOS app — unmanaged `.pkg`** | Same, but no install reporting | Developer ID recommended |
| **macOS DMG app** (NEW 2026) | Vendor `.dmg` containing a single `.app` (e.g. Slack, Figma) | Developer ID Installer for managed deployment |
| **Web clip** | Bookmark/PWA shortcut on the Dock | None |

### 9.1 Day-one app baseline

Push these as **Required** to `macOS-Corp-All`:

| App | Type | Why required |
| --- | --- | --- |
| Microsoft Company Portal **5.2604+** | VPP (free) | Platform SSO extension, self-service apps |
| Microsoft Edge | Built-in Intune app | Browser baseline, Conditional Access plays nicely |
| Microsoft 365 (Word/Excel/PowerPoint/Outlook/OneNote) | Built-in Intune app | Productivity baseline |
| Microsoft Teams | Built-in Intune app | Communications |
| Microsoft Defender for Endpoint | LOB PKG (see Phase 11) | EDR + compliance signal |
| Microsoft OneDrive | Built-in Intune app | File sync, Known Folder Move |
| Your password manager | DMG or VPP | Credential hygiene |

### 9.2 Get Company Portal via VPP

1. ABM → **Apps and Books** → search "Intune Company Portal" → assign **N+50 licenses** to your location.
2. Sync VPP in Intune: **Tenant administration → Connectors and tokens → Apple VPP Tokens → Sync**. Wait 10–15 min.
3. Intune → **Apps → All apps → Add → iOS store app** → search Company Portal → choose **macOS** version → assign as **Required, user license, with VPP**.

### 9.3 LOB PKG signing

If you wrap your own apps (or repackage a vendor `.pkg` that wasn't signed):

```bash
# Sign a PKG with Developer ID Installer certificate
productsign --sign "Developer ID Installer: Contoso Inc. (TEAMID123)" \
    /path/to/unsigned.pkg \
    /path/to/signed.pkg

# Verify the signature
pkgutil --check-signature /path/to/signed.pkg
```

For unsigned vendor PKGs, prefer wrapping in a signed parent installer or convert to a managed DMG.

### 9.4 The intunebrew workflow (community)

For ~70 common third-party apps, the open-source [IntuneBrew](https://docs.intunebrew.com) project auto-fetches the latest version, packages, and uploads to Intune. Vet for your environment, but it dramatically reduces packaging toil.

---

## Phase 10 — Shell scripts & custom automation

Use shell scripts for the long tail — things no profile can express.

### 10.1 Requirements

- Devices on **macOS 12+**.
- Script must start with a valid shebang (`#!/bin/sh`, `#!/bin/bash`, `#!/usr/bin/env zsh`).
- Script size < **200 KB**.
- Macs must have the **Intune Management Agent** installed (auto-installed when the first shell script policy is assigned).

### 10.2 Typical scripts

| Use case | Frequency |
| --- | --- |
| Inventory: serial, hostname, model, OS, firmware, FileVault status → POST to your CMDB | Daily |
| Install Rosetta 2 (Apple Silicon) | Once at enrollment |
| Set computer name to `MAC-<serial>` | Once at enrollment |
| Configure SSH banner | Once |
| Enforce TimeServer / NTP | Daily |
| Rotate local admin password (LAPS-equivalent) | Daily — but prefer the [macOS LAPS](https://learn.microsoft.com/en-us/intune/intune-service/protect/macos-laps) feature now (built-in) |

See [`scripts/`](./scripts) in this repo for tested examples.

### 10.3 Deployment & monitoring

Intune admin center → **Devices → macOS → Shell scripts → Add**.

| Setting | Value |
| --- | --- |
| Run script as signed-in user | No (run as root) for system tasks |
| Hide notifications | Yes |
| Script frequency | Once / 15 min / 1 hr / 1 day / 1 week |
| Max retries if fails | 3 |

The agent checks for new/updated scripts **every 8 hours** — independent of MDM check-in. Force-sync via `sudo /Library/Intune/Microsoft\ Intune\ Agent.app/Contents/MacOS/IntuneMdmAgent` if testing.

Monitor: **Devices → macOS → Shell scripts → [script] → Device status / User status**.

---

## Phase 11 — Microsoft Defender for Endpoint

### 11.1 Onboard the connector

1. **Microsoft Defender portal** → **Settings → Endpoints → Advanced features → Microsoft Intune connection** → **On**.
2. **Intune admin center** → **Endpoint security → Microsoft Defender for Endpoint** → connect.
3. Configure **Connect macOS devices to Microsoft Defender for Endpoint** → **On**.
4. Enable **Compliance policy evaluation** → **On** (this is what flows risk score into the macOS compliance policy from Phase 8).

### 11.2 Deploy the agent

1. Download `wdav.pkg` from the Defender portal → **Settings → Endpoints → Onboarding → macOS → Mobile Device Management (Microsoft Intune)**.
2. Also download `WindowsDefenderATPOnboarding.xml` — this is the onboarding blob.
3. Intune → **Apps → macOS → Add → macOS LOB app** → upload `wdav.pkg` → assign **Required** to `macOS-Corp-All`.
4. Intune → **Devices → Configuration → Create → Templates → Custom** → upload `WindowsDefenderATPOnboarding.xml` → assign same group.

### 11.3 Pre-grant required permissions (PPPC)

Without this, Defender ships broken: macOS will block Full Disk Access, Background Tasks, and Network Filter. Push a PPPC profile that **pre-approves**:

- **Full Disk Access** for `com.microsoft.wdav` and `com.microsoft.wdav.tunnel`
- **System Extension** (`com.microsoft.wdav.epsext`, team `UBF8T346G9`, type `EndpointSecurity`)
- **Network Filter** for `com.microsoft.wdav.netext`
- **Notifications** (Banner alerts allowed) for `com.microsoft.wdav`
- **Background Services** (macOS 13+ Background Tasks Management bypass)

Microsoft publishes the exact PPPC `.mobileconfig` — convert it to settings catalog or upload as custom profile.

---

## 16. End-user enrollment experience

What a user should see when they unbox a Mac and connect to Wi-Fi (with all the above configured):

1. **Hello / language / region** screens.
2. **Wi-Fi selection** — user joins home Wi-Fi.
3. **Remote Management** screen with your **company logo, name, support phone**, and the message "Contoso will automatically configure your Mac." → **Continue**.
4. **Microsoft Sign-In pane** (embedded; not a Safari window). User enters `firstname.lastname@contoso.com` and password.
5. **MFA challenge** via Authenticator app.
6. **Touch ID enrollment** — Apple's standard pane.
7. **"Awaiting final configuration"** progress bar — 1–5 minutes. Critical profiles (FileVault, Wi-Fi, certificates) install here.
8. **Desktop appears.** Dock is populated. Microsoft 365 apps are signed in. Wi-Fi reconnects on corporate cert. Defender system extension shows as active.
9. **Background:** App installs continue (Required apps queue), FileVault encryption starts. Compliance flips green in 30–90 min.

Total user time-to-productivity: **15–25 minutes** including app downloads on a 100 Mbps connection.

---

## 17. Operations & lifecycle

### 17.1 Token renewal calendar

Build a recurring calendar entry in your team's shared calendar:

| Reminder | Action |
| --- | --- |
| 90 days before expiry | Notify Intune admin + helpdesk lead |
| 60 days before | Renew **APNs cert** — same Apple ID, same CSR file. Generate new CSR, upload to Apple, replace `.pem`. **NEVER delete and recreate** — that triggers re-enrollment of every Apple device. |
| 60 days before | Renew **ADE token** — re-download `.p7m` from ABM → upload to **existing** Intune token entry (Renew Token button). |
| 60 days before | Renew **VPP token** — re-download `.vpptoken` → **Update existing token** in Intune (do **not** create a new entry, or apps duplicate). |
| 30 days before | If still not renewed, escalate. |

### 17.2 Device offboarding

When an employee leaves:

1. **Entra admin center** → disable user. Conditional Access blocks all sessions within ~15 min (continuous access evaluation).
2. **Intune** → device → **Retire** (selectively wipes corporate data — keeps user's personal data if any).
3. **ABM** → leave device assigned to your MDM server (it's still your hardware). When the next user gets the Mac, just wipe via Apple Configurator or Erase All Content & Settings, and ADE will re-enroll the Mac to the new user.

For lost / stolen Macs:

1. **Intune** → device → **Wipe** (full erase, including local data).
2. **Intune** → device → **Lost Mode** (puts the Mac in unrecoverable activation lock state if Activation Lock for Organizations is enabled in ABM).

### 17.3 Reporting that matters

Build these saved reports (Intune admin center → **Reports**):

- macOS enrollment failures, last 30 days.
- macOS noncompliance by reason (FileVault, OS version, defender risk).
- macOS OS version distribution — to spot users falling behind major releases.
- macOS app install failures, by app.
- Recovery key escrow status — every device should have a key.

---

## 18. Troubleshooting playbook

### 18.1 Enrollment doesn't start (Mac shows generic Setup Assistant, no Remote Management screen)

| Check | Command / Location |
| --- | --- |
| Device serial is in ABM | ABM → Devices → search serial |
| Serial is assigned to *Intune — macOS* MDM server | ABM → Devices → device → MDM Server |
| Intune token has synced the device | Intune → Enrollment Program Tokens → token → Devices → search serial |
| Force sync if missing | Intune → Enrollment Program Tokens → token → **Sync** |
| Network reach to Apple | On Mac: `nc -vz albert.apple.com 443` and `nc -vz iprofiles.apple.com 443` |

If the Mac was previously activated to a personal Apple ID, you may need to:
```
sudo profiles renew -type enrollment
```
…from Terminal during Setup Assistant (Cmd+Option+Esc → Terminal). Or wipe and use **Erase All Content & Settings** (macOS 12+).

### 18.2 Platform SSO doesn't register during ADE

- Confirm Company Portal **5.2604+** is deployed as **Required** with **VPP**.
- Confirm ADE profile: **Modern auth** + **Await final configuration = Yes**.
- Confirm Platform SSO settings catalog has `Enable Registration During Setup` = **Enabled**.
- Confirm device is on **macOS 26+**.
- Log: `log show --predicate 'subsystem == "com.apple.AppSSO"' --last 1h`

### 18.3 FileVault encryption never completes

- Check power: Mac must be plugged in.
- Check FileVault state: `fdesetup status`
- Check policy conflict: ensure only **one** FileVault settings catalog policy targets the device. Endpoint Security template + Settings Catalog = conflict.
- Verify recovery key escrow: Intune → device → Properties → Recovery Keys.

### 18.4 Conditional Access blocks a compliant device

- Intune → device → Properties → confirm **Compliance = Compliant**.
- Entra → sign-in logs → find the blocked event → device details tab → confirm **Compliant = Yes**, **Managed = Yes**.
- If managed=Yes but compliant=No flows to Entra, force a compliance evaluation: on the Mac, open Company Portal → Settings → Sync.

### 18.5 ADE token sync stuck

- Check token expiry: Intune → Enrollment Program Tokens.
- Check ABM hasn't rotated the MDM server keys (someone clicked "Reset MDM Server" — this invalidates the token).
- Re-download `.p7m` and re-upload via **Renew Token** (not Create New).

---

## Appendix A — RBAC

| Role | Intune permissions | Use case |
| --- | --- | --- |
| **macOS Admin** | Full on macOS devices, configuration, compliance, apps | Day-to-day macOS admin |
| **macOS Helpdesk** | Read all, Wipe/Retire/Sync, recovery key read | Tier-1 support |
| **App Manager** | Apps full, Devices read | App packaging team |
| **Auditor** | All read, no writes | Security/compliance review |
| **Break-glass** | Global Administrator (Entra) + Intune Service Admin | Emergency only — 2 accounts, FIDO2 keys, PIM-eligible |

Use **Privileged Identity Management (PIM)** to make all admin roles **eligible** rather than active. Require MFA + justification for elevation.

---

## Appendix B — Naming conventions

A consistent naming scheme makes audit, search, and assignment dramatically easier.

| Object | Pattern | Example |
| --- | --- | --- |
| Entra dynamic group | `<platform>-<scope>-<intent>` | `macOS-Corp-All`, `macOS-Engineering-Pilot` |
| Enrollment profile | `<platform>-ADE-<persona>` | `macOS-ADE-Standard` |
| Configuration profile | `<platform>-<category>-<intent>` | `macOS-Baseline-Privacy`, `macOS-Wi-Fi-Corporate` |
| Compliance policy | `<platform>-Compliance-<tier>` | `macOS-Compliance-Standard` |
| App | `<vendor>-<name>` | `Microsoft-Edge`, `Mozilla-Firefox` |
| Shell script | `<platform>-<intent>-<v#>` | `macOS-Inventory-v3`, `macOS-SetHostname-v1` |
| Conditional Access policy | `CA-<scope>-<intent>` | `CA-macOS-Require-Compliant` |

Pin the convention in a one-pager next to your runbook. Every new admin should be able to predict the name of an object before searching for it.

---

## References

**Microsoft Learn**
- [Set up automated device enrollment (ADE) for macOS](https://learn.microsoft.com/en-us/intune/device-enrollment/apple/setup-automated-macos)
- [macOS device enrollment guide for Microsoft Intune](https://learn.microsoft.com/en-us/intune/device-enrollment/apple/guide-macos)
- [Set up a macOS ADE token in Intune](https://learn.microsoft.com/en-us/intune/device-enrollment/apple/setup-macos-token)
- [Configure Platform SSO for macOS devices](https://learn.microsoft.com/en-us/intune/device-configuration/settings-catalog/configure-platform-sso-macos)
- [Add Platform SSO policy to ADE Profile on macOS devices](https://learn.microsoft.com/en-us/intune/device-configuration/settings-catalog/configure-platform-sso-during-enrollment)
- [Encrypt macOS devices with FileVault using Intune](https://learn.microsoft.com/en-us/intune/device-configuration/endpoint-security/encrypt-filevault-macos)
- [Configure Microsoft Defender for Endpoint with Intune](https://learn.microsoft.com/en-us/intune/device-security/microsoft-defender/configure-integration)
- [Intune-based deployment for Microsoft Defender for Endpoint on macOS](https://learn.microsoft.com/en-us/defender-endpoint/mac-install-with-intune)
- [Use Shell Scripts on macOS Devices in Microsoft Intune](https://learn.microsoft.com/en-us/intune/intune-service/apps/macos-shell-scripts)
- [Add macOS Line-of-Business (LOB) Apps to Microsoft Intune](https://learn.microsoft.com/en-us/intune/app-management/deployment/add-lob-macos)
- [Manage Apple Volume-Purchased Apps](https://learn.microsoft.com/en-us/intune/app-management/deployment/manage-vpp-apple)
- [Manage macOS ADE devices and tokens in Intune](https://learn.microsoft.com/en-us/intune/device-enrollment/apple/manage-devices-tokens-macos)

**Apple**
- [Apple Business Manager User Guide](https://support.apple.com/guide/apple-business-manager/welcome/web)
- [Federated authentication with Microsoft Entra ID in Apple Business Manager](https://support.apple.com/guide/apple-business-manager/federated-authentication-microsoft-entra-axm8c1cac980/web)
- [macOS Platform Single Sign-on (PSSO) overview](https://learn.microsoft.com/en-us/entra/identity/devices/macos-psso)

**Community**
- [microsoft/intune-my-macs](https://github.com/microsoft/intune-my-macs) — Microsoft's official starter automation
- [IntuneMacAdmins.com](https://www.intunemacadmins.com/)
- [IntuneBrew documentation](https://docs.intunebrew.com)
- [Platform SSO with registration during ADE — Microsoft Community Hub](https://techcommunity.microsoft.com/blog/intunecustomersuccess/new-platform-sso-with-registration-during-automated-device-enrollment-on-macos/4519846)
- [PSSO in macOS Setup Assistant — A Deep Dive (intuneirl.com)](https://intuneirl.com/psso-just-got-smarter-platform-sso-in-macos-setup-assistant-a-deep-dive/)

---

## Contributing

Found a regression, gotcha, or 2026.x change Microsoft didn't document? Open a PR. Keep claims testable — every "do X" should map to a verifiable setting in Intune admin center.

## License

MIT — use, fork, adapt freely.
