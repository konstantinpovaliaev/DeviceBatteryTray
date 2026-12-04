using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Foundation;

namespace DeviceBatteryTray.MacSpike;

/// <summary>
/// Keeps personal data out of the report, which testers post in public issues. Names, addresses, serial numbers
/// and identifiers are replaced by short tags salted per run: equal values within one report get the same tag,
/// so sources can be compared, but the tag cannot be traced back across reports.
/// </summary>
internal static partial class Redact
{
    private static readonly byte[] Salt = RandomNumberGenerator.GetBytes(16);

    public static string Tag(string? value)
    {
        if (string.IsNullOrEmpty(value))
        {
            return "-";
        }

        byte[] hash = SHA256.HashData([.. Salt, .. Encoding.UTF8.GetBytes(value)]);
        return "#" + Convert.ToHexString(hash, 0, 4).ToLowerInvariant();
    }

    /// <summary>Tag of the first Bluetooth address inside a value (any separator), or null if it has none.</summary>
    public static string? AddressTag(string? value)
    {
        Match match = value is null ? Match.Empty : MacAddress().Match(value);
        if (!match.Success)
        {
            return null;
        }

        string normalized = new string(match.Value.Where(Uri.IsHexDigit).ToArray()).ToUpperInvariant();
        return "addr" + Tag(normalized);
    }

    /// <summary>Plain value for allowlisted keys; containers are summarised, never expanded here.</summary>
    public static string Plain(NSObject? value) => value switch
    {
        null => "-",
        NSString s => s.ToString(),
        NSNumber n => n.StringValue,
        NSData d => $"<{d.Length} bytes>",
        NSArray a => $"[{a.Count} items]",
        NSDictionary d => $"{{{d.Count} keys}}",
        _ => "<" + value.GetType().Name + ">",
    };

    /// <summary>Tag for values that may identify a person or a device; also notes an address inside it.</summary>
    public static string Hidden(NSObject? value)
    {
        string? text = value?.ToString();
        string? address = AddressTag(text);
        return address is null ? Tag(text) : $"{Tag(text)} {address}";
    }

    [GeneratedRegex("[0-9A-Fa-f]{2}([:-]?)[0-9A-Fa-f]{2}(\\1[0-9A-Fa-f]{2}){4}")]
    private static partial Regex MacAddress();
}
