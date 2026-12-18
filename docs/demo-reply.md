# Returning a fictional voice answer to BetesBot

The iPhone app accepts a one-time link from a teammate’s demo. A link can fill in the seventh breakfast check-in for review. Only the person holding the phone can save a change.

## For the person running the demo

1. Start in **Demo diary**. If the check-in has already been answered, tap **Settings → Demo controls → Reset to check-in → Reset demo**. This only replaces the fictional diary.
2. Tap **Settings → Demo controls → Receive a demo reply**. Copy the eight-character code. Switch to the other app on this iPhone, leaving this screen open.
3. Use a fictional breakfast and a consenting participant. In the voice demo, read back the final time and wait for confirmation. If the participant corrects themselves, discard the earlier answer.
4. Open the link below on this same iPhone. Check the timeline, change the answer if needed, then confirm. Leaving the review without confirming keeps the diary unchanged.

## For the voice teammate

Build an ordinary tappable link in your demo’s interface. Substitute the current code and **one** final answer.

```text
betesbot://demo/breakfast?v=1&code=ABCDEFGH&answer=0745
```

| Field | Accepted value |
| --- | --- |
| `v` | `1` |
| `code` | Exact code visible on the iPhone |
| `answer` | Four ASCII digits in local 24-hour time or the literal `unknown` |

For the fictional 08:00–09:00 workout, 15 minutes before is `0745` and 20 minutes after is `0920`. Use `unknown` only if the participant confirms they cannot remember. For ambiguity, ask again before making a link. Send no free text, transcript, credentials, health records or extra fields.

If exactly one simulator is booted, try the following with the code currently shown.

```sh
xcrun simctl openurl booted 'betesbot://demo/breakfast?v=1&code=ABCDEFGH&answer=0920'
```

The code is valid for up to ten minutes, for one proposed answer. Replacing it, closing the invitation, resetting the demo or restarting the app invalidates it. A paused or changed question also invalidates the response. A rejected or dismissed reply cannot change the comparison. If a browser blocks a custom link, return to **Settings → Demo controls → Answer check-in** and enter the final answer manually.

The code helps pair screens. It does not authenticate a caller. Custom URL schemes are visible to the operating system and can be registered by other apps. This route is limited to fictional data. BetesBot starts no call, sends no request and has no access to the teammate’s server. A successful link test verifies the iPhone portion only. Demonstrate a real end-to-end Mazed call separately before claiming the voice integration.
