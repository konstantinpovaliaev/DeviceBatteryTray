using System.Runtime.InteropServices;
using System.Text;
using AppKit;
using Foundation;
using GameController;
using ObjCRuntime;

namespace DeviceBatteryTray.MacSpike;

/// <summary>The read-only checks that run on every refresh. None of them sends anything to a device.</summary>
internal static class Checks
{
    private static readonly DictionaryDump PowerSourceDump = new(
        new HashSet<string>(StringComparer.Ordinal)
        {
            "Type", "Transport Type", "Accessory Category", "Part Identifier", "Current Capacity", "Max Capacity",
            "Is Charging", "Is Charged", "Is Present", "Power Source State", "Power Source ID", "Vendor ID",
            "Product ID", "Time to Empty", "Time to Full Charge", "Combined Parts",
        },
        new HashSet<string>(StringComparer.Ordinal)
        {
            "Name", "Accessory Identifier", "Group Identifier", "Hardware Serial Number", "Device Address",
        });

    private static readonly DictionaryDump RegistryDump = new(
        new HashSet<string>(StringComparer.Ordinal)
        {
            "BatteryPercent", "BatteryStatusFlags", "BatteryLevel", "Transport", "VendorID", "ProductID",
            "VendorIDSource", "PrimaryUsagePage", "PrimaryUsage", "Manufacturer", "DeviceUsagePairs",
        },
        new HashSet<string>(StringComparer.Ordinal)
        {
            "Product", "DeviceAddress", "SerialNumber", "PhysicalDeviceUniqueID", "BD_ADDR",
        });

    /// <summary>1. Accessory power sources (what `pmset -g accps` shows), read without starting any process.</summary>
    public static void AccessoryPowerSources(StringBuilder report)
    {
        report.AppendLine("## 1. Accessory power sources (IOPSCopyPowerSourcesByType(4))");
        IntPtr blob = Native.IOPSCopyPowerSourcesByType(Native.PowerSourcesForAccessories);
        if (blob == IntPtr.Zero)
        {
            report.AppendLine("no data (null)");
            return;
        }

        try
        {
            IntPtr listHandle = Native.IOPSCopyPowerSourcesList(blob);
            NSArray? list = listHandle == IntPtr.Zero ? null : Runtime.GetNSObject<NSArray>(listHandle, owns: true);
            report.AppendLine($"sources: {list?.Count ?? 0}");
            for (nuint i = 0; list is not null && i < list.Count; i++)
            {
                IntPtr description = Native.IOPSGetPowerSourceDescription(blob, list.ValueAt(i));
                if (Runtime.GetNSObject<NSDictionary>(description) is NSDictionary dictionary)
                {
                    report.AppendLine($"- source {i + 1}");
                    PowerSourceDump.Write(report, dictionary, "    ");
                }
            }
        }
        catch (Exception e)
        {
            report.AppendLine("failed: " + e.GetType().Name + ": " + e.Message);
        }
        finally
        {
            Native.CFRelease(blob);
        }
    }

    /// <summary>2. Audio devices macOS currently routes to: a candidate "connected to this Mac" signal.</summary>
    public static void AudioDevices(StringBuilder report)
    {
        report.AppendLine("## 2. Audio devices (CoreAudio)");
        try
        {
            uint[] devices = ReadArray(Native.AudioSystemObject, "dev#");
            int other = 0;
            foreach (uint device in devices)
            {
                uint transport = ReadUInt32(device, "tran") ?? 0;
                string kind = Native.FromFourCc(transport);
                if (kind is not ("blue" or "blea"))
                {
                    other++;
                    continue;
                }

                string? name = ReadString(device, "lnam");
                string? uid = ReadString(device, "uid ");
                bool alive = ReadUInt32(device, "livn") == 1;
                bool input = ReadArraySize(device, "stm#", "inpt") > 0;
                bool output = ReadArraySize(device, "stm#", "outp") > 0;
                report.AppendLine($"- transport {kind}, name {Redact.Tag(name)}, uid {Redact.Tag(uid)} " +
                                  $"{Redact.AddressTag(uid) ?? "(no address in uid)"}, alive {alive}, " +
                                  $"input {input}, output {output}");
            }

            report.AppendLine($"non-Bluetooth audio devices: {other}");
        }
        catch (Exception e)
        {
            report.AppendLine("failed: " + e.GetType().Name + ": " + e.Message);
        }
    }

