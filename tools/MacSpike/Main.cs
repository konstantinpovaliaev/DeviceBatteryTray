using System.Runtime.InteropServices;
using System.Text;
using AppKit;
using CoreGraphics;
using Foundation;
using ObjCRuntime;

namespace DeviceBatteryTray.MacSpike;

internal static class Program
{
    private static AppDelegate? appDelegate; // NSApplication holds its delegate weakly

    private static void Main()
    {
        NSApplication.Init();
        NSApplication app = NSApplication.SharedApplication;
        app.ActivationPolicy = NSApplicationActivationPolicy.Regular;
        appDelegate = new AppDelegate();
        app.Delegate = appDelegate;
        app.Run();
    }
}

/// <summary>One window: buttons on top, the report below. The tester copies the report into a GitHub issue.</summary>
internal sealed class AppDelegate : NSApplicationDelegate
{
    private const string Instructions =
        """
        How to use (details: tools/MacSpike/README.md in the repository)
        1. Connect your wireless devices to this Mac as you normally use them, then press Refresh.
        2. If you have AirPods or Beats: take them out of the case, press Refresh; put them back with the lid
           open, press Refresh; close the lid, wait a minute, press Refresh.
        3. Press "Refresh in 15 s" and switch to another app until the report updates.
        4. Optional: Bluetooth test, Notification test, Login item test. macOS may ask for permission.
        5. Press "Copy report" and paste it into a new "Device report" issue.
        The report contains no names, serial numbers or addresses: they are replaced by tags like #1a2b3c4d
        that change on every run.
        """;

    private readonly NotifyWatch notifyWatch = new();
    private readonly BluetoothTest bluetooth = new();
    private readonly List<string> extras = [];
    private NSWindow? window;
    private NSTextView? text;
    private string report = "";
    private NSTimer? delayed;

    public override void DidFinishLaunching(NSNotification notification)
    {
        NSApplication.SharedApplication.MainMenu = BuildMenu();
        window = BuildWindow();
        window.Center();
        window.MakeKeyAndOrderFront(this);
        if (OperatingSystem.IsMacOSVersionAtLeast(14))
        {
            NSApplication.SharedApplication.Activate();
        }
        else
        {
            NSApplication.SharedApplication.ActivateIgnoringOtherApps(true);
        }

        NSTimer.CreateRepeatingScheduledTimer(1, _ => notifyWatch.Poll());
        Refresh("start");
    }

    public override bool ApplicationShouldTerminateAfterLastWindowClosed(NSApplication sender) => true;

    private void Refresh(string trigger)
    {
        var builder = new StringBuilder();
        builder.AppendLine("# DeviceBatteryTray Mac Check report");
        builder.AppendLine($"tool {Info("CFBundleShortVersionString")} ({Info("CFBundleIdentifier")}), " +
                           $"{NSProcessInfo.ProcessInfo.OperatingSystemVersionString}, " +
                           $"{RuntimeInformation.ProcessArchitecture}, " +
                           $"sandbox {Environment.GetEnvironmentVariable("APP_SANDBOX_CONTAINER_ID") is not null}");
        builder.AppendLine($"refreshed {DateTimeOffset.Now:HH:mm:ss} ({trigger})");
        builder.AppendLine();
        foreach (Action<StringBuilder> check in new Action<StringBuilder>[]
                 {
                     Checks.AccessoryPowerSources, Checks.AudioDevices, Checks.Registry, Checks.Controllers,
                     notifyWatch.Write,
                 })
        {
            try
            {
                check(builder);
            }
            catch (Exception e)
            {
                builder.AppendLine("failed: " + e.GetType().Name + ": " + e.Message);
            }

            builder.AppendLine();
        }

        foreach (string extra in extras)
        {
            builder.AppendLine(extra);
        }

        report = builder.ToString();
        Show(Instructions + "\n" + report);
    }

    private void RefreshLater()
    {
        delayed?.Invalidate();
        Show("Switch to another app now. The report refreshes in 15 seconds.\n\n" + report);
        delayed = NSTimer.CreateScheduledTimer(15, _ =>
        {
            delayed = null;
            Refresh("15 s timer, app " + (NSApplication.SharedApplication.Active ? "frontmost" : "in background"));
        });
    }

