<img src="ios/Artwork/BetesBot.svg" width="72" height="72" alt="BetesBot">

# BetesBot

**Breakfast was logged at 09:30. When was it eaten?**

BetesBot is an iPhone diary for people with type 1 diabetes. It brings meals, workouts and glucose history together. When the time a person ate could change a comparison, the assistant asks. Every answer can be traced back to the original records.

<p>
  <img src="docs/images/01-Diary.png" width="19%" alt="Diary showing glucose history, a breakfast saved at 09:30, a workout at 08:00 and the question: Did you eat before or after the gym?">
  <img src="docs/images/02-Quick-Entry.png" width="19%" alt="Quick entry open over the diary with buttons for insulin, meal, workout and carbohydrates">
  <img src="docs/images/03-Assistant-Exception.png" width="19%" alt="Assistant in local mode explaining that a breakfast-first morning rose by +2.0 mmol/L, above the other group's median of +1.4">
  <img src="docs/images/04-Breakfast-Evidence.png" width="19%" alt="Diary entry for overnight oats at 07:45 with the two-hour interval on the original trace, from 5.5 to 7.5 mmol/L">
  <img src="docs/images/05-Training-Comparison.png" width="19%" alt="Insights comparing median changes: breakfast first +0.8 and workout first +1.4 mmol/L, with 6 mornings included and 1 left out">
</p>

### Screen recording

<a href="docs/videos/ScreenRecording_12-18-2026%2018-28-56_1.MP4">
  <img src="docs/videos/preview.jpg" width="240" alt="Log insulin form with 2 units of Demo insulin and the current time. Open the 26-second iPhone screen recording.">
</a>

[Watch the 26-second recording on iPhone](docs/videos/ScreenRecording_12-18-2026%2018-28-56_1.MP4): a LibreLink reading, a quick insulin entry, the diary timeline and the Assistant chat bar.

## Try it in a minute

Open [BetesBot.xcodeproj](ios/BetesBot.xcodeproj) in Xcode. Choose the **BetesBot** scheme and an iPhone simulator, then press **Run**. The first launch opens a fictional diary. No account, health permissions, network connection or API key is needed for the replay.

1. Tap **Did you eat before or after the gym?** Choose **07:45** and confirm. The highlighted readings run from 07:45 to 09:45. Both group medians are now +1.4 mmol/L.
2. Tap **Change my answer** and choose **09:20**. The same sensor trace now supplies a different pair of readings. Open **Review visit note** to see the revised draft.
3. For the full story, tap **Settings → Demo controls → Start from the photo → Reset demo**. [Follow the walkthrough](docs/walkthrough.md) to link one jar of oats, add the workout, import history and review a late sync.

Tap the glucose card to inspect any recorded point. The palette button enables optional colors for a chosen range. Labels and VoiceOver distinguish readings below, within and above that range. Private mode starts with no limits.

## What runs on the phone

- **Diary** records meals, reusable portions, workouts, glucose and confirmed injections. Open an entry to see its source and corrections. Optional reminders check the log without assuming an injection was missed.
- **Assistant** answers supported questions with local diary tools. On supported iPhones, Apple’s on-device language model can route unfamiliar wording to a read-only view. Calculations and write confirmations stay in the app.
- **Insights** compares one saved breakfast and portion before or after morning workouts. Open either median to inspect its calculation. Review exclusions, pause the question or prepare a visit note.
- **Private diary** is available in **Settings → Open private diary**. Add a LibreView file or connect a source under **Data sources**. Local files use iOS file protection and are excluded from backup.
- **[Apple Health](docs/apple-health.md)** brings workouts and carbohydrates into the diary. Review 7, 30 or 90 days and choose **Sync on open** or **Import once**. BetesBot never writes to Health.
- **[LibreLinkUp](docs/librelinkup.md)** is an optional, unofficial source for the private diary. With permission for automated access, BetesBot can check for recent readings about once a minute while the private diary is open. The app shows the measurement time and hides stale trends. The replay uses no account.

## Optional demo connection

For a longer presentation, choose **Settings → Present 30 days**. **Show my Libre trace today** uses the linked private account for a separate, visible graph. Use **Use only sample data** when the audience should see no real readings. The previous 30 days contain fictional meals, workouts, injection logs and glucose curves. No fictional records are written to the private diary or Health. End the presentation in Settings to restore the previous diary.

