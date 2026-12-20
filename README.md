# Yuta Pay

Profess0rPay gateway-r SMS companion app. Premium white-blue animated UI.

## Features
- QR scan / manual 10-digit pairing code diye gateway connect
- bKash, Nagad, Rocket shoho 21 provider-er payment SMS auto forward
- Offline queue: net na thakle SMS jome thake, net ashle auto send
- Background monitoring, phone restart-e auto start, heartbeat online status
- Pending payment approve/reject, SMS history, stored/used/error stats

## Build
`.github/workflows/android.yml` commit korlei GitHub Actions APK banabe
(artifact: `yuta-pay-release-apk`).

## Use
1. Gateway admin panel > Devices theke QR / pairing code nao
2. App-e QR scan koro ba URL + admin path + code boshao
3. SMS permission dao, Monitoring ON rakho
