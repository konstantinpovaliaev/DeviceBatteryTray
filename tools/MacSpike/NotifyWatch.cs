using System.Text;

namespace DeviceBatteryTray.MacSpike;

/// <summary>
/// 5. Counts the notify(3) posts macOS makes when accessory power sources change. If they fire, the real app can
/// wait for them instead of re-reading on a timer. Only registers for checks; never posts anything.
/// </summary>
internal sealed class NotifyWatch
{
    private static readonly string[] Keys =
    [
        "com.apple.system.accpowersources.source",
        "com.apple.system.accpowersources.attach",
        "com.apple.system.accpowersources.timeremaining",
    ];

    private readonly DateTimeOffset started = DateTimeOffset.Now;
    private readonly int?[] tokens = new int?[Keys.Length];
    private readonly int[] counts = new int[Keys.Length];
    private readonly DateTimeOffset?[] last = new DateTimeOffset?[Keys.Length];
    private readonly uint[] errors = new uint[Keys.Length];

    public NotifyWatch()
    {
        for (int i = 0; i < Keys.Length; i++)
        {
            errors[i] = Native.notify_register_check(Keys[i], out int token);
            if (errors[i] == 0)
            {
                tokens[i] = token;
                Native.notify_check(token, out _); // the first check always reports a change
            }
        }
    }

    /// <summary>Called once a second from the main run loop.</summary>
    public void Poll()
    {
        for (int i = 0; i < Keys.Length; i++)
        {
            if (tokens[i] is int token && Native.notify_check(token, out int changed) == 0 && changed != 0)
            {
                counts[i]++;
                last[i] = DateTimeOffset.Now;
            }
        }
    }

    public void Write(StringBuilder report)
    {
        int seconds = (int)(DateTimeOffset.Now - started).TotalSeconds;
        report.AppendLine($"## 5. Power-source notifications (notify(3)), watched for {seconds} s");
        for (int i = 0; i < Keys.Length; i++)
        {
            string state = tokens[i] is null
                ? $"register failed ({errors[i]})"
                : $"{counts[i]} changes" + (last[i] is DateTimeOffset at
                    ? $", last {(int)(DateTimeOffset.Now - at).TotalSeconds} s ago"
                    : "");
            report.AppendLine($"- {Keys[i]}: {state}");
        }
    }
}