Open **Settings → Demo controls → Connect AI** with a code from the [demo backend](backend/README.md). The assistant can then use OpenAI or Grok for questions about the fictional records. Try “Why was today’s breakfast left out?” The provider appears on each cloud reply. A failed request falls back to local tools.

The [Grok Bot routine](docs/grok-bot.md) can separately review a changed comparison through MCP. The [voice reply link](docs/demo-reply.md) lets a teammate’s demo propose a meal time for review. Only the person holding the phone can confirm a change.

Chat shares a limited fictional summary, typed questions and recent cloud exchanges. Separately, a presenter can opt in to share a fresh Libre reading with the connected Grok Bot. The Bot owner may see or retain it. Keep personal details out of demo chat. Switching to the private diary disconnects the session. Camera and library selections and the [staged photo](ios/Artwork/README.md) are processed on the phone.

Readings can be delayed or missing. Use the original glucose monitoring system for alarms and treatment decisions. BetesBot offers no emergency monitoring, predictions or dosing advice.

## Build and verify

The minimum deployment target is **iOS 18**. The project uses Apple frameworks and has no external package installation step. Development used Xcode 27.2 and iOS 26.3 simulators. On a physical phone, select your development team, keep the HealthKit capability and use development signing. Team settings and signing materials stay out of version control.

```sh
xcodebuild -project ios/BetesBot.xcodeproj -scheme BetesBot \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -parallel-testing-enabled NO test
```

Choose an installed simulator name if yours differs. The [unit tests](ios/BetesBotTests) use synthetic fixtures. The [UI tests](ios/BetesBotUITests/DiaryFlowTests.swift) use an isolated in-memory diary.

## Grok Bot template setup

The shared [BetesBot Grok Bot template](https://x.ai/bot/_8YnTirhfQ7tjpiuRh-aI) includes the bot profile, medical guardrails, the `mazed` skill, the **BetesBot Demo Breakfast Review Webhook** routine, and connector notes.

Public templates exclude secrets, custom MCP connections, and local files. After importing the template:

1. **BetesBot demo MCP connector** (for the breakfast-review flow): add a custom remote HTTPS MCP server pointing to `https://betesbot-vienna-975057.fly.dev/mcp` with the `Authorization` Bearer header from the backend owner (exposes `get_breakfast_comparison` and `submit_review`).
2. **Webhook wiring** (only if the backend should wake your copy of the bot): enable the imported **BetesBot Demo Breakfast Review Webhook** routine and provide its generated webhook URL and key to the backend.
3. **Mazed MCP + API key** (for building or running Diabetologist voice/video calls): connect the Mazed MCP server with your own `MAZED_API_KEY` and attach a voice/video channel, or test the live [Mazed video room](https://meet.mazed.ai/betesbot-diabetologist-video-room-88nv) directly.
4. **Demo data** (optional): local files from `/workspace/betesbot-demo/` are not bundled; ask the bot to generate sample logs or point it at your own data.

## Review the implementation

| Area | Start here |
| --- | --- |
| Cloud chat and Grok Bot | [Phone](ios/BetesBot/DemoAI), [server](backend/server.mjs), [read-only tools](backend/chat.mjs), [MCP](backend/bot.mjs) |
| Synthetic records and expected outcomes | [DemoDiary](ios/BetesBot/Data/DemoDiary.swift) |
| Comparisons and follow-up decisions | [BreakfastComparison](ios/BetesBot/Data/BreakfastComparison.swift) and [BreakfastReview](ios/BetesBot/Data/BreakfastReview.swift) |
| Timing and corrections | [TimingScreen](ios/BetesBot/Assistant/TimingScreen.swift) and [MealTimeProposal](ios/BetesBot/Assistant/MealTimeProposal.swift) |
| Read-only import handling | [LibreView](ios/BetesBot/Imports/LibreViewReader.swift), [Apple Health](ios/BetesBot/Imports/AppleHealthReader.swift) and [sync](ios/BetesBot/Imports/HealthSync.swift) |
| Follower updates and privacy | [Client](ios/BetesBot/LibreClient), [session and diary](ios/BetesBot/Libre) and [synthetic test guide](docs/librelinkup.md) |
| Local persistence and reminders | [DiaryStorage](ios/BetesBot/Data/DiaryStorage.swift) and [LogChecks](ios/BetesBot/Data/LogChecks.swift) |
| Event requirements and entry decisions | [Grok Build Vienna](docs/hackathon.md) |

Use `git log --first-parent --oneline main` for the feature merges and `git log --graph --oneline --all` for the individual commits.
