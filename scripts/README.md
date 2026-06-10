# Shell scripts

Tested examples for Intune macOS shell-script deployment.

| Script | Purpose | Frequency | Run as |
| --- | --- | --- | --- |
| `set-hostname.sh` | Sets ComputerName/HostName/LocalHostName to `MAC-<serial>` | Once at enrollment | root |
| `install-rosetta.sh` | Installs Rosetta 2 silently on Apple Silicon | Once at enrollment | root |
| `inventory-report.sh` | Posts inventory to a CMDB endpoint | Daily | root |
| `check-filevault.sh` | Custom compliance JSON for FileVault status | On compliance check | root |

## Deployment

Intune admin center → **Devices → macOS → Shell scripts → Add**. Upload the `.sh`, set frequency and retry count, assign to your Mac group.

Constraints: must start with a valid shebang, size < 200 KB, target macOS 12+. Intune Management Agent must be installed (auto-installed on first script assignment).
