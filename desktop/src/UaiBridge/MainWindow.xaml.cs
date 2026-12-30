using System.ComponentModel;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Shell;
using System.Windows.Threading;

namespace ProjectUai.Bridge;

internal sealed partial class MainWindow : Window
{
    private readonly bool offline;
    private readonly FrameworkElement[] pages;
    private TrayIcon? tray;
    private ContextMenu? trayMenu;
    private bool allowClose, saidStillRunning;
    private Task? closing;
    internal bool IsClosed { get; private set; }
    internal BridgeViewModel Model { get; }
    internal IReadOnlyList<FrameworkElement> Pages => pages;

    internal MainWindow(BridgeProcess bridge, bool offline = false, DesktopUpdater? updates = null, bool atSignIn = false, bool resuming = false)
    {
        this.offline = offline;
        InitializeComponent();
        pages = [HomePage, ConnectionsPage, ActivityPage, SettingsPage];
        MinimizeButton.Click += (_, _) => WindowState = WindowState.Minimized;
        MaximizeButton.Click += (_, _) => WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized;
        CloseButton.Click += (_, _) => Close();
        Model = new BridgeViewModel(bridge, updates ?? new(), offline, Dispatcher, RequestCloseAsync) { LaunchedAtSignIn = atSignIn, Resuming = resuming };
        DataContext = Model;
        Model.PropertyChanged += (_, args) =>
        {
            if (args.PropertyName == nameof(BridgeViewModel.SelectedPage)) ShowPage(); else FollowModel();
        };
        Model.AttentionNeeded += AskForAttention;
        SizeChanged += (_, _) => Arrange();
        StateChanged += (_, _) =>
        {
            bool maximized = WindowState == WindowState.Maximized;
            MaximizeButton.Tag = FindResource(maximized ? "RestoreIcon" : "MaximizeIcon");
            System.Windows.Automation.AutomationProperties.SetName(MaximizeButton, maximized ? "Restore" : "Maximize");
            Model.SetOnScreen(IsVisible && WindowState != WindowState.Minimized);
        };
        IsVisibleChanged += (_, _) => Model.SetOnScreen(IsVisible && WindowState != WindowState.Minimized);
        if (!offline) FitWorkingArea();
        if (atSignIn) { ShowActivated = false; WindowState = WindowState.Minimized; }
        Loaded += async (_, _) =>
        {
            if (atSignIn && tray is { Visible: true }) Hide();
            await Model.InitializeAsync();
        };
        Closed += (_, _) => { IsClosed = true; tray?.Dispose(); Model.Dispose(); };
        ShowPage();
    }

    protected override void OnSourceInitialized(EventArgs args)
    {
        base.OnSourceInitialized(args);
        WindowsShell.Attach(this);
        if (offline) return;
        tray = new TrayIcon(this);
        tray.Opened += RestoreWindow; tray.MessageOpened += RestoreWindow; tray.MenuRequested += ShowTrayMenu;
        FollowModel();
    }

    // Chosen before the window shows, so it never opens larger than the screen.
    private void FitWorkingArea()
    {
        Rect area = SystemParameters.WorkArea;
        double width = Math.Max(320, area.Width - 24), height = Math.Max(300, area.Height - 24);
        MinWidth = Math.Min(MinWidth, width); MinHeight = Math.Min(MinHeight, height);
        Width = Math.Min(Width, width); Height = Math.Min(Height, height);
    }

    // The sidebar gives way to a row of pages when the window is narrow.
    private void Arrange()
    {
        Model.IsCompact = ActualWidth < 900;
        Sidebar.Visibility = Model.IsCompact ? Visibility.Collapsed : Visibility.Visible;
        CompactTitle.Visibility = CompactNavigation.Visibility = Model.IsCompact ? Visibility.Visible : Visibility.Collapsed;
    }

