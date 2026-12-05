using System.Runtime.InteropServices;
using DeviceBatteryTray.Native;
using DeviceBatteryTray.Services;

namespace DeviceBatteryTray.Ui;

/// <summary>Shell_NotifyIconW, replaceable in tests.</summary>
internal delegate bool NotifyIconCall(uint message, ref NotifyIconData data);

/// <summary>
/// One notification-area icon through Shell_NotifyIconW, identified by a stable GUID so Windows
/// remembers its visibility per device. Falls back to a plain id if the GUID cannot be registered.
/// </summary>
/// <remarks>
/// Shell_NotifyIconW can return FALSE on a timeout while Explorer is busy (logon, resume from sleep)
/// and still carry the call out later. A failure therefore never means "not in the tray": every
/// (re)add first removes both identities, and the GUID icon is removed again before the plain-id
/// fallback. Calls reach the taskbar in the order they were made, so a late NIM_ADD is undone by the
/// NIM_DELETE after it, and at most one copy of the icon exists at any time.
/// </remarks>
internal sealed class TrayIcon : IDisposable
{
    public const int CallbackMessage = 0x8000 + 1; // WM_APP + 1

    private const uint AddFlags = Win32.NIF_MESSAGE | Win32.NIF_ICON | Win32.NIF_TIP | Win32.NIF_SHOWTIP;

    private readonly IntPtr _window;
    private readonly Guid _guid;
    private readonly NotifyIconCall _shell;
    private Identity? _addedAs; // how the icon was last added; null while it is not (known to be) in the tray
    private IntPtr _icon;
    private string _tip = "";

    public TrayIcon(IntPtr window, uint id, Guid guid, NotifyIconCall? shell = null)
    {
        _window = window;
        Id = id;
        _guid = guid;
        _shell = shell ?? Win32.Shell_NotifyIconW;
    }

    private enum Identity
    {
        Guid,
        PlainId,
    }

    public uint Id { get; }

    /// <summary>Takes ownership of <paramref name="icon"/>.</summary>
    public void Update(IntPtr icon, string tip)
    {
        IntPtr previous = _icon;
        _icon = icon;
        _tip = Truncate(tip, 127);

        if (_addedAs is not Identity identity ||
            !Send(identity, Win32.NIM_MODIFY, Win32.NIF_ICON | Win32.NIF_TIP | Win32.NIF_SHOWTIP))
        {
            Add();
        }

        if (previous != IntPtr.Zero)
        {
            Win32.DestroyIcon(previous);
        }
    }

    /// <summary>Re-creates the icon after Explorer restarted (TaskbarCreated).</summary>
    public void Recreate() => Add();

    public void ShowBalloon(string title, string text)
    {
        if (_addedAs is not Identity identity)
        {
            return;
        }

        NotifyIconData data = Data(identity, Win32.NIF_INFO);
        data.szInfoTitle = Truncate(title, 63);
        data.szInfo = Truncate(text, 255);
        data.dwInfoFlags = Win32.NIIF_WARNING | Win32.NIIF_RESPECT_QUIET_TIME;
        _shell(Win32.NIM_MODIFY, ref data);
    }

    public void Dispose()
    {
        RemoveBoth();
        _addedAs = null;

        if (_icon != IntPtr.Zero)
        {
            Win32.DestroyIcon(_icon);
            _icon = IntPtr.Zero;
        }
    }

    private void Add()
    {
        _addedAs = null;
        RemoveBoth(); // also clears a leftover icon with the same GUID (e.g. after a crash)

        if (TryAdd(Identity.Guid))
        {
            return;
        }

        // The GUID add may still land later (timeout): take it out again before using the plain id.
        Send(Identity.Guid, Win32.NIM_DELETE, 0);
        Log.Write($"tray icon GUID registration failed for id {Id}; using plain id");
        TryAdd(Identity.PlainId);
    }

    /// <summary>Adds the icon; a failed add that went through anyway (timeout) is detected by a modify.</summary>
    private bool TryAdd(Identity identity)
    {
        if (!Send(identity, Win32.NIM_ADD, AddFlags) && !Send(identity, Win32.NIM_MODIFY, AddFlags))
        {
            return false;
        }

        _addedAs = identity;
        NotifyIconData data = Data(identity, 0);
        data.uVersion = Win32.NOTIFYICON_VERSION_4;
        _shell(Win32.NIM_SETVERSION, ref data);
        return true;
    }

    private void RemoveBoth()
    {
        Send(Identity.Guid, Win32.NIM_DELETE, 0);
        Send(Identity.PlainId, Win32.NIM_DELETE, 0);
    }

    private bool Send(Identity identity, uint message, uint flags)
    {
        NotifyIconData data = Data(identity, flags);
        return _shell(message, ref data);
    }

    private NotifyIconData Data(Identity identity, uint flags) => new()
    {
        cbSize = Marshal.SizeOf<NotifyIconData>(),
        hWnd = _window,
        uID = Id,
        uFlags = flags | (identity == Identity.Guid ? Win32.NIF_GUID : 0),
        uCallbackMessage = CallbackMessage,
        hIcon = _icon,
        szTip = _tip,
        szInfo = "",
        szInfoTitle = "",
        guidItem = identity == Identity.Guid ? _guid : Guid.Empty,
    };

    private static string Truncate(string text, int max) => text.Length <= max ? text : text[..max];
}
