# MacCheck: hardware check for macOS testers

DeviceBatteryTray is coming to macOS. Before the app is written, **MacCheck** finds out what macOS reports
about the battery of headphones, keyboards, mice and game controllers on real Macs. You install it and keep
using your Mac; it records by itself. About five minutes of your attention in total.

Requirements: macOS 14 or later, Apple silicon or Intel.

## What it does and does not do

- Two copies run side by side: **MacCheck** and **MacCheck Sandbox** (the same checks inside the App Sandbox).
- Each records what macOS lists for your devices: battery levels, charging, device type, connection.
  Names, serial numbers and addresses are replaced by random tags before anything is stored.
- It sends nothing to your devices, and makes no network connection. The report leaves your Mac only when you
  paste it into a GitHub issue or an email yourself.
- At first launch it asks to send notifications and turns on **Open at login**, so that it keeps recording
  after a restart. **Finish test** turns that off and deletes the recording.
- Only if your AirPods or Beats show no level in macOS, MacCheck (not the Sandbox copy) asks once whether it
  may listen to Bluetooth for 10 seconds. You can say no.

## Steps

1. Download `MacCheck-….zip` from the link you were given (a GitHub Actions run: sign in to GitHub, open the
   run, **Artifacts**) and double-click it.
2. In Finder, open the unpacked `MacCheck` folder and drag **MacCheck** and **MacCheck Sandbox** out of it,
   one by one, straight into **Applications** (not the whole folder). Open them only from there. An app that
   macOS does not see as moved by you runs from a read-only copy, and the update test cannot replace it;
   MacCheck then asks you to move it.
3. Open **MacCheck**. macOS blocks it the first time because it is not notarized by Apple: open
   **System Settings → Privacy & Security**, click **Open Anyway** and confirm. Do the same for
   **MacCheck Sandbox**.
4. In each copy, read the welcome note and allow notifications. macOS asks quietly: a banner in the top
   right corner (or in Notification Center) with **Allow**, easy to miss. Afterwards check
   **System Settings → Notifications → MacCheck** (and **MacCheck Sandbox**): **Allow notifications** should be
   on; turn it on there if it is not.
5. Use your Mac as usual for a day: put AirPods in and out of the case, close the lid, use your Magic Keyboard
   or Mouse, connect other headphones if you have them.
6. After 24 hours a notification (or a dot next to the stethoscope icon in the menu bar) says the report is
   ready. In each copy choose **Send report…**: the report is copied and a new GitHub issue opens. Paste it
   into the field named after that copy, then submit. Without a GitHub account, close the page and paste each
   report into an email to the person who sent you the link instead (one copy at a time: the second report
   replaces the first on the clipboard). Add your Mac model and the devices you connected.
7. Only after the reports are sent: in each copy choose **Finish test**, then move both apps to the Trash.

If you are given a newer build, send the reports of the old one first: the newer build starts a new test and
deletes the old recording at its first launch, also when the old apps were moved to the Trash without
**Finish test** (macOS keeps an app's data after the app is deleted).

## Optional

- **Test game controllers:** if you have a controller (Xbox, DualSense, Switch Pro), turn this on in the menu
  with the controller connected, use it as usual for at least 15 minutes (MacCheck may stay in the
  background), then answer the question in the menu: did anything change on the controller (lights,
  vibration)?
- **Test an update** (in MacCheck): both copies quit, are replaced by a newer build carried inside them, and
  start again. Answer any macOS prompt as you would for a real update, then the one question MacCheck asks.
  MacCheck first checks that both copies can be replaced and changes nothing if not; it then tells you what
  to do.

Questions or problems: open an issue, add a comment to your report, or reply to the email.
