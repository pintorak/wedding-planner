# Pinto Snap

A disposable-film-style wedding guest camera for Pinto Studio.

## Current implementation
- Mobile-first camera UI with Thai and English.
- Front/back camera switching, five capture filters, flash overlay, shutter sound, and date stamp.
- Guest room is opened with a unique event URL: `?event=<event-uuid>`.
- Guest device token is stored per event in browser local storage; only a hash is stored in Supabase.
- Photos are captured as JPEG and uploaded immediately to a private Supabase Storage bucket using short-lived signed upload tokens.
- Server-side reservation logic serializes quota checks and limits each browser token to 20 completed or active uploads per event. Expired/failed reservations can be released. This is not hardware-level identity: clearing site data or switching browsers creates a new token, so a strict physical-device limit would need a stronger guest identity or verification step.
- Supabase Edge Function: `pinto-snap-api`.
- Storage bucket: `pinto-snap-photos` (private).

## Supabase project
- Project: `pinto-snap`
- Region: `ap-southeast-1` (Singapore)
- Project URL: `https://hzzfickquncldubnwcmd.supabase.co`
- The browser uses only the publishable key. Secret keys remain inside the Edge Function runtime.

## Database
- `snap_events`: wedding rooms and owner.
- `snap_guest_devices`: per-event browser device token hashes.
- `snap_photos`: completed photo records.
- `snap_upload_reservations`: atomic quota reservations and upload state.
- RLS is enabled. Owner policies scope event, device, photo, and reservation records to the authenticated event owner.
- Quota RPC functions are executable only by `service_role`.

## Remaining before production
- Couple dashboard added at `dashboard.html`: email/password sign-up and sign-in, create wedding rooms, open/close uploads, view guest photos through short-lived signed URLs, and generate/download QR codes. Couple actions are scoped by RLS and the gallery Edge Function verifies the signed-in owner.
- End-to-end browser test on iPhone and Android over HTTPS, including email confirmation settings and signed photo downloads.
- Retry UX for network interruption and stale reservations cleanup.
- Add production deployment as a separate Cloudflare Pages project using this repository and the `pinto-cam-prototype` branch, with `pinto-cam` as the root directory. Do not change the existing Wedding Planner deployment.

## Important limitation
The guest camera upload flow and backend are connected, but couples do not yet have a dashboard to create an event or obtain its QR code. Do not share an event link with guests until the dashboard and end-to-end tests are complete.
