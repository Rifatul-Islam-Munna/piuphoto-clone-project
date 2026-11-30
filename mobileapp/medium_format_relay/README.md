# Hasselblad / Phase One live transfer

This optional **desktop relay** is for these two brands only. It is not a new native Phocus/IQP camera driver and does not require a change to the mobile backend. Use it only if direct USB PTP cannot receive a physical test shot.

## Setup

1. Connect the camera to the computer using the official vendor tethering software:
   - Hasselblad: Phocus, with its Capture Destination / Export New Images Automatically feature. Prefer a dedicated **export output** folder with JPG for fast sharing (or 3FR/FFF when the app's downstream RAW support is confirmed).
   - Phase One: Capture One, choose a dedicated session Capture folder (IIQ), or a separate automated JPEG export folder if available.
2. On the Android/iOS phone, open AirPix's Wireless camera > FTP receiving mode in the intended album. Keep the receiver open. Note its LAN IP, port, username and password.
3. Connect the computer and phone to the same trusted local network. Do not expose the FTP port to the Internet (FTP is unencrypted).
4. From `mobileapp`, run the relay using Node.js 18+ and curl with FTP support. On PowerShell:
   ```powershell
   $env:AIRPIX_FTP_PASSWORD = Read-Host "AirPix FTP password" -MaskInput
   node medium_format_relay/relay.mjs --brand hasselblad --folder "D:\Tether\Exports" --host 192.168.1.20 --port 2121 --user YOUR_AIRPIX_USER
   ```
   Substitute the actual phone address, port and user shown in AirPix. Use `--brand phase-one` for Phase One.
5. Wait for "Watching", then take a photo on the camera. The vendor program receives the capture; the relay waits for the file to stabilize, copies it to a temporary file, and transfers it via FTP using an exact size declaration. The existing mobile receiver stages the complete file and adds it to the upload queue. Verify the first received photo before continuing.
6. Ctrl+C to stop the relay. Clear the password environment variable (PowerShell: `Remove-Item Env:AIRPIX_FTP_PASSWORD`).

Use a dedicated folder containing completed exports, not a temporary/work-in-progress folder. Only top-level supported still-image files are read. Files present when the relay starts are skipped unless `--include-existing` is explicitly supplied. The relay never modifies or deletes source photographs. It sends one file at a time and retries unacknowledged transfers; the mobile FTP receiver deduplicates identical path/content during the same FTP session. After restarting the relay, previously existing files are skipped again; use `--include-existing` if recovering missed files, preferably with a dedicated recovery folder. Deduplication is session-scoped, not a persistent cross-session delivery journal. `--once` performs a single stability-checked pass; use with `--include-existing` for a one-time test. The phone receiver limits files to 1 GiB. Sending a RAW file does not guarantee downstream RAW processing/preview; JPEG is the recommended delivery format until validated.

## Protocol evidence

- [Hasselblad Phocus Mobile](https://www.hasselblad.com/phocus/phocus-mobile-2/) offers selected direct USB mobile connections, but no verified public mobile USB tether API was found.
- [Phocus manual](https://cdn.hasselblad.com/phocus/Phocus_UserManual_EN.pdf), Export New Images Automatically, documents a capture/output folder workflow.
- [Phase One CameraSDK](https://www.phaseone.com/resources-support-2/developer/sdk/) supports Windows/Linux; its proprietary [IQP](https://developer.phaseone.com/sdk/docs/4_connection/index.html) is not standard PTP.
- [Phase One iPad tethering](https://support.phaseone.com/knowledgebase/article/KA-01377/en-us) documents network tethering for IQ4, not direct USB tethering.
- [libgphoto2](https://github.com/gphoto/libgphoto2) does not supply a verified Phocus or IQP mobile driver.

The mobile direct-PTP path never opens Mass Storage or proprietary IQP/Phocus interfaces. A read-only test-shot probe is not a substitute for a native vendor driver, and hardware testing is necessary.
