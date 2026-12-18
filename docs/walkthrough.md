# Rehearsing the breakfast demo

Use **Demo** for the entire presentation. All examples below are fictional. The app opens on the seventh morning, ready for the judge’s answer.

## Begin with the photo

1. Tap **Settings → Demo controls → Start from the photo → Reset demo**. This resets only fictional records. The entry at 09:30 is already in the food log.
2. Tap **Review breakfast photo**. The image shows two jars. Choose **One jar** and **Confirm one meal**. The other jar is for tomorrow. The 48 g comes from the saved recipe and the matching food entry.
3. Review both records, then choose **Link as one meal**. Open the linked meal at any time to inspect the two sources or undo the match.
4. Tap **Add 08:00 workout**. The app waits for glucose history. Tap **Import glucose history** and the breakfast question appears.

<p>
  <img src="images/photo.jpg" width="32%" alt="One of the two staged breakfast jars selected for the meal">
  <img src="images/match.jpg" width="32%" alt="Reviewing the meal photo and the matching imported food entry">
  <img src="images/diary.jpg" width="32%" alt="After importing glucose history, the diary asks for the actual time eaten">
</p>

## Give the judge the choice

Ask whether the person ate before the gym, after the gym, or cannot remember. The workout ran from 08:00 to 09:00. The same LibreView fixture supplies every answer. A positive change means the recorded value rose over the two-hour window.

| Answer | Readings in mmol/L | Change | Breakfast first, median | Workout first, median |
| --- | --- | --- | --- | --- |
| First six mornings | Three per group | — | +0.8 | +1.4 |
| 07:45, 15 minutes before | 5.6 → 7.8 | +2.2 | +1.4 | +1.4 |
| 09:20, 20 minutes after | 6.7 → 7.1 | +0.4 | +0.8 | +1.0 |
| I’m not sure | Meal kept, morning excluded | — | +0.8 | +1.4 |

Pick **Other time** to enter a different time or type a phrase such as “15 minutes before training”. Review the interpreted answer and confirm. **Change my answer** lets the judge try another case without changing the trace. An unknown time closes that check-in. The app retains the meal and never infers an eating time from the glucose curve.

## Show the evidence

- Open a median to see the sorted changes. The first six changes are +0.4, +0.8 and +2.0 for breakfast first, and +0.6, +1.4 and +1.8 for workout first. The difference is descriptive. These records cannot establish causation.
- Tap **Review visit note**. The draft uses the current comparison and identifies excluded mornings. Edit it or add a question. **Save draft** keeps it on the phone.
- Tap **Settings → Demo controls → Sync an eighth morning**. Open **History** in Insights to see why the assistant waited, asked for a time and revised the result.
- Before the two medians match, try **Assistant → Show me a morning that doesn’t fit**. Open its record to see why it counted.

<p>
  <img src="images/comparison.jpg" width="32%" alt="The comparison after the 07:45 answer">
  <img src="images/visit-note.jpg" width="32%" alt="Editable visit note for the fictional diary">
  <img src="images/history.jpg" width="32%" alt="How the saved question responded to each new piece of evidence">
</p>

## Optional range colors

Open the glucose chart and tap the palette. Choose **Use demo values**, then **Review readings**. The range is only an example. The review counts recorded readings, excludes conflicting timestamps and reports gaps. It does not estimate time spent in range. To reset, open the palette again and choose **Turn off range review**.

In the private diary, use **Settings → Chart colors** to enter your own agreed limits. The colors only describe saved readings. They have no effect on the comparison, notifications or sensor alarms. **Use neutral colors** removes them.

## Present the integration accurately

The standalone app runs the replay locally. The saved question and calculations work without a cloud service. For a live teammate handoff, follow [the one-time reply instructions](demo-reply.md). A proposed time always needs confirmation on the phone. Claim the external voice or agent integration only after demonstrating it live.

See the [event notes](hackathon.md) for prize and submission requirements.