    // Each page starts at its heading. Live updates and resizing keep the position.
    private void ShowPage()
    {
        for (int index = 0; index < pages.Length; index++)
        {
            bool open = index == Model.SelectedPage;
            pages[index].Visibility = open ? Visibility.Visible : Visibility.Collapsed;
            ((RadioButton)SidebarPages.Children[index]).IsChecked = open;
            ((RadioButton)CompactPages.Children[index]).IsChecked = open;
        }
        PageScroll.ScrollToTop();
    }

    // What Windows shows outside the window: taskbar progress and the icon near the clock.
    private void FollowModel()
    {
        if (IsClosed) return;
        int progress = Model.HasSetupProgress ? Model.SetupProgress : Model.HasUpdateProgress ? Model.UpdateProgress : -1;
        TaskbarState.ProgressState = progress >= 0 ? TaskbarItemProgressState.Normal : Model.IsInstalling ? TaskbarItemProgressState.Indeterminate
            : Model.Mood == Mood.Failed ? TaskbarItemProgressState.Error : TaskbarItemProgressState.None;
        TaskbarState.ProgressValue = progress >= 0 ? progress / 100d : Model.Mood == Mood.Failed ? 1 : 0;
        Title = Model.Mood == Mood.Attention ? "UAI needs your answer" : "UAI Bridge";
        if (tray is null) return;
        if (Model.KeepRunning) { tray.Show(); tray.SetTip("UAI Bridge: " + Model.ActivityLabel); }
        else if (IsVisible) tray.Hide();
    }

    private void AskForAttention()
    {
        if (IsClosed) return;
        if (!IsVisible && tray is { Visible: true }) tray.Say("UAI needs your answer", "Answer in Cowork or in the game. Your task waits until then.");
        else if (!offline) WindowsShell.AskForAttention(this);
    }

    private void ShowTrayMenu()
    {
        if (IsClosed || Model.IsExiting) return;
        MenuItem Item(string text, Action action, bool enabled = true)
        {
            var item = new MenuItem { Header = text, IsEnabled = enabled };
            item.Click += (_, _) => action();
            return item;
        }
        trayMenu = new ContextMenu { Placement = PlacementMode.MousePoint };
        trayMenu.Items.Add(Item("Open UAI Bridge", RestoreWindow));
        trayMenu.Items.Add(Item(Model.StartLabel, () => Model.StartCommand.Execute(null), Model.StartCommand.CanExecute(null)));
        trayMenu.Items.Add(Item("Stop", () => Model.StopCommand.Execute(null), Model.CanStop));
        trayMenu.Items.Add(Item("Quit", () => _ = RequestCloseAsync()));
        tray?.TakeFocus();
        trayMenu.IsOpen = true;
    }

    protected override void OnClosing(CancelEventArgs args)
    {
        base.OnClosing(args);
        if (allowClose) return;
        args.Cancel = true;
        // Let the native close event complete first. Neither hiding nor closing this
        // window is allowed inside it.
        bool keep = Model.KeepRunning && !Model.IsExiting && tray is { Visible: true };
        Dispatcher.BeginInvoke(DispatcherPriority.Normal, new Action(() => { if (keep) MoveToTray(); else _ = RequestCloseAsync(); }));
    }

    private void MoveToTray()
    {
        if (IsClosed || tray is not { Visible: true }) return;
        Hide();
        if (saidStillRunning) return;
        saidStillRunning = true;
        tray.Say("UAI Bridge is still running", "Click its icon to open it again. Right-click the icon to quit.");
    }

    internal Task RequestCloseAsync(bool applyUpdate = false)
    {
        if (IsClosed) return Task.CompletedTask;
        if (closing is not null) return closing;
        var completion = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        closing = completion.Task;
        _ = CloseCoreAsync(applyUpdate, completion);
        return completion.Task;
    }

    private async Task CloseCoreAsync(bool applyUpdate, TaskCompletionSource completion)
    {
        try
        {
            if (!await Model.PrepareCloseAsync(applyUpdate)) { closing = null; return; }
            allowClose = true; Close();
        }
        finally { completion.TrySetResult(); }
    }

    internal void RestoreWindow()
    {
        if (IsClosed || Model.IsExiting) return;
        ShowActivated = true;
        Show();
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
    }
}
