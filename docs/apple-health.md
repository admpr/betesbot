# Workouts and carbohydrates

The private diary reads workouts and dietary carbohydrates from Apple Health on this iPhone. The demo never requests Health access. BetesBot has no direct account connection to a workout or food app.

## Set up the sources

- **Liftag** — In your profile, choose **Health Sync → Save workouts**. In Slovak, look for **Synchronizácia zdravia → Ukladať tréningy**. Allow Liftag to write workouts. Check that a completed session appears in Health. Older sessions may be absent.
- **Kalorické Tabuľky** — In [Prepojené aplikácie](https://d4f.freshdesk.com/sk/support/solutions/articles/22000292744-ak%C3%A9-aplik%C3%A1cie-je-mo%C5%BEn%C3%A9-prepoji%C5%A5-s-kalorick%C3%BDmi-tabu%C4%BEkami-), choose **Apple Zdravie** and allow writing carbohydrates (**Sacharidy**). The [publisher confirms nutrient sharing](https://d4f.freshdesk.com/sk/support/solutions/articles/22000296739-pren%C3%A1%C5%A1a-aplik%C3%A1cia-%C3%BAdaje-do-m%C3%B4jho-zariadenia-alebo-hodiniek-). Individual food names and exact times eaten may be unavailable.

## Connect BetesBot

1. From **Diary**, open Settings using the sliders. If necessary, choose **Open private diary**. Choose **Data sources → Apple Health**.
2. Select the initial history period and tap **Review Apple Health data**. Allow reading workouts and carbohydrates. Review the counts and source names. All readable sources in these categories are included.
3. **Sync on open** adds history and checks for changes when the private diary becomes active. **Import once** saves only new records from this review. Neither option changes Apple Health.

**Sync now** checks without leaving the app. **Stop syncing** keeps saved entries. To change the initial period, stop syncing and review a new period. Erasing the private diary also removes its sync settings.

If data is missing, check the source app’s write access and BetesBot’s read access under **Health → Profile → Apps**. [Apple explains how to check the sources](https://support.apple.com/sk-sk/108779) for a category. HealthKit [keeps denied read permission private](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data), so an empty result alone cannot confirm a denial. The last check time describes the query, not the age of the records.

## How updates work

Each foreground check reads the [changes since the last saved query](https://developer.apple.com/documentation/healthkit/hkanchoredobjectquerydescriptor) for both categories. The diary saves its records and both query anchors together. There is no background polling. Switching diaries, stopping sync or erasing the diary prevents late responses from being applied.

- Repeat samples keep one copy. When a provider uses a stable sync identifier, a replacement can update the same diary entry even if its Health UUID changes. Separate apps may record the same workout under distinct identifiers.
- Explicit deletions remove untouched, unlinked imports. Local corrections and linked meals are retained. Empty queries never erase history.
- Full calendar-day totals stay separate from food entries. Other carb samples show their saved time until the person confirms when they ate. Imports never create injection reminders.

[HealthSyncTests](../ios/BetesBotTests/Imports/HealthSyncTests.swift) and the [UI flow](../ios/BetesBotUITests/DiaryFlowTests.swift) use synthetic records. The test service is excluded from release builds.
