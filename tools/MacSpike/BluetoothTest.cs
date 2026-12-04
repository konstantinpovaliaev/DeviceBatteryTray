using System.Text;
using CoreBluetooth;
using CoreFoundation;
using DeviceBatteryTray.Battery;
using Foundation;
using ObjCRuntime;

namespace DeviceBatteryTray.MacSpike;

/// <summary>
/// 6. Optional, started by the tester: a 10-second passive Bluetooth LE scan for the battery status Apple and
/// Beats earbuds broadcast, plus the paired-device list macOS keeps. Never connects to anything and never
/// writes to a device. This is the only part of the tool that may trigger the Bluetooth permission prompt.
/// </summary>
internal sealed class BluetoothTest
{
    private const double ScanSeconds = 10;
    private const double PermissionWaitSeconds = 60;

    private readonly Dictionary<string, Peripheral> peripherals = new(StringComparer.Ordinal);
    private readonly SortedDictionary<byte, int> appleTypes = new();
    private CBCentralManager? manager;
    private NSTimer? timer;
    private string authorizationBefore = "";
    private Action<string>? done;

    public bool Running => manager is not null;

    public void Start(Action<string> onDone)
    {
        if (Running)
        {
            return;
        }

        done = onDone;
        peripherals.Clear();
        appleTypes.Clear();
        authorizationBefore = CBManager.Authorization.ToString();
        manager = new CBCentralManager(DispatchQueue.MainQueue);
        manager.UpdatedState += OnState;
        manager.DiscoveredPeripheral += OnDiscovered;
        // Covers the time the tester needs to answer the permission prompt.
        timer = NSTimer.CreateScheduledTimer(PermissionWaitSeconds, _ => Finish("no scan: Bluetooth never became ready"));
    }

    private void OnState(object? sender, EventArgs e)
    {
        if (manager is null)
        {
            return;
        }

        switch (manager.State)
        {
            case CBManagerState.PoweredOn:
                timer?.Invalidate();
                var options = NSDictionary.FromObjectAndKey(NSNumber.FromBoolean(true),
                    CBCentralManager.ScanOptionAllowDuplicatesKey);
                manager.ScanForPeripherals((CBUUID[]?)null, options);
                timer = NSTimer.CreateScheduledTimer(ScanSeconds, _ => Finish(null));
                break;
            case CBManagerState.Unknown or CBManagerState.Resetting:
                break; // still starting
            default:
                Finish($"no scan: state {manager.State}");
                break;
        }
    }

    private void OnDiscovered(object? sender, CBDiscoveredPeripheralEventArgs e)
    {
        if (e.AdvertisementData?[CBAdvertisement.DataManufacturerDataKey] is not NSData data)
        {
            return;
        }

        byte[] bytes = data.ToArray();
        if (bytes.Length < 3 || bytes[0] != 0x4C || bytes[1] != 0x00)
        {
            return; // not Apple's company id
        }

        byte type = bytes[2];
        appleTypes[type] = appleTypes.GetValueOrDefault(type) + 1;
        if (type != 0x07)
        {
            return; // only proximity pairing carries the earbud battery state
        }

        string id = Redact.Tag(e.Peripheral.Identifier?.AsString());
        if (!peripherals.TryGetValue(id, out Peripheral? p))
        {
            p = new Peripheral(id);
            peripherals[id] = p;
        }

        int rssi = e.RSSI?.Int32Value ?? 127;
        p.Count++;
        if (rssi != 127)
        {
            p.MaxRssi = Math.Max(p.MaxRssi ?? int.MinValue, rssi);
        }

        p.Named |= !string.IsNullOrEmpty(e.Peripheral.Name);
        p.Length = bytes.Length;
        p.Reading = AppleProximity.Parse(bytes.AsSpan(2));
        // [2..12]: type, length, prefix, model, status, batteries, charging/case, lid counter, colour (plaintext).
        p.Plain = Convert.ToHexString(bytes, 2, Math.Min(11, bytes.Length - 2));
        // Bytes 14..16 hold exact levels on some Macs (AirBattery reads them for the owner's AirPods only).
        p.Exact = p.Named && bytes.Length >= 17 ? Convert.ToHexString(bytes, 14, 3) : null;
    }

