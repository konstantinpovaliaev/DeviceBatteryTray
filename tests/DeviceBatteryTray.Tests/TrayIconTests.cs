using DeviceBatteryTray.Native;
using DeviceBatteryTray.Ui;

namespace DeviceBatteryTray.Tests;

/// <summary>
/// TrayIcon against a simulated notification area, including Shell_NotifyIconW's timeout behaviour
/// (returns FALSE, but the call is still carried out). A device must never end up with two icons.
/// </summary>
[TestClass]
public sealed class TrayIconTests
{
    private static readonly IntPtr Window = new(0x1234);
    private static readonly Guid IconGuid = new("0b5c1a52-7f0e-5d6a-9c1e-3a4b5c6d7e8f");

    [TestMethod]
    public void AddsOneIconByGuid()
    {
        var tray = new FakeTray();
        using var icon = new TrayIcon(Window, 1, IconGuid, tray.Call);

        icon.Update(IntPtr.Zero, "Keychron K2: 80%");
        icon.Update(IntPtr.Zero, "Keychron K2: 79%");

        CollectionAssert.AreEquivalent(new[] { FakeTray.GuidKey(IconGuid) }, tray.Icons.Keys);
        Assert.AreEqual("Keychron K2: 79%", tray.Icons[FakeTray.GuidKey(IconGuid)]);
    }

    [TestMethod]
    public void GuidAddThatTimesOutButLandsIsKept()
    {
        var tray = new FakeTray();
        tray.TimeOuts.Enqueue(Win32.NIM_ADD);
        using var icon = new TrayIcon(Window, 1, IconGuid, tray.Call);

        icon.Update(IntPtr.Zero, "JLab JBuds Party: 20%");
        icon.Update(IntPtr.Zero, "JLab JBuds Party: 10%");

        CollectionAssert.AreEquivalent(new[] { FakeTray.GuidKey(IconGuid) }, tray.Icons.Keys);
        Assert.AreEqual("JLab JBuds Party: 10%", tray.Icons[FakeTray.GuidKey(IconGuid)]);
    }

    [TestMethod]
    public void GuidAddAndCheckBothTimingOutLeaveOnlyThePlainIdIcon()
    {
        // The case behind the duplicates seen in 1.3.0: the GUID icon landed late, and a plain-id copy was added too.
        var tray = new FakeTray();
        tray.TimeOuts.Enqueue(Win32.NIM_ADD);
        tray.TimeOuts.Enqueue(Win32.NIM_MODIFY);
        using var icon = new TrayIcon(Window, 1, IconGuid, tray.Call);

        icon.Update(IntPtr.Zero, "JLab JBuds Party: 20%");
        icon.Update(IntPtr.Zero, "JLab JBuds Party: 10%");

        CollectionAssert.AreEquivalent(new[] { FakeTray.PlainKey(1) }, tray.Icons.Keys);
        Assert.AreEqual("JLab JBuds Party: 10%", tray.Icons[FakeTray.PlainKey(1)]);
    }

    [TestMethod]
    public void RefusedGuidFallsBackToPlainId()
    {
        var tray = new FakeTray { RefuseGuids = true };
        using var icon = new TrayIcon(Window, 1, IconGuid, tray.Call);

        icon.Update(IntPtr.Zero, "Keychron K2: 80%");
        icon.Update(IntPtr.Zero, "Keychron K2: 79%");

        CollectionAssert.AreEquivalent(new[] { FakeTray.PlainKey(1) }, tray.Icons.Keys);
        Assert.AreEqual("Keychron K2: 79%", tray.Icons[FakeTray.PlainKey(1)]);
    }

