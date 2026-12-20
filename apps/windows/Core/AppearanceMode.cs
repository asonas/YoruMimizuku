namespace YoruMimizuku.Core;

public enum AppearanceMode { System, Light, Dark }

public static class AppearanceSettings
{
    public static string StoredValue(this AppearanceMode mode) => mode.ToString().ToLowerInvariant();

    public static AppearanceMode FromStored(string? value) => value switch
    {
        "light" => AppearanceMode.Light,
        "dark" => AppearanceMode.Dark,
        _ => AppearanceMode.System,
    };
}
