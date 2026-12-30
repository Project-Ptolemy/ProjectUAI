using System.Windows;
using Microsoft.Win32;

namespace ProjectUai.Bridge;

// The app follows the Windows light or dark setting unless the person picks one.
// Only the palette dictionary changes, so open pages keep their state.
internal static class Appearance
{
    internal const string System = "system", Light = "light", Dark = "dark";
    private const string Personalize = @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize";
    private static ResourceDictionary? palette;
    private static string choice = System;
    internal static bool IsDark { get; private set; }

    internal static string Normalize(string? value) => value is Light or Dark ? value : System;

    internal static void Install(Application application, string? preference)
    {
        Apply(application, preference);
        application.Resources.MergedDictionaries.Add(Load("Theme.xaml"));
        // Windows reports a switched color mode as a general preference change.
        SystemEvents.UserPreferenceChanged += OnPreferenceChanged;
        application.Exit += (_, _) => SystemEvents.UserPreferenceChanged -= OnPreferenceChanged;
        void OnPreferenceChanged(object sender, UserPreferenceChangedEventArgs args)
        {
            if (args.Category != UserPreferenceCategory.General || application.Dispatcher.HasShutdownStarted) return;
            application.Dispatcher.BeginInvoke(() => Apply(application, choice));
        }
    }

    internal static void Apply(Application application, string? preference)
    {
        choice = Normalize(preference);
        bool dark = choice == Dark || choice == System && WindowsIsDark();
        if (palette is not null && dark == IsDark) return;
        IsDark = dark;
        var next = Load(dark ? "Palette.Dark.xaml" : "Palette.Light.xaml");
        var merged = application.Resources.MergedDictionaries;
        // Add before removing, so no lookup happens without a palette.
        merged.Insert(0, next);
        if (palette is not null) merged.Remove(palette);
        palette = next;
    }

    private static bool WindowsIsDark()
    {
        try { return Registry.GetValue(Personalize, "AppsUseLightTheme", 1) is 0; }
        catch (Exception error) when (error is IOException or global::System.Security.SecurityException or UnauthorizedAccessException) { return false; }
    }

    private static ResourceDictionary Load(string file) => new() { Source = new Uri("pack://application:,,,/UAI Bridge;component/" + file) };
}