    [TestMethod]
    public void UpdateThatTimesOutDoesNotDuplicate()
    {
        var tray = new FakeTray();
        using var icon = new TrayIcon(Window, 1, IconGuid, tray.Call);
        icon.Update(IntPtr.Zero, "JLab JBuds Party: 20%");

        tray.TimeOuts.Enqueue(Win32.NIM_MODIFY);
        tray.TimeOuts.Enqueue(Win32.NIM_ADD);
        tray.TimeOuts.Enqueue(Win32.NIM_MODIFY);
        icon.Update(IntPtr.Zero, "JLab JBuds Party: 15%");
        Assert.AreEqual(1, tray.Icons.Count);

        icon.Update(IntPtr.Zero, "JLab JBuds Party: 10%");
        Assert.AreEqual(1, tray.Icons.Count);
        Assert.AreEqual("JLab JBuds Party: 10%", tray.Icons.Values.Single());
    }

    [TestMethod]
    public void PlainIdIconIsReplacedWhenTheGuidWorksAgain()
    {
        var tray = new FakeTray { RefuseGuids = true };
        using var icon = new TrayIcon(Window, 1, IconGuid, tray.Call);
        icon.Update(IntPtr.Zero, "Keychron K2: 80%");

        tray.RefuseGuids = false;
        tray.Icons.Clear(); // Explorer restarted
        icon.Recreate();

        CollectionAssert.AreEquivalent(new[] { FakeTray.GuidKey(IconGuid) }, tray.Icons.Keys);
    }

    [TestMethod]
    public void RecreateKeepsOneIcon()
    {
        var tray = new FakeTray();
        using var icon = new TrayIcon(Window, 1, IconGuid, tray.Call);
        icon.Update(IntPtr.Zero, "Keychron K2: 80%");

        icon.Recreate(); // TaskbarCreated without the old icons gone (e.g. a DPI change)

        Assert.AreEqual(1, tray.Icons.Count);
    }

    [TestMethod]
    public void DisposeRemovesEveryCopy()
    {
        var tray = new FakeTray();
        tray.TimeOuts.Enqueue(Win32.NIM_ADD);
        tray.TimeOuts.Enqueue(Win32.NIM_MODIFY);
        var icon = new TrayIcon(Window, 1, IconGuid, tray.Call);
        icon.Update(IntPtr.Zero, "JLab JBuds Party: 20%");

        icon.Dispose();

        Assert.AreEqual(0, tray.Icons.Count);
    }

    /// <summary>A notification area: icons by identity (GUID, or window + id) with their tooltips.</summary>
    private sealed class FakeTray
    {
        public Dictionary<string, string> Icons { get; } = new(StringComparer.Ordinal);

        /// <summary>Next GUID calls that time out: carried out, but FALSE is returned (one entry per call, in order).</summary>
        public Queue<uint> TimeOuts { get; } = new();

        /// <summary>Windows refuses the GUID (e.g. registered to another executable).</summary>
        public bool RefuseGuids { get; set; }

        public static string GuidKey(Guid guid) => "guid:" + guid;

        public static string PlainKey(uint id) => $"id:{Window}:{id}";

        public bool Call(uint message, ref NotifyIconData data)
        {
            bool guid = (data.uFlags & Win32.NIF_GUID) != 0;
            string key = guid ? GuidKey(data.guidItem) : PlainKey(data.uID);
            bool result = Apply(message, guid, key, data);

            if (guid && TimeOuts.TryPeek(out uint next) && next == message)
            {
                TimeOuts.Dequeue();
                return false;
            }

            return result;
        }

        private bool Apply(uint message, bool guid, string key, NotifyIconData data)
        {
            switch (message)
            {
                case Win32.NIM_ADD:
                    if ((guid && RefuseGuids) || Icons.ContainsKey(key))
                    {
                        return false;
                    }

                    Icons[key] = data.szTip;
                    return true;
                case Win32.NIM_MODIFY:
                    if (!Icons.ContainsKey(key))
                    {
                        return false;
                    }

                    if ((data.uFlags & Win32.NIF_TIP) != 0)
                    {
                        Icons[key] = data.szTip;
                    }

                    return true;
                case Win32.NIM_DELETE:
                    return Icons.Remove(key);
                default:
                    return Icons.ContainsKey(key);
            }
        }
    }
}
