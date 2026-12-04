using System.Runtime.InteropServices;

namespace DeviceBatteryTray.MacSpike;

/// <summary>Native calls of the check tool. Every function only reads; frameworks are loaded by absolute path.</summary>
internal static class Native
{
    private const string IOKit = "/System/Library/Frameworks/IOKit.framework/IOKit";
    private const string CoreFoundation = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation";
    private const string CoreAudio = "/System/Library/Frameworks/CoreAudio.framework/CoreAudio";
    private const string LibSystem = "/usr/lib/libSystem.dylib";
    private const string LibObjC = "/usr/lib/libobjc.dylib";

    // IOKit power sources. kIOPSSourceForAccessories = 4 (IOPowerSourcesPrivate.h); the list and description
    // functions are public (IOPowerSources.h).
    public const int PowerSourcesForAccessories = 4;

    [DllImport(IOKit)]
    public static extern IntPtr IOPSCopyPowerSourcesByType(int type);

    [DllImport(IOKit)]
    public static extern IntPtr IOPSCopyPowerSourcesList(IntPtr blob);

    [DllImport(IOKit)]
    public static extern IntPtr IOPSGetPowerSourceDescription(IntPtr blob, IntPtr powerSource);

    // IOKit registry (read-only).
    [DllImport(IOKit)]
    public static extern IntPtr IOServiceMatching([MarshalAs(UnmanagedType.LPUTF8Str)] string name);

    /// <summary>Consumes <paramref name="matching"/>. mainPort 0 = kIOMainPortDefault.</summary>
    [DllImport(IOKit)]
    public static extern int IOServiceGetMatchingServices(uint mainPort, IntPtr matching, out uint iterator);

    [DllImport(IOKit)]
    public static extern uint IOIteratorNext(uint iterator);

    [DllImport(IOKit)]
    public static extern int IOObjectRelease(uint item);

    [DllImport(IOKit)]
    public static extern int IORegistryEntryCreateCFProperties(uint entry, out IntPtr properties, IntPtr allocator,
        uint options);

    [DllImport(CoreFoundation)]
    public static extern void CFRelease(IntPtr item);

    // CoreAudio device list (no microphone access: only device properties are read).
    [StructLayout(LayoutKind.Sequential)]
    public struct AudioPropertyAddress(uint selector, uint scope, uint element)
    {
        public uint Selector = selector;
        public uint Scope = scope;
        public uint Element = element;
    }

    public const uint AudioSystemObject = 1;

    [DllImport(CoreAudio)]
    public static extern int AudioObjectGetPropertyDataSize(uint objectId, ref AudioPropertyAddress address,
        uint qualifierSize, IntPtr qualifier, out uint size);

    [DllImport(CoreAudio)]
    public static extern int AudioObjectGetPropertyData(uint objectId, ref AudioPropertyAddress address,
        uint qualifierSize, IntPtr qualifier, ref uint size, IntPtr data);

    public static uint FourCc(string code) =>
        ((uint)code[0] << 24) | ((uint)code[1] << 16) | ((uint)code[2] << 8) | code[3];

    public static string FromFourCc(uint value) => new(
    [
        (char)((value >> 24) & 0xFF), (char)((value >> 16) & 0xFF), (char)((value >> 8) & 0xFF), (char)(value & 0xFF),
    ]);

    // notify(3): change counters for the accessory power-source notifications.
    [DllImport(LibSystem)]
    public static extern uint notify_register_check([MarshalAs(UnmanagedType.LPUTF8Str)] string name, out int token);

    [DllImport(LibSystem)]
    public static extern uint notify_check(int token, out int changed);

    // Objective-C messaging, used only for the public IOBluetooth selectors in the Bluetooth test
    // (the .NET macOS workload has no IOBluetooth binding).
    [DllImport(LibObjC, EntryPoint = "objc_msgSend")]
    public static extern IntPtr SendIntPtr(IntPtr receiver, IntPtr selector);

    [DllImport(LibObjC, EntryPoint = "objc_msgSend")]
    [return: MarshalAs(UnmanagedType.I1)]
    public static extern bool SendBool(IntPtr receiver, IntPtr selector);

    [DllImport(LibObjC, EntryPoint = "objc_msgSend")]
    public static extern uint SendUInt32(IntPtr receiver, IntPtr selector);
}
