# iCloud Sync

**Settings → General → iPhone → Publish to iCloud** shares this Mac’s usage with
[Cairn for iPhone](ios-app.md). It is off by default.

While it’s on, this Mac keeps one record in Cairn’s private CloudKit database, inside your own iCloud
account. The record is rewritten after every refresh pass, about every five minutes. Turning it off
deletes the record. If the delete fails (offline, say), Cairn remembers it and tries again after each
refresh, even after a relaunch, and Settings says so until it succeeds.

The Mac only writes its own record. It never reads other Macs’ records, and nothing from iCloud changes
what the Mac shows.

## What the record holds

- **Snapshot** (`cairn.snapshot.v1`): the dashboard as it reads now, in your saved order. Each provider,
  each account’s name and plan, and each metric you haven’t hidden, with its amount used and left, its
  limit, its reset time and window, whether it’s pinned or burning fast, and any notice that Priority’s
  Needs Attention would show. It also carries the Display settings the phone follows: Show Usage As,
  Reset Times, Warning, Critical, Pace Marks, Burning Fast, and Use It or Lose It.
- **History** (`cairn.history.v1`): what each account’s provider reported per day, such as spend or
  tokens, in the provider’s own time zone. Only accounts whose provider reports daily usage appear.
  The phone counts a day once that day has started in the provider’s zone, including when the phone’s
  calendar is still on the previous date, and it leaves out a day that has not started. A second copy
  of the same Mac whose timestamp is more than a day ahead of the phone does not replace a copy that
  agrees with the phone. A record that carries only a snapshot, or only history, still uses the field
  it has. A field that is present but unreadable is what raises the update notice.

The record never contains a credential, a token, an API key, a request, or a provider response. It does include account names, which can be sign-in email addresses, and this Mac's name. A random
device ID in this Mac’s Application Support folder names the record, so the Mac keeps updating the same
one after a preferences reset.

## Signing

CloudKit needs the iCloud entitlements and the provisioning profile that grants the container embedded in
the app. A build without them still runs, and Settings explains why it can’t publish.

| Build | Bundle ID | Container | Environment |
| --- | --- | --- | --- |
| Development (`script/build_and_run.sh`) | `com.alexmchadwick.cairn.dev` | `iCloud.com.alexmchadwick.cairn.dev` | Development |
| Release (`script/release.sh`) | `com.alexmchadwick.cairn` | `iCloud.com.alexmchadwick.cairn` | Production |

The entitlements templates are `script/Cairn.dev.icloud.entitlements.plist` and
`script/Cairn.release.icloud.entitlements.plist`. `script/render_icloud_entitlements.sh` fills in the team
(`CAIRN_TEAM_ID`, 832J6JB4V7 by default) and checks that the profile grants the container and belongs
to that team.

```sh
CAIRN_ICLOUD_PROFILE=~/Downloads/Cairn_Dev.provisionprofile ./script/build_and_run.sh
```

Set `CAIRN_ICLOUD_PROFILE` to a `MAC_APP_DEVELOPMENT` profile for the dev build, or a Developer ID
profile for `script/release.sh`. Without it, both scripts sign exactly as before.

CloudKit creates the `CairnUsage` zone, the `DeviceUsage` record type, and its `snapshot` and `history`
fields the first time a development build writes, in the Development environment only. Before the first
release that publishes, use **Deploy Schema Changes** in the CloudKit Console for
`iCloud.com.alexmchadwick.cairn`.

To inspect what a dev build wrote:

```sh
xcrun cktool query-records \
  --container-id iCloud.com.alexmchadwick.cairn.dev \
  --environment development --database-type private \
  --zone-name CairnUsage --record-type DeviceUsage
```
