using System.Text;
using AppKit;
using Foundation;
using ServiceManagement;
using UserNotifications;

namespace DeviceBatteryTray.MacSpike;

/// <summary>
/// 7–8. Optional, started by the tester: do notifications and "open at login" work for an ad-hoc signed app
/// (and inside the sandbox)? Results arrive on any thread; callers get them on the main thread.
/// </summary>
internal static class SystemTests
{
    private static readonly ForegroundPresenter Presenter = new();

    public static void Notification(Action<string> done)
    {
        UNUserNotificationCenter center = UNUserNotificationCenter.Current;
        center.Delegate = Presenter;
        var report = new StringBuilder();
        report.AppendLine($"## 7. Notification test ({DateTimeOffset.Now:HH:mm:ss})");

        void Finish(string line)
        {
            report.AppendLine(line);
            NSApplication.SharedApplication.InvokeOnMainThread(() => done(report.ToString()));
        }

        center.GetNotificationSettings(before =>
        {
            report.AppendLine($"permission before: {before.AuthorizationStatus}");
            center.RequestAuthorization(UNAuthorizationOptions.Alert, (granted, error) =>
            {
                report.AppendLine($"granted: {granted}{Error(error)}");
                if (!granted)
                {
                    Finish("no notification sent");
                    return;
                }

                var content = new UNMutableNotificationContent
                {
                    Title = "DeviceBatteryTray Mac Check",
                    Body = "Test notification. If you can read this, notifications work.",
                };
                var request = UNNotificationRequest.FromIdentifier("maccheck-test", content, null);
                center.AddNotificationRequest(request, addError =>
                    Finish(addError is null
                        ? "sent: please write in the issue whether a banner appeared"
                        : "send failed" + Error(addError)));
            });
        });
    }

    /// <summary>Registers the app as a login item and removes it again at once; reports every status.</summary>
    public static string LoginItem()
    {
        var report = new StringBuilder();
        report.AppendLine($"## 8. Login item test ({DateTimeOffset.Now:HH:mm:ss})");
        try
        {
            SMAppService service = SMAppService.MainApp;
            report.AppendLine($"status before: {service.Status}");
            bool registered = service.Register(out NSError? error);
            report.AppendLine($"register: {registered}{Error(error)}, status: {service.Status}");
            bool unregistered = service.Unregister(out error);
            report.AppendLine($"unregister: {unregistered}{Error(error)}, status after: {service.Status}");
        }
        catch (Exception e)
        {
            report.AppendLine("failed: " + e.GetType().Name + ": " + e.Message);
        }

        return report.ToString();
    }

    private static string Error(NSError? error) => error is null ? "" : $" (error {error.Domain} {error.Code})";

    /// <summary>Shows the banner even while the tool is the frontmost app.</summary>
    private sealed class ForegroundPresenter : UNUserNotificationCenterDelegate
    {
        public override void WillPresentNotification(UNUserNotificationCenter center, UNNotification notification,
            Action<UNNotificationPresentationOptions> completionHandler) =>
            completionHandler(UNNotificationPresentationOptions.Banner | UNNotificationPresentationOptions.List);
    }
}