    private void Finish(string? problem)
    {
        timer?.Invalidate();
        timer = null;
        if (manager is null)
        {
            return;
        }

        manager.StopScan();
        manager.UpdatedState -= OnState;
        manager.DiscoveredPeripheral -= OnDiscovered;
        manager = null;

        var report = new StringBuilder();
        report.AppendLine($"## 6. Bluetooth test ({DateTimeOffset.Now:HH:mm:ss})");
        report.AppendLine($"permission before: {authorizationBefore}, after: {CBManager.Authorization}");
        report.AppendLine(problem ?? $"scanned {ScanSeconds} s");
        report.AppendLine("Apple advertisements by type: " + (appleTypes.Count == 0
            ? "none"
            : string.Join(", ", appleTypes.Select(t => $"0x{t.Key:X2}: {t.Value}"))));
        foreach (Peripheral p in peripherals.Values.OrderByDescending(p => p.MaxRssi ?? int.MinValue))
        {
            AppleBudsReading? r = p.Reading;
            string reading = r is null
                ? "not parsed"
                : $"model 0x{r.Model:X4} ({r.Model}), left {r.Left?.ToString() ?? "-"}, " +
                  $"right {r.Right?.ToString() ?? "-"}, case {r.Case?.ToString() ?? "-"}, " +
                  $"charging L/R/C {r.ChargingLeft}/{r.ChargingRight}/{r.ChargingCase}";
            report.AppendLine($"- peripheral {p.Id}: {p.Count} adverts, max RSSI {p.MaxRssi?.ToString() ?? "-"}, " +
                              $"name set {p.Named}, {p.Length} bytes");
            report.AppendLine($"    {reading}");
            report.AppendLine($"    plaintext {p.Plain}" + (p.Exact is null ? "" : $", bytes 14..16 {p.Exact}"));
        }

        PairedDevices(report);
        done?.Invoke(report.ToString());
    }

    /// <summary>Paired devices as IOBluetooth reports them (public selectors only, read-only).</summary>
    private static void PairedDevices(StringBuilder report)
    {
        report.AppendLine("paired devices (IOBluetooth):");
        try
        {
            Dlfcn.dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", 0);
            IntPtr deviceClass = Class.GetHandle("IOBluetoothDevice");
            if (deviceClass == IntPtr.Zero)
            {
                report.AppendLine("- IOBluetoothDevice class not found");
                return;
            }

            IntPtr list = Native.SendIntPtr(deviceClass, Selector.GetHandle("pairedDevices"));
            NSArray? devices = list == IntPtr.Zero ? null : Runtime.GetNSObject<NSArray>(list);
            if (devices is null)
            {
                report.AppendLine("- none (null list)");
                return;
            }

            for (nuint i = 0; i < devices.Count; i++)
            {
                IntPtr device = devices.ValueAt(i);
                bool connected = Native.SendBool(device, Selector.GetHandle("isConnected"));
                string? name = Text(device, "name");
                string? address = Text(device, "addressString");
                uint cod = Native.SendUInt32(device, Selector.GetHandle("classOfDevice"));
                report.AppendLine($"- name {Redact.Tag(name)}, {Redact.AddressTag(address) ?? "no address"}, " +
                                  $"connected {connected}, class 0x{cod:X6} " +
                                  $"(major {(cod >> 8) & 0x1F}, minor {(cod >> 2) & 0x3F})");
            }

            report.AppendLine($"paired: {devices.Count}");
        }
        catch (Exception e)
        {
            report.AppendLine("- failed: " + e.GetType().Name + ": " + e.Message);
        }
    }

    private static string? Text(IntPtr device, string selector)
    {
        IntPtr value = Native.SendIntPtr(device, Selector.GetHandle(selector));
        return value == IntPtr.Zero ? null : Runtime.GetNSObject<NSString>(value)?.ToString();
    }

    private sealed class Peripheral(string id)
    {
        public string Id { get; } = id;
        public int Count { get; set; }
        public int? MaxRssi { get; set; }
        public bool Named { get; set; }
        public int Length { get; set; }
        public AppleBudsReading? Reading { get; set; }
        public string Plain { get; set; } = "";
        public string? Exact { get; set; }
    }
}
