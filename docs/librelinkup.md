# LibreLinkUp in the private diary

BetesBot can read a shared glucose profile while the private diary is open. This experimental connection is unofficial. It depends on internet access and can miss or delay readings. Use the original glucose monitoring system for alarms and treatment decisions.

## First check sharing in Abbott’s apps

**Žiadne pripojenie** means the follower account has no connected profile. Registering an account alone does not start sharing.

1. In the original **FreeStyle LibreLink** app, open **Pripojené aplikácie → LibreLinkUp → SPRAVOVAŤ**. Choose the option to add a connection.
2. Invite the exact email registered in **LibreLinkUp**. Verify the recipient before sending, as this shares health information.
3. Reopen **LibreLinkUp** under that email, tap **Prijať** on the invitation and check that your own graph appears. If the invitation is missing, compare the account email with the invitation and check internet access in both apps.

The sensor stays paired with LibreLink. This flow needs no Libre Data Share code. See [Abbott’s Slovak sharing guide](https://www.freestyle.abbott/sk-sk/products/apps-and-data-sharing/libre-linkup.html).

## Connecting BetesBot

[Abbott’s Slovak terms](https://files.libreview.io/files/documents/sk-SK/LLU_EULA_2026-07-30.html) restrict automated access under *Zakázané použitia*. An invitation permits viewing in LibreLinkUp. Only enable the BetesBot connection with separate authorization for automated access. Otherwise use **Data sources → LibreView CSV** to review and import an export locally.

1. In **Diary**, tap the sliders and choose **Open private diary**. Choose **Data sources** on the empty diary or in Settings.
2. Choose **LibreLinkUp** and enter the invited follower account on the phone. Confirm authorization and tap **Find my profile**.
3. Verify your profile and tap **Connect my readings**. Only connect your own profile. The first successful fetch returns to today’s diary.

The phone checks about once a minute while the private diary is in the foreground. An update can repeat an older measurement. The diary shows the age of the measurement. Trend arrows require an unambiguous current reading and a successful check, both less than five minutes old. That interval is a display rule. It has no clinical meaning.

| What you see | What to check |
| --- | --- |
| Waiting for readings or Delayed | Check for a newer measurement in LibreLinkUp. A graph point alone cannot supply a current trend. |
| Updates paused | Open the connection for the cause. Network outages trigger progressively longer waits. A rate limit pauses refresh for 15 minutes. |
| Sign in again | Confirm the invitation is still active and finish any account steps in the official app. Reconnect the same profile. |
| Saved | The reading is stored history. A saved time never becomes the time of a new check. |

## Where data goes

- The iPhone signs in directly with Abbott over HTTPS. The client permits a single regional handoff among predefined European hosts. It rejects HTTP redirects and unsupported account steps. BetesBot has no relay server.
- BetesBot discards the password after sign-in. After profile confirmation it stores the session and selected profile ID in this device’s Keychain, accessible only when unlocked. The diary contains readings, a random reference and a one-way profile check. It excludes the password, session token, raw account identifiers and follower names.
- Repeated graph windows merge by measurement time and value. The client skips flagged HI/LO values and never presents the last historical point as a current measurement. Missing history can remain missing.
- Open **Data sources → LibreLinkUp → Disconnect** to stop updates and remove the saved sign-in. Existing readings stay in the diary and keep it bound to the same profile. **Erase private diary** also deletes private entries, notes and imports. Neither action revokes sharing within Abbott’s apps.

## Review without personal data

Run the [project tests](../README.md#build-and-verify). The [network tests](../ios/BetesBotTests/LibreClient) use injected responses. [Diary tests](../ios/BetesBotTests/Libre) cover profile isolation, session expiry, overlapping windows, interrupted updates and local storage. In [DiaryFlowTests](../ios/BetesBotUITests/DiaryFlowTests.swift), run `testFollowerIsPrivateAndCanDisconnect` and `testDelayedFollowerDoesNotShowTrend` to see the connection with fictional readings. These UI tests replace the service and Keychain in memory. The fixture is excluded from release builds.

The [client](../ios/BetesBot/LibreClient) follows a community-documented v4 protocol, including examples in [Nightscout Connect](https://github.com/nightscout/nightscout-connect/blob/main/lib/sources/librelinkup.js). Abbott can change the protocol or deny access. The synthetic checks do not establish compatibility with a live Slovak account or Abbott approval.