    private void StartBluetooth()
    {
        if (bluetooth.Running)
        {
            return;
        }

        Show("Bluetooth test running (up to a minute if macOS asks for permission)...\n\n" + report);
        bluetooth.Start(result =>
        {
            extras.Add(result);
            Refresh("after Bluetooth test");
        });
    }

    private void StartNotification() =>
        SystemTests.Notification(result =>
        {
            extras.Add(result);
            Refresh("after notification test");
        });

    private void StartLoginItem()
    {
        extras.Add(SystemTests.LoginItem());
        Refresh("after login item test");
    }

    private void CopyReport()
    {
        NSPasteboard pasteboard = NSPasteboard.GeneralPasteboard;
        pasteboard.ClearContents();
        pasteboard.SetStringForType("```text\n" + report + "```\n", "public.utf8-plain-text");
    }

    private void Show(string value)
    {
        if (text is not null)
        {
            text.Value = value;
        }
    }

    private static string Info(string key) =>
        NSBundle.MainBundle.InfoDictionary?[key]?.ToString() ?? "?";

    private static NSMenu BuildMenu()
    {
        var menu = new NSMenu();
        var appMenu = new NSMenu();
        appMenu.AddItem(new NSMenuItem("Quit Mac Check", "q",
            (_, _) => NSApplication.SharedApplication.Terminate(NSApplication.SharedApplication)));
        menu.AddItem(new NSMenuItem { Submenu = appMenu });

        var editMenu = new NSMenu("Edit");
        editMenu.AddItem(new NSMenuItem("Copy", new Selector("copy:"), "c"));
        editMenu.AddItem(new NSMenuItem("Select All", new Selector("selectAll:"), "a"));
        menu.AddItem(new NSMenuItem("Edit") { Submenu = editMenu });
        return menu;
    }

    private NSWindow BuildWindow()
    {
        var frame = new CGRect(0, 0, 960, 720);
        var result = new NSWindow(frame,
            NSWindowStyle.Titled | NSWindowStyle.Closable | NSWindowStyle.Miniaturizable | NSWindowStyle.Resizable,
            NSBackingStore.Buffered, false)
        {
            Title = Info("CFBundleName"),
        };

        NSView content = result.ContentView!;
        CGRect bounds = content.Bounds;
        const int bar = 44;

        var buttons = new NSStackView(new CGRect(12, bounds.Height - bar + 6, bounds.Width - 24, 32))
        {
            Orientation = NSUserInterfaceLayoutOrientation.Horizontal,
            Spacing = 8,
            AutoresizingMask = NSViewResizingMask.WidthSizable | NSViewResizingMask.MinYMargin,
        };
        buttons.AddArrangedSubview(NSButton.CreateButton("Refresh", () => Refresh("button")));
        buttons.AddArrangedSubview(NSButton.CreateButton("Refresh in 15 s", RefreshLater));
        buttons.AddArrangedSubview(NSButton.CreateButton("Bluetooth test…", StartBluetooth));
        buttons.AddArrangedSubview(NSButton.CreateButton("Notification test", StartNotification));
        buttons.AddArrangedSubview(NSButton.CreateButton("Login item test", StartLoginItem));
        buttons.AddArrangedSubview(NSButton.CreateButton("Copy report", CopyReport));
        content.AddSubview(buttons);

        var scroll = new NSScrollView(new CGRect(0, 0, bounds.Width, bounds.Height - bar))
        {
            HasVerticalScroller = true,
            AutoresizingMask = NSViewResizingMask.WidthSizable | NSViewResizingMask.HeightSizable,
        };
        CGSize size = scroll.ContentSize;
        text = new NSTextView(new CGRect(0, 0, size.Width, size.Height))
        {
            Editable = false,
            Selectable = true,
            RichText = false,
            VerticallyResizable = true,
            HorizontallyResizable = false,
            MinSize = new CGSize(0, size.Height),
            MaxSize = new CGSize(float.MaxValue, float.MaxValue),
            AutoresizingMask = NSViewResizingMask.WidthSizable,
            Font = NSFont.FromFontName("Menlo", 12) ?? NSFont.UserFixedPitchFontOfSize(12)!,
        };
        text.TextContainer!.WidthTracksTextView = true;
        scroll.DocumentView = text;
        content.AddSubview(scroll);
        return result;
    }
}