    /// <summary>3. HID services in the I/O Registry, with the battery level macOS keeps for them.</summary>
    public static void Registry(StringBuilder report)
    {
        report.AppendLine("## 3. I/O Registry HID services");
        foreach (string serviceClass in new[] { "AppleDeviceManagementHIDEventService", "IOHIDDevice" })
        {
            int shown = 0;
            int skipped = 0;
            try
            {
                if (Native.IOServiceGetMatchingServices(0, Native.IOServiceMatching(serviceClass), out uint iterator) != 0)
                {
                    report.AppendLine($"{serviceClass}: lookup failed");
                    continue;
                }

                uint entry;
                while ((entry = Native.IOIteratorNext(iterator)) != 0)
                {
                    try
                    {
                        if (Native.IORegistryEntryCreateCFProperties(entry, out IntPtr properties, IntPtr.Zero, 0) != 0 ||
                            Runtime.GetNSObject<NSDictionary>(properties, owns: true) is not NSDictionary dictionary)
                        {
                            continue;
                        }

                        string transport = dictionary["Transport"]?.ToString() ?? "";
                        bool battery = dictionary["BatteryPercent"] is not null;
                        if (!battery && !transport.Contains("Bluetooth", StringComparison.OrdinalIgnoreCase))
                        {
                            skipped++; // built-in keyboards, USB devices without a battery
                            continue;
                        }

                        shown++;
                        report.AppendLine($"- {serviceClass} {shown}");
                        RegistryDump.Write(report, dictionary, "    ");
                    }
                    finally
                    {
                        Native.IOObjectRelease(entry);
                    }
                }

                Native.IOObjectRelease(iterator);
            }
            catch (Exception e)
            {
                report.AppendLine($"{serviceClass}: failed: {e.GetType().Name}: {e.Message}");
            }

            report.AppendLine($"{serviceClass}: {shown} shown, {skipped} without battery and not Bluetooth");
        }
    }

    /// <summary>4. Game controllers through the GameController framework.</summary>
    public static void Controllers(StringBuilder report)
    {
        report.AppendLine("## 4. Game controllers (GameController)");
        report.AppendLine($"app is frontmost: {NSApplication.SharedApplication.Active}, " +
                          $"ShouldMonitorBackgroundEvents: {GCController.ShouldMonitorBackgroundEvents}");
        GCController[] controllers = GCController.Controllers;
        report.AppendLine($"controllers: {controllers.Length}");
        foreach (GCController controller in controllers)
        {
            GCDeviceBattery? battery = controller.Battery;
            string level = battery is null
                ? "no battery object"
                : $"{Math.Round(battery.BatteryLevel * 100)}% {battery.BatteryState}";
            report.AppendLine($"- category {controller.ProductCategory}, name {Redact.Tag(controller.VendorName)}, " +
                              $"battery {level}");
        }
    }

    private static uint[] ReadArray(uint objectId, string selector)
    {
        var address = new Native.AudioPropertyAddress(Native.FourCc(selector), Native.FourCc("glob"), 0);
        if (Native.AudioObjectGetPropertyDataSize(objectId, ref address, 0, IntPtr.Zero, out uint size) != 0 || size == 0)
        {
            return [];
        }

        IntPtr buffer = Marshal.AllocHGlobal((int)size);
        try
        {
            if (Native.AudioObjectGetPropertyData(objectId, ref address, 0, IntPtr.Zero, ref size, buffer) != 0)
            {
                return [];
            }

            var result = new int[size / sizeof(uint)];
            Marshal.Copy(buffer, result, 0, result.Length);
            return result.Select(v => unchecked((uint)v)).ToArray();
        }
        finally
        {
            Marshal.FreeHGlobal(buffer);
        }
    }

    private static uint ReadArraySize(uint objectId, string selector, string scope)
    {
        var address = new Native.AudioPropertyAddress(Native.FourCc(selector), Native.FourCc(scope), 0);
        return Native.AudioObjectGetPropertyDataSize(objectId, ref address, 0, IntPtr.Zero, out uint size) == 0 ? size : 0;
    }

    private static uint? ReadUInt32(uint objectId, string selector)
    {
        var address = new Native.AudioPropertyAddress(Native.FourCc(selector), Native.FourCc("glob"), 0);
        uint size = sizeof(uint);
        IntPtr buffer = Marshal.AllocHGlobal(sizeof(uint));
        try
        {
            return Native.AudioObjectGetPropertyData(objectId, ref address, 0, IntPtr.Zero, ref size, buffer) == 0
                ? unchecked((uint)Marshal.ReadInt32(buffer))
                : null;
        }
        finally
        {
            Marshal.FreeHGlobal(buffer);
        }
    }

    /// <summary>Reads a CFString property; the caller owns the returned reference.</summary>
    private static string? ReadString(uint objectId, string selector)
    {
        var address = new Native.AudioPropertyAddress(Native.FourCc(selector), Native.FourCc("glob"), 0);
        uint size = (uint)IntPtr.Size;
        IntPtr buffer = Marshal.AllocHGlobal(IntPtr.Size);
        try
        {
            if (Native.AudioObjectGetPropertyData(objectId, ref address, 0, IntPtr.Zero, ref size, buffer) != 0)
            {
                return null;
            }

            IntPtr text = Marshal.ReadIntPtr(buffer);
            return text == IntPtr.Zero ? null : Runtime.GetNSObject<NSString>(text, owns: true)?.ToString();
        }
        finally
        {
            Marshal.FreeHGlobal(buffer);
        }
    }
}
