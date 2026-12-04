using System.Text;
using Foundation;

namespace DeviceBatteryTray.MacSpike;

/// <summary>Writes a property dictionary with allowlisted keys only; other keys are listed by name, without values.</summary>
internal sealed class DictionaryDump(IReadOnlySet<string> plain, IReadOnlySet<string> hidden)
{
    public void Write(StringBuilder report, NSDictionary dictionary, string indent)
    {
        var others = new List<string>();
        foreach (NSObject keyObject in dictionary.Keys.OrderBy(k => k.ToString() ?? "", StringComparer.Ordinal))
        {
            string key = keyObject.ToString() ?? "";
            NSObject? value = dictionary[keyObject];
            if (plain.Contains(key))
            {
                report.AppendLine($"{indent}{key}: {Redact.Plain(value)}");
                if (value is NSArray array)
                {
                    WriteArray(report, array, indent + "    ");
                }
            }
            else if (hidden.Contains(key))
            {
                report.AppendLine($"{indent}{key}: {Redact.Hidden(value)}");
            }
            else
            {
                others.Add(key);
            }
        }

        if (others.Count > 0)
        {
            report.AppendLine($"{indent}other keys (values not shown): {string.Join(", ", others)}");
        }
    }

    private void WriteArray(StringBuilder report, NSArray array, string indent)
    {
        for (nuint i = 0; i < array.Count; i++)
        {
            if (array.GetItem<NSObject>(i) is NSDictionary item)
            {
                report.AppendLine($"{indent}[{i}]");
                Write(report, item, indent + "    ");
            }
        }
    }
}
