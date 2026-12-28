# Pinto Cam

A wedding disposable-camera web app prototype for Pinto Studio.

## Current prototype
- Responsive mobile-first camera interface.
- Uses the device camera through browser permission (HTTPS required).
- Front/back camera switching.
- Five live capture filters, flash overlay, shutter sound.
- 20-shot counter for the current browser session.
- Thai / English interface toggle.

## Important: prototype limitations
This first milestone does **not** upload images to cloud storage yet. Captures are held temporarily in page memory and are lost when the page is closed or refreshed. The 20-shot counter is also client-side only and is not secure against clearing browser data or switching browsers/devices.

## Production architecture (next milestone)
- Supabase database: events, guest device sessions, photo records.
- Supabase Storage: private event photo storage.
- Server-side/RPC quota reservation to enforce 20 successful uploads per device per event.
- Signed or authenticated upload flow; no service-role key in the browser.
- Couple dashboard with event-owner authentication, gallery, download and event close controls.
- QR codes point to a unique event URL.

## Deploy
This project is intended to be deployed as a separate Cloudflare Pages project using this repository and the `pinto-cam-prototype` branch, with `pinto-cam` as the root directory. Do not change the existing Wedding Planner deployment.
