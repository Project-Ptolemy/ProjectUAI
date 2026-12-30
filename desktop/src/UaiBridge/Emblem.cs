using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace ProjectUai.Bridge;

internal enum Mood { Off, Busy, Waiting, Connected, Working, Attention, Failed }

// The Project UAI mark as a status light: gray when off, breathing while it waits
// for Roblox, solid when connected, and light running around its rays during work.
// UAI Relay draws the same mark with the same states.
internal sealed class Emblem : FrameworkElement
{
    private static readonly Geometry[] Rays = Array.ConvertAll([
        "M10.31,11.40 L22.07,9.75 L22.36,11.79 L10.60,13.45 Z", "M11.07,10.55 L20.28,14.65 L19.25,16.95 L10.04,12.85 Z",
        "M11.87,10.61 L17.98,20.38 L16.35,21.40 L10.25,11.63 Z", "M12.93,10.94 L12.75,21.62 L10.44,21.58 L10.63,10.90 Z",
        "M13.29,11.72 L6.24,21.43 L4.73,20.33 L11.78,10.62 Z", "M13.46,12.92 L3.78,16.84 L2.83,14.48 L12.51,10.57 Z",
        "M12.83,13.55 L1.33,11.10 L1.77,9.04 L13.27,11.48 Z", "M11.80,14.06 L4.59,6.85 L6.37,5.07 L13.58,12.28 Z",
        "M11.13,13.74 L8.43,2.05 L10.28,1.62 L12.98,13.31 Z", "M10.21,13.06 L14.04,3.09 L16.19,3.91 L12.36,13.89 Z",
        "M10.11,12.19 L19.65,5.51 L20.78,7.13 L11.24,13.80 Z" ], (string path) => { var ray = Geometry.Parse(path); ray.Freeze(); return ray; });

    internal static readonly DependencyProperty MoodProperty = DependencyProperty.Register(nameof(Mood), typeof(Mood), typeof(Emblem),
        new FrameworkPropertyMetadata(Mood.Connected, FrameworkPropertyMetadataOptions.AffectsRender, (target, _) => ((Emblem)target).Animate()));
    internal static readonly DependencyProperty HasDiscProperty = DependencyProperty.Register(nameof(HasDisc), typeof(bool), typeof(Emblem),
        new FrameworkPropertyMetadata(true, FrameworkPropertyMetadataOptions.AffectsRender));
    private static readonly DependencyProperty PhaseProperty = DependencyProperty.Register("Phase", typeof(double), typeof(Emblem),
        new FrameworkPropertyMetadata(1d, FrameworkPropertyMetadataOptions.AffectsRender));
    // Bound to palette brushes, so a color change redraws the mark.
    private static readonly DependencyProperty[] Inks = Array.ConvertAll(["Brand", "Quiet", "Danger", "Warning", "AccentSoft", "AccentLine", "Sidebar", "Line"],
        (string name) => DependencyProperty.Register(name + "Ink", typeof(Brush), typeof(Emblem),
            new FrameworkPropertyMetadata(Brushes.Transparent, FrameworkPropertyMetadataOptions.AffectsRender)));

    // Fixed previews draw a still frame.
    internal static bool Still { get; set; }
    public Mood Mood { get => (Mood)GetValue(MoodProperty); set => SetValue(MoodProperty, value); }
    public bool HasDisc { get => (bool)GetValue(HasDiscProperty); set => SetValue(HasDiscProperty, value); }

    public Emblem()
    {
        string[] keys = ["BrandBrush", "QuietBrush", "DangerBrush", "WarningBrush", "AccentSoftBrush", "AccentLineBrush", "SidebarBrush", "LineBrush"];
        for (int index = 0; index < keys.Length; index++) SetResourceReference(Inks[index], keys[index]);
        // A hidden or minimized window keeps no clock running.
        IsVisibleChanged += (_, _) => Animate();
    }

    private Color Ink(int index) => (GetValue(Inks[index]) as SolidColorBrush)?.Color ?? Colors.Transparent;

    private void Animate()
    {
        bool moving = IsVisible && !Still && SystemParameters.ClientAreaAnimation;
        BeginAnimation(PhaseProperty, !moving ? null : Mood switch
        {
            Mood.Working or Mood.Busy => new DoubleAnimation(0, Rays.Length, TimeSpan.FromSeconds(1.5)) { RepeatBehavior = RepeatBehavior.Forever },
            Mood.Waiting => new DoubleAnimation(0.4, 1, TimeSpan.FromSeconds(1.6)) { RepeatBehavior = RepeatBehavior.Forever, AutoReverse = true, EasingFunction = new SineEase() },
            _ => null
        });
    }

    protected override void OnRender(DrawingContext context)
    {
        double size = Math.Min(ActualWidth, ActualHeight);
        if (size <= 0) return;
        bool off = Mood == Mood.Off;
        Color ink = Mood switch { Mood.Off => Ink(1), Mood.Failed => Ink(2), Mood.Attention => Ink(3), _ => Ink(0) };
        Color disc = off ? Ink(6) : Ink(4);
        var center = new Point(ActualWidth / 2, ActualHeight / 2);
        if (HasDisc)
            context.DrawEllipse(new SolidColorBrush(disc), new Pen(new SolidColorBrush(off ? Ink(7) : Ink(5)), 1), center, size / 2 - 0.5, size / 2 - 0.5);
        double unit = size * (HasDisc ? 0.56 : 1) / 24, phase = (double)GetValue(PhaseProperty);
        context.PushTransform(new MatrixTransform(unit, 0, 0, unit, center.X - 12 * unit, center.Y - 12 * unit));
        for (int index = 0; index < Rays.Length; index++)
        {
            double strength = Mood switch
            {
                Mood.Working or Mood.Busy => 1 - 0.8 * ((phase - index) % Rays.Length + Rays.Length) % Rays.Length / Rays.Length,
                Mood.Waiting => phase,
                Mood.Off => 0.7,
                _ => 1
            };
            // Rays overlap in the middle, so they mix with the disc instead of turning transparent.
            context.DrawGeometry(new SolidColorBrush(Mix(disc, ink, HasDisc ? strength : 1)), null, Rays[index]);
        }
        context.Pop();
    }

    private static Color Mix(Color from, Color to, double amount) => Color.FromRgb(
        (byte)Math.Round(from.R + (to.R - from.R) * amount), (byte)Math.Round(from.G + (to.G - from.G) * amount), (byte)Math.Round(from.B + (to.B - from.B) * amount));
}
