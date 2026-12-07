// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using RedStarOS.Services;

namespace RedStarOS.Views;

public static partial class SettingsPages
{
    // ═════════════════════════════════ Wi-Fi & network ═════════════════════════════════
    /// <summary>This computer's name and network interfaces (what the separate Network window showed).</summary>
    private static void InterfacesSection(StackPanel p)
    {
        p.Children.Add(Eyebrow("THIS COMPUTER"));
        var list = new StackPanel { Spacing = 8 };
        void Fill()
        {
            list.Children.Clear();
            list.Children.Add(new TextBlock { Text = "Computer name: " + Environment.MachineName, FontWeight = FontWeight.SemiBold });
            var ifs = SystemInfo.NetworkInterfaces().ToList();
            if (ifs.Count == 0) list.Children.Add(Note("No network interfaces were found."));
            foreach (var n in ifs)
            {
                var row = new Grid { ColumnDefinitions = new ColumnDefinitions("Auto,*,Auto") };
                var icon = Icons.Create(n.Type.Contains("Wireless", StringComparison.OrdinalIgnoreCase) || n.Type.Contains("Wi-Fi", StringComparison.OrdinalIgnoreCase) ? "wifi" : "wired", 18);
                icon.Opacity = n.Up ? 1 : 0.45;
                icon.Margin = new Thickness(0, 0, 12, 0);
                row.Children.Add(icon);
                var text = new StackPanel { Spacing = 1, Children =
                {
                    new TextBlock { Text = $"{n.Name} ({n.Type})", FontWeight = FontWeight.SemiBold },
                    new TextBlock { Text = $"IPv4 {(string.IsNullOrEmpty(n.Ipv4) || n.Ipv4 == "-" ? "none" : n.Ipv4)}, MAC {n.Mac}", Classes = { "caption" } },
                } };
                Grid.SetColumn(text, 1); row.Children.Add(text);
                var state = new TextBlock { Text = n.Up ? "Connected" : "Off", Classes = { "caption" }, VerticalAlignment = VerticalAlignment.Center };
                Grid.SetColumn(state, 2); row.Children.Add(state);
                list.Children.Add(row);
            }
        }
        Fill();
        p.Children.Add(Card(list));
        p.Children.Add(Row(Btn("Refresh", Fill), Btn("Open the system's network settings", OpenSystemNetworkSettings)));
    }

    private static void OpenSystemNetworkSettings()
    {
        foreach (var tool in new[] { "nm-connection-editor", "gnome-control-center", "systemsettings", "systemsettings5", "xfce4-settings-manager" })
        {
            var path = ProcessUtil.Which(tool);
            if (path == null) continue;
            ProcessUtil.StartDetached(path, tool == "gnome-control-center" ? new[] { "network" } : Array.Empty<string>());
            return;
        }
        Notifier.Show("Network", "No system network settings program is installed (nm-connection-editor, for example).", "settings");
    }
    public static Control Network()
    {
        var p = Page("Wi-Fi & Network", "Wireless networks, airplane mode and saved connections (NetworkManager).");
        var status = Note("Checking…");
        p.Children.Add(Card(status));
        if (ProcessUtil.Which("nmcli") == null)
        {
            p.Children.Add(Missing("Managing Wi-Fi", "network-manager (nmcli)"));
            InterfacesSection(p);
            return p;
        }
        var wifiOn = new ToggleSwitch { OnContent = "Wi-Fi on", OffContent = "Wi-Fi off" };
        var airplane = new ToggleSwitch { OnContent = "Airplane mode on", OffContent = "Airplane mode off" };
        bool loading = true;
        p.Children.Add(Row(wifiOn, airplane));
        var nets = new StackPanel { Spacing = 4 };
        var saved = new StackPanel { Spacing = 4 };
        var scan = Btn("Scan for networks", () => { }, primary: true);
        p.Children.Add(Eyebrow("NETWORKS NEARBY"));
        p.Children.Add(scan);
        p.Children.Add(nets);
        p.Children.Add(Eyebrow("SAVED CONNECTIONS"));
        p.Children.Add(saved);
        InterfacesSection(p);

        async Task Refresh(bool rescan)
        {
            loading = true;
            status.Text = SystemInfo.NetworkSummary();
            var (_, radio) = await Run("nmcli", "radio", "wifi");
            wifiOn.IsChecked = radio.Trim() == "enabled";
            var (_, all) = await Run("nmcli", "-t", "-f", "WIFI,WWAN", "radio");
            airplane.IsChecked = all.Trim().Split(':').All(x => x.Trim() == "disabled");
            loading = false;

            nets.Children.Clear();
            nets.Children.Add(Note(rescan ? "Scanning…" : "Loading…"));
            var (code, list) = await Run("nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list", "--rescan", rescan ? "yes" : "auto");
            nets.Children.Clear();
            var seen = new HashSet<string>();
            foreach (var line in list.Split('\n'))
            {
                var f = Regex.Split(line.Trim(), @"(?<!\\):");
                if (f.Length < 4 || f[1].Length == 0 || !seen.Add(f[1])) continue;
                bool inUse = f[0] == "*";
                string ssid = f[1].Replace("\\:", ":"), signal = f[2], sec = f[3];
                var connect = Btn(inUse ? "Disconnect" : "Connect", async () =>
                {
                    if (inUse)
                    {
                        var (_, dev) = await Run("nmcli", "-t", "-f", "DEVICE,TYPE,STATE", "dev");
                        var wl = dev.Split('\n').Select(l => l.Split(':')).FirstOrDefault(x => x.Length >= 3 && x[1] == "wifi" && x[2].StartsWith("connected"));
                        if (wl != null) await Run("nmcli", "dev", "disconnect", wl[0]);
                    }
                    else
                    {
                        var r = await Run("nmcli", "dev", "wifi", "connect", ssid);
                        if (r.Code != 0 && sec.Length > 0 && sec != "--")
                        {
                            var pw = await AskSecret(nets, "Wi-Fi password", $"Password for “{ssid}”:");
                            if (pw == null) return;
                            r = await Run("nmcli", "dev", "wifi", "connect", ssid, "password", pw);
                        }
                        Notifier.Show("Network", r.Code == 0 ? "Connected to " + ssid : "Couldn't connect to " + ssid + ": " + r.Out.Split('\n').Last());
                    }
                    await Refresh(false);
                }, primary: !inUse);
                var label = new StackPanel
                {
                    VerticalAlignment = VerticalAlignment.Center,
                    Children = { new TextBlock { Text = (inUse ? "✔ " : "") + ssid, FontWeight = inUse ? FontWeight.SemiBold : FontWeight.Normal },
                                 new TextBlock { Text = $"Signal {signal}%  ·  {(sec.Length == 0 || sec == "--" ? "open" : sec)}", FontSize = 12, Opacity = 0.65 } }
                };
                var row = new DockPanel();
                DockPanel.SetDock(connect, Dock.Right);
                row.Children.Add(connect);
                row.Children.Add(new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, Children = { Icons.Create("wifi", 18), label } });
                nets.Children.Add(Card(row));
            }
            if (nets.Children.Count == 0) nets.Children.Add(Note(code == 0 ? "No Wi-Fi networks found." : "Wi-Fi isn't available: " + list));

            saved.Children.Clear();
            var (_, cons) = await Run("nmcli", "-t", "-f", "NAME,TYPE", "con", "show");
            foreach (var line in cons.Split('\n'))
            {
                var f = Regex.Split(line.Trim(), @"(?<!\\):");
                if (f.Length < 2 || f[0].Length == 0 || f[1] == "loopback") continue;
                var name = f[0].Replace("\\:", ":");
                var forget = Btn("Forget", async () =>
                {
                    var owner = Owner(saved);
                    if (owner != null && await Dialogs.Ask(owner, "Forget network", $"Forget “{name}”? You'll need the password to connect again.", "Forget", "Cancel") != 0) return;
                    await Run("nmcli", "con", "delete", name);
                    await Refresh(false);
                });
                var row = new DockPanel();
                DockPanel.SetDock(forget, Dock.Right);
                row.Children.Add(forget);
                row.Children.Add(new TextBlock { Text = name + "   (" + f[1].Replace("802-11-wireless", "Wi-Fi").Replace("802-3-ethernet", "wired") + ")", VerticalAlignment = VerticalAlignment.Center });
                saved.Children.Add(Card(row));
            }
            status.Text = SystemInfo.NetworkSummary();
        }

