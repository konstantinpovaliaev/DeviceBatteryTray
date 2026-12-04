# Mac Check: help bring DeviceBatteryTray to macOS

DeviceBatteryTray runs on Windows today. Before the macOS version is written, this small test app finds out
which battery readings a real Mac gives for real devices: AirPods, Beats, Magic Keyboard / Mouse / Trackpad,
game controllers, other Bluetooth headphones. Nobody on the project has a Mac yet, so your report decides
what the macOS version can do.

The app only reads what macOS already knows. It does not connect to devices, write to them, or use the
network. It is not the tray app and is never released; it exists only for these reports.

## What you need

- A Mac with macOS 13 Ventura or later (Apple silicon or Intel).
- The wireless devices you use with it. Any mix is useful; AirPods and Beats are the most wanted.
- About ten minutes.

## Get the app

1. Open the latest successful **Build** run of the pull request that links here (Actions tab), scroll to
   **Artifacts**, and download `DeviceBatteryTray-MacCheck-…`. You need to be signed in to GitHub.
2. Unzip it. Inside are `MacCheck.zip`, `MacCheckSandbox.zip` and `SHA256SUMS.txt`. Unzip both: you get
   **DeviceBatteryTray Mac Check** and **DeviceBatteryTray Mac Check (Sandbox)**.
3. The apps are signed ad hoc, not by an Apple developer account, so macOS blocks them the first time.
   Open the app once, close the warning, then go to **System Settings > Privacy & Security**, scroll down,
   and click **Open Anyway** next to the app's name. On macOS 13 and 14 you can also right-click the app and
   choose **Open**.

## Run it

Run **DeviceBatteryTray Mac Check** first, then **DeviceBatteryTray Mac Check (Sandbox)** the same way:
the second one checks what still works inside the App Sandbox. The window shows the steps:

1. Connect your devices as you normally use them and press **Refresh**.
2. AirPods or Beats: take them out of the case and press **Refresh**; put them back with the lid open and
   press **Refresh**; close the lid, wait a minute, press **Refresh**. Add a short note on what you did.
3. Press **Refresh in 15 s** and switch to another app until the report updates.
4. Optional tests. Each asks macOS for something once:
   - **Bluetooth test…** listens for 10 seconds to the battery status AirPods and Beats broadcast. macOS
     asks for Bluetooth permission; allowing or denying is both a useful answer.
   - **Notification test** asks for notification permission and shows one test banner. Write in the issue
     whether you saw it.
   - **Login item test** adds the app to *Open at Login* and removes it again at once. macOS may show a
     "Background item added" notice.
5. Press **Copy report** and paste it into a new issue with the **Device report** form. Choose macOS as the
   operating system. One issue per app (normal and Sandbox) is easiest to read.

## Privacy

Device names, serial numbers, Bluetooth addresses and identifiers never appear in the report. They are
replaced by short tags such as `#1a2b3c4d`, which are the same within one report (so readings from
different sources can be matched) but change on every run. Values that are not on the app's allowlist are
listed by key name only. Please still read the report before you post it.

## Clean up

Quit the app and move both apps to the Bin. To remove the permissions they asked for, see **System Settings
> Privacy & Security > Bluetooth** and **System Settings > Notifications**.

## For developers

Built by the `mac-check` job in `.github/workflows/build.yml` on a macOS runner (the macOS workload cannot
build on Windows):

```sh
dotnet workload install macos --version 10.0.404
dotnet build tools/MacSpike/MacSpike.csproj -c Release                  # normal app
dotnet build tools/MacSpike/MacSpike.csproj -c Release -p:Sandbox=true  # App Sandbox variant
```

The project is not part of `DeviceBatteryTray.slnx`. It links `src/DeviceBatteryTray/Battery/AppleProximity.cs`
unchanged, so the Bluetooth test also shows whether the Windows parser reads macOS advertisements correctly.