        wifiOn.IsCheckedChanged += async (_, _) => { if (!loading) { await Run("nmcli", "radio", "wifi", wifiOn.IsChecked == true ? "on" : "off"); await Refresh(false); } };
        airplane.IsCheckedChanged += async (_, _) => { if (!loading) { await Run("nmcli", "radio", "all", airplane.IsChecked == true ? "off" : "on"); await Refresh(false); } };
        scan.Click += async (_, _) => await Refresh(true);
        _ = Refresh(false);
        return p;
    }

    // ═════════════════════════════════ Sound ═════════════════════════════════
    private sealed record Device(string Name, string Description);

    private static async Task<(List<Device> Devices, string Default)> AudioDevices(bool sinks)
    {
        var (_, text) = await Run("pactl", "list", sinks ? "sinks" : "sources");
        var list = new List<Device>();
        string? name = null;
        foreach (var raw in text.Split('\n'))
        {
            var line = raw.Trim();
            if (line.StartsWith("Name: ")) name = line[6..].Trim();
            else if (line.StartsWith("Description: ") && name != null)
            {
                if (sinks || !name.EndsWith(".monitor")) list.Add(new Device(name, line[13..].Trim()));
                name = null;
            }
        }
        var (_, def) = await Run("pactl", sinks ? "get-default-sink" : "get-default-source");
        return (list, def.Trim());
    }

    public static Control Sound()
    {
        var p = Page("Sound", "Output and input devices and volume (PulseAudio or PipeWire).");
        if (ProcessUtil.Which("pactl") == null) { p.Children.Add(Missing("Sound settings", "pulseaudio-utils (pactl)")); AddSystemSounds(p); return p; }
        var outList = new ComboBox { MinWidth = 320 };
        var inList = new ComboBox { MinWidth = 320 };
        var outVol = new Slider { Minimum = 0, Maximum = 150, Width = 320 };
        var inVol = new Slider { Minimum = 0, Maximum = 150, Width = 320 };
        var outMute = new CheckBox { Content = "Mute" };
        var inMute = new CheckBox { Content = "Mute microphone" };
        var outLabel = new TextBlock { VerticalAlignment = VerticalAlignment.Center, Width = 48 };
        var inLabel = new TextBlock { VerticalAlignment = VerticalAlignment.Center, Width = 48 };
        bool loading = true;
        List<Device> outs = new(), ins = new();

        p.Children.Add(Eyebrow("OUTPUT"));
        p.Children.Add(outList);
        p.Children.Add(Row(Icons.Create("volume", 18), outVol, outLabel, outMute));
        p.Children.Add(Btn("Play test sound", () => SystemSounds.Play("notify", true)));
        p.Children.Add(Eyebrow("INPUT"));
        p.Children.Add(inList);
        p.Children.Add(Row(Icons.Create("user", 18), inVol, inLabel, inMute));

        async Task Load()
        {
            loading = true;
            (outs, var defOut) = await AudioDevices(true);
            (ins, var defIn) = await AudioDevices(false);
            outList.ItemsSource = outs.Select(d => d.Description).ToList();
            outList.SelectedIndex = Math.Max(0, outs.FindIndex(d => d.Name == defOut));
            inList.ItemsSource = ins.Select(d => d.Description).ToList();
            inList.SelectedIndex = Math.Max(0, ins.FindIndex(d => d.Name == defIn));
            var v = await SystemInfo.GetVolume() ?? 0;
            outVol.Value = v; outLabel.Text = v + "%";
            outMute.IsChecked = await SystemInfo.GetMuted() == true;
            var (_, iv) = await Run("pactl", "get-source-volume", "@DEFAULT_SOURCE@");
            var m = Regex.Match(iv, @"(\d+)%");
            inVol.Value = m.Success ? int.Parse(m.Groups[1].Value) : 0; inLabel.Text = (int)inVol.Value + "%";
            var (_, im) = await Run("pactl", "get-source-mute", "@DEFAULT_SOURCE@");
            inMute.IsChecked = im.Contains("yes");
            loading = false;
        }

        outList.SelectionChanged += async (_, _) => { if (!loading && outList.SelectedIndex >= 0 && outList.SelectedIndex < outs.Count) { await Run("pactl", "set-default-sink", outs[outList.SelectedIndex].Name); await Load(); } };
        inList.SelectionChanged += async (_, _) => { if (!loading && inList.SelectedIndex >= 0 && inList.SelectedIndex < ins.Count) { await Run("pactl", "set-default-source", ins[inList.SelectedIndex].Name); await Load(); } };
        outVol.PropertyChanged += async (_, e) => { if (e.Property == RangeBase.ValueProperty && !loading) { outLabel.Text = (int)outVol.Value + "%"; await SystemInfo.SetVolume((int)outVol.Value); } };
        inVol.PropertyChanged += async (_, e) => { if (e.Property == RangeBase.ValueProperty && !loading) { inLabel.Text = (int)inVol.Value + "%"; await Run("pactl", "set-source-volume", "@DEFAULT_SOURCE@", (int)inVol.Value + "%"); } };
        outMute.IsCheckedChanged += async (_, _) => { if (!loading) await SystemInfo.SetMuted(outMute.IsChecked == true); };
        inMute.IsCheckedChanged += async (_, _) => { if (!loading) await Run("pactl", "set-source-mute", "@DEFAULT_SOURCE@", inMute.IsChecked == true ? "1" : "0"); };
        AddSystemSounds(p);
        _ = Load();
        return p;
    }

    /// <summary>System sounds: on or off, the sound theme (the two that come with Crimson Banner and any installed),
    /// and each of its sounds to hear before choosing.</summary>
    private static void AddSystemSounds(StackPanel p)
    {
        p.Children.Add(Eyebrow("SYSTEM SOUNDS"));
        var on = new CheckBox { Content = "Play system sounds (start-up, sign-in, notifications, errors, screenshots)", IsChecked = SystemSounds.Enabled };
        on.IsCheckedChanged += (_, _) => SystemSounds.Enabled = on.IsChecked == true;
        p.Children.Add(on);

        var themes = SystemSounds.Themes();
        var chosen = Math.Max(0, themes.FindIndex(t => t.Id == SystemSounds.Theme));
        var pick = new ComboBox { MinWidth = 320, ItemsSource = themes.Select(t => t.Name).ToList(), SelectedIndex = chosen };
        p.Children.Add(Row(new TextBlock { Text = "Sound theme", Width = 160, VerticalAlignment = VerticalAlignment.Center }, pick));

        // the preview: each of the theme's sounds, played whether system sounds are on or not
        var preview = new StackPanel { Spacing = 6 };
        var credit = Note("");
        void Fill()
        {
            preview.Children.Clear();
            var theme = themes[Math.Clamp(pick.SelectedIndex, 0, themes.Count - 1)];
            var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("160,Auto,*"), RowSpacing = 6 };
            int row = 0;
            foreach (var (ev, label, _) in SystemSounds.Events)
            {
                grid.RowDefinitions.Add(new RowDefinition(GridLength.Auto));
                var name = new TextBlock { Text = label, VerticalAlignment = VerticalAlignment.Center };
                var file = SystemSounds.FileFor(ev, theme.Id);
                Control action;
                if (file != null)
                {
                    var b = new Button { Content = "▶  Play", Padding = new Thickness(12, 4) };
                    ToolTip.SetTip(b, Path.GetFileName(file));
                    b.Click += (_, _) => { if (!SystemSounds.PlayFile(file)) credit.Text = "No sound player was found: install pipewire-pulse (paplay) or gst-plugins-base (gst-play-1.0)."; };
                    action = b;
                }
                else action = new TextBlock { Text = "None in this theme", Classes = { "muted" }, VerticalAlignment = VerticalAlignment.Center };
                Grid.SetRow(name, row); Grid.SetRow(action, row); Grid.SetColumn(action, 1);
                grid.Children.Add(name); grid.Children.Add(action);
                row++;
            }
            preview.Children.Add(grid);
            credit.Text = SystemSounds.Credit(theme.Id) ?? (theme.Dir != null ? "Installed in " + theme.Dir + "." : "");
        }
        Fill();
        pick.SelectionChanged += (_, _) =>
        {
            if (pick.SelectedIndex < 0 || pick.SelectedIndex >= themes.Count) return;
            SystemSounds.Theme = themes[pick.SelectedIndex].Id;
            Fill();
        };
        p.Children.Add(Card(new StackPanel { Spacing = 10, Children = { preview, credit } }));
        p.Children.Add(Note("Programs that make their own sounds through GTK or GNOME (libcanberra) follow the theme too. More themes go in ~/.local/share/sounds."));
    }

    // ═════════════════════════════════ Bluetooth ═════════════════════════════════
    public static Control Bluetooth()
    {
        var p = Page("Bluetooth", "Headphones, speakers, keyboards and phones (BlueZ).");
        if (ProcessUtil.Which("bluetoothctl") == null) { p.Children.Add(Missing("Bluetooth", "bluez (bluetoothctl)")); return p; }
        var power = new ToggleSwitch { OnContent = "Bluetooth on", OffContent = "Bluetooth off" };
        var status = Note("");
        var devices = new StackPanel { Spacing = 4 };
        var scan = Btn("Search for devices", () => { }, primary: true);
        bool loading = true;
        p.Children.Add(power);
        p.Children.Add(status);
        p.Children.Add(Eyebrow("DEVICES"));
        p.Children.Add(scan);
        p.Children.Add(devices);

        async Task Load()
        {
            loading = true;
            var (code, show) = await Run("bluetoothctl", "show");
            bool hasAdapter = code == 0 && show.Contains("Controller");
            power.IsEnabled = hasAdapter;
            power.IsChecked = show.Contains("Powered: yes");
            status.Text = hasAdapter ? "" : "No Bluetooth adapter was found.";
            loading = false;
            devices.Children.Clear();
            var (_, list) = await Run("bluetoothctl", "devices");
            foreach (Match m in Regex.Matches(list, @"Device ([0-9A-F:]{17}) (.+)"))
            {
                string mac = m.Groups[1].Value, name = m.Groups[2].Value.Trim();
                var (_, info) = await Run("bluetoothctl", "info", mac);
                bool connected = info.Contains("Connected: yes"), paired = info.Contains("Paired: yes");
                var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
                if (connected) actions.Children.Add(Btn("Disconnect", async () => { await Run("bluetoothctl", "disconnect", mac); await Load(); }));
                else actions.Children.Add(Btn(paired ? "Connect" : "Pair", async () =>
                {
                    status.Text = (paired ? "Connecting to " : "Pairing with ") + name + "…";
                    if (!paired) { await Run("bluetoothctl", "pair", mac); await Run("bluetoothctl", "trust", mac); }
                    var r = await Run("bluetoothctl", "connect", mac);
                    status.Text = r.Out.Contains("successful") ? "Connected to " + name : "Couldn't connect to " + name + ". Make sure it is in pairing mode.";
                    await Load();
                }, primary: true));
                if (paired) actions.Children.Add(Btn("Remove", async () => { await Run("bluetoothctl", "remove", mac); await Load(); }));
                var row = new DockPanel();
                DockPanel.SetDock(actions, Dock.Right);
                row.Children.Add(actions);
                row.Children.Add(new StackPanel
                {
                    Orientation = Orientation.Horizontal, Spacing = 10,
                    Children = { Icons.Create("bluetooth", 18), new StackPanel { VerticalAlignment = VerticalAlignment.Center, Children = {
                        new TextBlock { Text = name, FontWeight = connected ? FontWeight.SemiBold : FontWeight.Normal },
                        new TextBlock { Text = connected ? "Connected" : paired ? "Paired" : "Not paired", FontSize = 12, Opacity = 0.65 } } } }
                });
                devices.Children.Add(Card(row));
            }
            if (devices.Children.Count == 0) devices.Children.Add(Note("No devices yet. Put your device in pairing mode and press “Search for devices”."));
        }

        power.IsCheckedChanged += async (_, _) => { if (!loading) { await Run("bluetoothctl", "power", power.IsChecked == true ? "on" : "off"); await Load(); } };
        scan.Click += async (_, _) =>
        {
            status.Text = "Searching for 10 seconds…";
            await Run("bluetoothctl", "--timeout", "10", "scan", "on");
            status.Text = "";
            await Load();
        };
        _ = Load();
        return p;
    }

    // ═════════════════════════════════ Displays ═════════════════════════════════
    private sealed class Output
    {
        public string Name = ""; public bool Connected, Primary, On;
        public string Current = ""; public string Preferred = ""; public List<string> Modes = new();
        public string Rotation = "normal";
    }

    private static async Task<List<Output>> ReadOutputs()
    {
        var (_, text) = await Run("xrandr", "--query");
        var outs = new List<Output>();
        Output? cur = null;
        foreach (var line in text.Split('\n'))
        {
            var m = Regex.Match(line, @"^(\S+) (connected|disconnected)( primary)?( (\d+x\d+)\+\d+\+\d+)?( (left|right|inverted))?");
            if (m.Success)
            {
                cur = new Output { Name = m.Groups[1].Value, Connected = m.Groups[2].Value == "connected", Primary = m.Groups[3].Success, On = m.Groups[5].Success, Current = m.Groups[5].Value,
                    Rotation = m.Groups[7].Success ? m.Groups[7].Value : "normal" };
                if (cur.Connected) outs.Add(cur);
                continue;
            }
            var mm = Regex.Match(line, @"^\s+(\d+x\d+)\S*\s+(.*)$");
            if (mm.Success && cur != null && cur.Connected)
            {
                if (!cur.Modes.Contains(mm.Groups[1].Value)) cur.Modes.Add(mm.Groups[1].Value);
                if (mm.Groups[2].Value.Contains('+') && cur.Preferred.Length == 0) cur.Preferred = mm.Groups[1].Value;
            }
        }
        return outs;
    }

    // ───────────────────────── night light (on both Displays pages) ─────────────────────────
    public static void NightLightSection(StackPanel p)
    {
        var s = SettingsStore.Current;
        var inv = System.Globalization.CultureInfo.InvariantCulture;
        p.Children.Add(Eyebrow("NIGHT LIGHT"));
        var body = new StackPanel { Spacing = 12 };

        var on = new ToggleSwitch { IsChecked = NightLight.On, OnContent = "On", OffContent = "Off", VerticalAlignment = VerticalAlignment.Center };
        var head = new DockPanel();
        DockPanel.SetDock(on, Dock.Right);
        head.Children.Add(on);
        head.Children.Add(new StackPanel
        {
            Spacing = 2, VerticalAlignment = VerticalAlignment.Center,
            Children =
            {
                new TextBlock { Text = "Night light", FontSize = 14, FontWeight = FontWeight.SemiBold },
                new TextBlock { Text = "Warmer colours in the evening, so the screen is easier on your eyes and your sleep.", Classes = { "caption" }, TextWrapping = TextWrapping.Wrap },
            },
        });
        on.IsCheckedChanged += (_, _) => { if ((on.IsChecked == true) != NightLight.On) NightLight.Set(on.IsChecked == true); };
        body.Children.Add(head);

        // warmth: right is warmer (a lower colour temperature)
        var warmth = new Slider { Minimum = NightLight.Warmest, Maximum = NightLight.Coolest, IsDirectionReversed = true, Value = s.NightLightKelvin, SmallChange = 100, LargeChange = 500 };
        Avalonia.Automation.AutomationProperties.SetName(warmth, "Warmth");
        var kelvin = new TextBlock { Classes = { "caption" }, Width = 60, TextAlignment = TextAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
        void ShowKelvin() => kelvin.Text = $"{(int)Math.Round(warmth.Value / 100) * 100} K";
        ShowKelvin();
        var throttle = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(120) };
        throttle.Tick += (_, _) => { throttle.Stop(); NightLight.SetKelvin((int)Math.Round(warmth.Value / 100) * 100); };
        warmth.PropertyChanged += (_, e) => { if (e.Property == RangeBase.ValueProperty) { ShowKelvin(); throttle.Stop(); throttle.Start(); } };
        var warmRow = new Grid { ColumnDefinitions = new ColumnDefinitions("Auto,*,Auto,Auto") };
        warmRow.Children.Add(new TextBlock { Text = "Strength", Width = 90, VerticalAlignment = VerticalAlignment.Center });
        Grid.SetColumn(warmth, 1); warmRow.Children.Add(warmth);
        var hint = new TextBlock { Text = "warmer →", Classes = { "caption" }, Margin = new Thickness(8, 0), VerticalAlignment = VerticalAlignment.Center };
        Grid.SetColumn(hint, 2); warmRow.Children.Add(hint);
        Grid.SetColumn(kelvin, 3); warmRow.Children.Add(kelvin);
        body.Children.Add(warmRow);

        // schedule
        var night = NightLight.NextNight(DateTime.Now);
        string clock(DateTime t) => t.ToString(s.Clock24h ? "HH:mm" : "h:mm tt", inv);
        var schedule = new ComboBox { MinWidth = 280 };
        schedule.Items.Add(new ComboBoxItem { Content = "Only when I turn it on", Tag = "off" });
        schedule.Items.Add(new ComboBoxItem
        {
            Content = night is { } n ? $"Sunset to sunrise ({clock(n.Sunset)}–{clock(n.Sunrise)})" : "Sunset to sunrise (your time zone's place isn't known)",
            Tag = "sunset", IsEnabled = night != null,
        });
        schedule.Items.Add(new ComboBoxItem { Content = "Set hours", Tag = "hours" });
        schedule.SelectedItem = schedule.Items.OfType<ComboBoxItem>().FirstOrDefault(i => i.Tag as string == s.NightLightSchedule) ?? schedule.Items[0];
        var from = new TextBox { Text = s.NightLightFrom, Width = 80 };
        var to = new TextBox { Text = s.NightLightTo, Width = 80 };
        Avalonia.Automation.AutomationProperties.SetName(from, "Turn on at");
        Avalonia.Automation.AutomationProperties.SetName(to, "Turn off at");
        var hours = Row(new TextBlock { Text = "Turn on at", VerticalAlignment = VerticalAlignment.Center }, from,
            new TextBlock { Text = "and off at", VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(6, 0, 0, 0) }, to);
        hours.IsVisible = s.NightLightSchedule == "hours";
        var hoursNote = Note("");
        hoursNote.IsVisible = false;
        void SaveHours()
        {
            bool okF = TimeOnly.TryParse(from.Text, inv, out var f), okT = TimeOnly.TryParse(to.Text, inv, out var t);
            hoursNote.IsVisible = !okF || !okT;
            hoursNote.Text = "Write the times as hours and minutes, like 21:00 and 07:00.";
            if (!okF || !okT) return;
            SettingsStore.Current.NightLightFrom = f.ToString("HH:mm", inv);
            SettingsStore.Current.NightLightTo = t.ToString("HH:mm", inv);
            SettingsStore.Save();
            NightLight.Evaluate();
        }
        from.LostFocus += (_, _) => SaveHours();
        to.LostFocus += (_, _) => SaveHours();
        from.KeyDown += (_, e) => { if (e.Key == Key.Enter) SaveHours(); };
        to.KeyDown += (_, e) => { if (e.Key == Key.Enter) SaveHours(); };
        schedule.SelectionChanged += (_, _) =>
        {
            if (schedule.SelectedItem is not ComboBoxItem { Tag: string tag }) return;
            SettingsStore.Current.NightLightSchedule = tag;
            SettingsStore.Save();
            hours.IsVisible = tag == "hours";
            NightLight.Evaluate();
        };
        var schedRow = new Grid { ColumnDefinitions = new ColumnDefinitions("Auto,*") };
        schedRow.Children.Add(new TextBlock { Text = "Schedule", Width = 90, VerticalAlignment = VerticalAlignment.Center });
        Grid.SetColumn(schedule, 1); schedule.HorizontalAlignment = HorizontalAlignment.Left;
        schedRow.Children.Add(schedule);
        body.Children.Add(schedRow);
        body.Children.Add(hours);
        body.Children.Add(hoursNote);

        var support = Note("");
        void ShowSupport()
        {
            support.IsVisible = NightLight.Supported == false;
            support.Text = InputIsolation.IsNested || InputIsolation.InRedStarComp
                ? "This screen can't change its colours here: Crimson Banner OS is running in a window on another desktop, or the screen's driver has no gamma ramp. Use your other desktop's night light instead."
                : "These screens can't change their colours: their driver has no gamma ramp (XRandR).";
        }
        ShowSupport();
        body.Children.Add(support);
        void OnChanged() { on.IsChecked = NightLight.On; ShowSupport(); }
        body.AttachedToVisualTree += (_, _) => NightLight.Changed += OnChanged;
        body.DetachedFromVisualTree += (_, _) => NightLight.Changed -= OnChanged;
        p.Children.Add(Card(body));
    }

    public static Control Displays()
    {
        if (InputIsolation.InRedStarComp) return DisplaysComp();
        var p = Page("Displays", "Resolution, rotation and arrangement of your screens (xrandr), and night light. Changes are undone after 15 seconds unless you keep them.");
        NightLightSection(p);
        p.Children.Add(Eyebrow("SCREENS"));
        if (ProcessUtil.Which("xrandr") == null || Environment.GetEnvironmentVariable("WAYLAND_DISPLAY") is { Length: > 0 } && Environment.GetEnvironmentVariable("XDG_SESSION_TYPE") == "wayland")
        {
            p.Children.Add(Missing("Display settings", "xrandr (an X11 session)"));
            return p;
        }
        var host = new StackPanel { Spacing = 10 };
        p.Children.Add(host);
        p.Children.Add(Eyebrow("TEXT AND APP SIZE"));
        p.Children.Add(Note("Change the size of everything in Crimson Banner OS in Settings → Accessibility."));

        async Task Load()
        {
            host.Children.Clear();
            var outs = await ReadOutputs();
            if (outs.Count == 0) { host.Children.Add(Note("No screens were reported by xrandr.")); return; }
            var primary = outs.FirstOrDefault(o => o.Primary) ?? outs[0];
            foreach (var o in outs)
            {
                var output = o;
                var res = new ComboBox { ItemsSource = output.Modes, SelectedItem = output.On ? output.Current : output.Preferred, MinWidth = 160 };
                var rot = new ComboBox { ItemsSource = new[] { "normal", "left", "right", "inverted" }, SelectedItem = output.Rotation, MinWidth = 120 };
                var place = new ComboBox { MinWidth = 200 };
                var places = new List<string> { "—" };
                if (!ReferenceEquals(output, primary)) places = new List<string> { "Right of " + primary.Name, "Left of " + primary.Name, "Above " + primary.Name, "Below " + primary.Name, "Same as " + primary.Name + " (mirror)" };
                place.ItemsSource = places; place.SelectedIndex = 0; place.IsEnabled = !ReferenceEquals(output, primary);
                var on = new CheckBox { Content = "On", IsChecked = output.On || !outs.Any(x => x.On) };
                var prim = new CheckBox { Content = "Main display", IsChecked = output.Primary };
                var apply = Btn("Apply", async () =>
                {
                    var args = new List<string> { "--output", output.Name };
                    if (on.IsChecked != true) args.Add("--off");
                    else
                    {
                        args.AddRange(new[] { "--mode", res.SelectedItem as string ?? output.Preferred, "--rotate", rot.SelectedItem as string ?? "normal" });
                        if (prim.IsChecked == true) args.Add("--primary");
                        if (!ReferenceEquals(output, primary))
                        {
                            var how = place.SelectedItem as string ?? "";
                            args.Add(how.StartsWith("Left") ? "--left-of" : how.StartsWith("Above") ? "--above" : how.StartsWith("Below") ? "--below" : how.StartsWith("Same") ? "--same-as" : "--right-of");
                            args.Add(primary.Name);
                        }
                    }
                    await ApplyWithConfirm(host, args.ToArray(), output);
                    await Load();
                }, primary: true);
                host.Children.Add(Card(new StackPanel
                {
                    Spacing = 8,
                    Children =
                    {
                        new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Children = { Icons.Create("monitor", 20), new TextBlock { Text = output.Name + (output.Primary ? "  (main)" : ""), FontWeight = FontWeight.SemiBold, VerticalAlignment = VerticalAlignment.Center } } },
                        Row(new TextBlock { Text = "Resolution", Width = 90, VerticalAlignment = VerticalAlignment.Center }, res, new TextBlock { Text = "Rotation", VerticalAlignment = VerticalAlignment.Center }, rot),
                        Row(new TextBlock { Text = "Position", Width = 90, VerticalAlignment = VerticalAlignment.Center }, place),
                        Row(on, prim, apply),
                    }
                }));
            }
        }
        _ = Load();
        return p;
    }

    /// <summary>Applies an xrandr change, then asks to keep it; without an answer within 15 s the old layout returns.</summary>
    private static async Task ApplyWithConfirm(Control anchor, string[] args, Output before)
    {
        var undo = new List<string> { "--output", before.Name };
        if (!before.On) undo.Add("--off");
        else { undo.AddRange(new[] { "--mode", before.Current, "--rotate", before.Rotation }); if (before.Primary) undo.Add("--primary"); }
        var r = await Run("xrandr", args);
        if (r.Code != 0) { Notifier.Show("Displays", "The screen didn't accept that setting: " + r.Out); return; }
        if (!await AskToKeep(anchor)) await Run("xrandr", undo.ToArray());
    }

    /// <summary>"Keep these display settings?" — false when the user reverts or doesn't answer within 15 s.</summary>
    private static async Task<bool> AskToKeep(Control anchor)
    {
        var owner = Owner(anchor);
        if (owner == null) return true;
        bool kept = false;
        var win = new Window { Title = "Keep these display settings?", SizeToContent = SizeToContent.WidthAndHeight, CanResize = false, WindowStartupLocation = WindowStartupLocation.CenterOwner, Topmost = true };
        var label = new TextBlock { Text = "Reverting in 15 seconds…" };
        var keep = new Button { Content = "Keep changes", Classes = { "primary" }, IsDefault = true };
        var revert = new Button { Content = "Revert", IsCancel = true };
        keep.Click += (_, _) => { kept = true; win.Close(); };
        revert.Click += (_, _) => win.Close();
        win.Content = new StackPanel { Margin = new Thickness(20), Spacing = 12, Children = { new TextBlock { Text = "Keep these display settings?", FontWeight = FontWeight.SemiBold, FontSize = 15 }, label, Row(revert, keep) } };
        int left = 15;
        var t = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        t.Tick += (_, _) => { left--; label.Text = $"Reverting in {left} seconds…"; if (left <= 0) win.Close(); };
        t.Start();
        await win.ShowDialog(owner);
        t.Stop();
        return kept;
    }

    // ── inside redstar-comp: the compositor sets the screens (also what wlr-randr and kanshi use) ──
    private static readonly (string Label, int Transform)[] Rotations = { ("Normal", 0), ("90°", 1), ("180°", 2), ("270°", 3) };
    private static readonly double[] Scales = { 1, 1.25, 1.5, 1.75, 2, 2.5, 3 };

    /// <summary>Where a screen goes next to another: right of / left of / above / below (public for the tests).</summary>
    public static (int X, int Y) PlaceNextTo(CompIpc.OutputInfo main, (int W, int H) size, string where)
    {
        var (mw, mh) = main.Logical;
        return where switch
        {
            "left" => (main.X - size.W, main.Y),
            "above" => (main.X, main.Y - size.H),
            "below" => (main.X, main.Y + mh),
            _ => (main.X + mw, main.Y),
        };
    }

    private static Control DisplaysComp()
    {
        var p = Page("Displays", "Resolution, refresh rate, scale, rotation and arrangement of your screens, and night light. Changes are undone after 15 seconds unless you keep them.");
        NightLightSection(p);
        p.Children.Add(Eyebrow("SCREENS"));
        var host = new StackPanel { Spacing = 10 };
        p.Children.Add(host);
        p.Children.Add(Eyebrow("TEXT AND APP SIZE"));
        p.Children.Add(Note("Scale makes everything bigger on that screen. To change only Crimson Banner OS, use Settings → Accessibility."));

        async Task Load()
        {
            host.Children.Clear();
            var outs = await CompIpc.Outputs();
            if (outs == null) { host.Children.Add(Note("redstar-comp didn't answer.")); return; }
            if (outs.Count == 0) { host.Children.Add(Note("No screens were reported.")); return; }
            if (outs.All(o => o.Nested))
            {
                host.Children.Add(Note("Crimson Banner OS is running as a window on another desktop, so that desktop decides the size. " +
                    "Use its display settings, or start the \"Crimson Banner OS (Wayland)\" session from the login screen."));
                return;
            }
            var main = outs.FirstOrDefault(o => o.Enabled && o.X == 0 && o.Y == 0) ?? outs.FirstOrDefault(o => o.Enabled) ?? outs[0];
            foreach (var o in outs)
            {
                var output = o;
                var modes = output.Modes.Count > 0 ? output.Modes.ToList() : new List<CompIpc.OutputMode> { new(output.Width, output.Height, output.RefreshMhz, true) };
                var current = modes.FirstOrDefault(m => m.Width == output.Width && m.Height == output.Height && Math.Abs(m.RefreshMhz - output.RefreshMhz) < 500)
                              ?? modes.FirstOrDefault(m => m.Preferred) ?? modes[0];
                var res = new ComboBox { ItemsSource = modes, SelectedItem = current, MinWidth = 220 };
                var scale = new ComboBox { ItemsSource = Scales.Select(x => $"{x * 100:0}%").ToList(), MinWidth = 100,
                    SelectedIndex = Math.Max(0, Array.FindIndex(Scales, x => Math.Abs(x - output.Scale) < 0.01)) };
                var rot = new ComboBox { ItemsSource = Rotations.Select(r => r.Label).ToList(), MinWidth = 100,
                    SelectedIndex = Math.Max(0, Array.FindIndex(Rotations, r => r.Transform == output.Transform)) };
                bool isMain = ReferenceEquals(output, main);
                var places = new[] { ("right", "Right of " + main.Name), ("left", "Left of " + main.Name), ("above", "Above " + main.Name), ("below", "Below " + main.Name) };
                var place = new ComboBox { ItemsSource = isMain ? new List<string> { "—" } : places.Select(x => x.Item2).ToList(), SelectedIndex = 0, MinWidth = 200, IsEnabled = !isMain };
                if (!isMain)
                {
                    // show where it is now
                    var (mw, mh) = main.Logical;
                    place.SelectedIndex = output.X >= main.X + mw ? 0 : output.X + output.Logical.W <= main.X ? 1 : output.Y + output.Logical.H <= main.Y ? 2 : output.Y >= main.Y + mh ? 3 : 0;
                }
                var on = new CheckBox { Content = "On", IsChecked = output.Enabled };
                var apply = Btn("Apply", async () =>
                {
                    var mode = res.SelectedItem as CompIpc.OutputMode ?? current;
                    double sc = Scales[Math.Max(0, scale.SelectedIndex)];
                    int tr = Rotations[Math.Max(0, rot.SelectedIndex)].Transform;
                    var after = output with { Width = mode.Width, Height = mode.Height, Scale = sc, Transform = tr };
                    var (x, y) = isMain ? (output.X, output.Y) : PlaceNextTo(main, after.Logical, places[Math.Max(0, place.SelectedIndex)].Item1);
                    var why = await CompIpc.SetOutput(output.Name, on.IsChecked == true, mode.Width, mode.Height, mode.RefreshMhz, x, y, sc, tr);
                    if (why != null) { Notifier.Show("Displays", "The screen didn't accept that setting: " + why, "settings"); return; }
                    if (await AskToKeep(host)) CompIpc.SaveOutputs();
                    else
                    {
                        var back = await CompIpc.SetOutput(output.Name, output.Enabled, output.Width, output.Height, output.RefreshMhz, output.X, output.Y, output.Scale, output.Transform);
                        if (back != null) Notifier.Show("Displays", "Couldn't go back to the old setting: " + back, "settings");
                    }
                    await Load();
                }, primary: true);
                var title = output.Name + (output.Description.Length > 0 ? " · " + output.Description : "") + (isMain ? "  (main)" : "");
                host.Children.Add(Card(new StackPanel
                {
                    Spacing = 8,
                    Children =
                    {
                        new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Children = { Icons.Create("monitor", 20), new TextBlock { Text = title, FontWeight = FontWeight.SemiBold, VerticalAlignment = VerticalAlignment.Center, TextWrapping = TextWrapping.Wrap } } },
                        Row(new TextBlock { Text = "Resolution", Width = 90, VerticalAlignment = VerticalAlignment.Center }, res),
                        Row(new TextBlock { Text = "Scale", Width = 90, VerticalAlignment = VerticalAlignment.Center }, scale, new TextBlock { Text = "Rotation", VerticalAlignment = VerticalAlignment.Center }, rot),
                        Row(new TextBlock { Text = "Position", Width = 90, VerticalAlignment = VerticalAlignment.Center }, place),
                        Row(on, apply),
                    }
                }));
            }
            host.Children.Add(Note("Other tools that set screens on Wayland (wlr-randr, kanshi) work too. What you keep here is used again at the next start."));
        }
        _ = Load();
        return p;
    }

    // ═════════════════════════════════ Printers ═════════════════════════════════
    public static Control Printers()
    {
        var p = Page("Printers", "Printers set up in CUPS: choose the default, print a test page, see the queue.");
        if (ProcessUtil.Which("lpstat") == null) { p.Children.Add(Missing("Printing", "cups (lpstat)")); return p; }
        var list = new StackPanel { Spacing = 4 };
        var queue = new StackPanel { Spacing = 4 };
        p.Children.Add(list);
        var refresh = Btn("Refresh", () => { });
        p.Children.Add(Row(
            Btn("Add a printer…", () =>
            {
                if (ProcessUtil.Which("system-config-printer") is { } scp) ProcessUtil.StartDetached(scp, Array.Empty<string>());
                else BrowserLauncher.Launch("http://localhost:631/admin");
            }, primary: true),
            refresh));
        p.Children.Add(Eyebrow("PRINT QUEUE"));
        p.Children.Add(queue);

        async Task Load()
        {
            list.Children.Clear();
            var (_, printers) = await Run("lpstat", "-p");
            var (_, def) = await Run("lpstat", "-d");
            var defName = Regex.Match(def, @"destination: (\S+)") is { Success: true } dm ? dm.Groups[1].Value : "";
            foreach (Match m in Regex.Matches(printers, @"printer (\S+) (?:is )?(.+?)\."))
            {
                string name = m.Groups[1].Value, state = m.Groups[2].Value;
                bool isDef = name == defName;
                var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
                if (!isDef) actions.Children.Add(Btn("Make default", async () => { await Run("lpoptions", "-d", name); await Load(); }));
                actions.Children.Add(Btn("Test page", async () =>
                {
                    var test = new[] { "/usr/share/cups/data/testprint", "/usr/share/cups/data/default-testpage.pdf" }.FirstOrDefault(File.Exists);
                    var r = test != null ? await Run("lp", "-d", name, test) : (1, "no CUPS test page found");
                    Notifier.Show("Printers", r.Item1 == 0 ? "Test page sent to " + name : "Couldn't print: " + r.Item2);
                    await Load();
                }));
                var row = new DockPanel();
                DockPanel.SetDock(actions, Dock.Right);
                row.Children.Add(actions);
                row.Children.Add(new StackPanel
                {
                    Orientation = Orientation.Horizontal, Spacing = 10,
                    Children = { Icons.Create("printer", 20), new StackPanel { VerticalAlignment = VerticalAlignment.Center, Children = {
                        new TextBlock { Text = name + (isDef ? "  (default)" : ""), FontWeight = isDef ? FontWeight.SemiBold : FontWeight.Normal },
                        new TextBlock { Text = state, FontSize = 12, Opacity = 0.65 } } } }
                });
                list.Children.Add(Card(row));
            }
            if (list.Children.Count == 0) list.Children.Add(Note("No printers are set up yet."));

            queue.Children.Clear();
            var (_, jobs) = await Run("lpstat", "-o");
            foreach (var line in jobs.Split('\n').Where(l => l.Trim().Length > 0))
            {
                var id = line.Split(' ')[0];
                var cancel = Btn("Cancel", async () => { await Run("cancel", id); await Load(); });
                var row = new DockPanel();
                DockPanel.SetDock(cancel, Dock.Right);
                row.Children.Add(cancel);
                row.Children.Add(new TextBlock { Text = line.Trim(), VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis });
                queue.Children.Add(Card(row));
            }
            if (queue.Children.Count == 0) queue.Children.Add(Note("Nothing is waiting to print."));
        }
        refresh.Click += async (_, _) => await Load();
        _ = Load();
        return p;
    }
}
