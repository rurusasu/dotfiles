using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Win32;

internal sealed class WslAppHotkeys {
  public sealed class Binding {
    public string Action { get; set; }
    public string Command { get; set; }
    public int VirtualKey { get; set; }
    public int Modifiers { get; set; }
  }

  private readonly Dictionary<int, Binding> bindings = LoadBindings();

  private static Dictionary<int, Binding> LoadBindings() {
    var result = new Dictionary<int, Binding>();
    if (!HasNixOS())
      return result;

    using (Stream resource =
               Assembly.GetExecutingAssembly().GetManifestResourceStream(
                   "wsl-apps.json")) using (StreamReader reader =
                                                new StreamReader(resource)) {
      Binding[] bindings =
          new JavaScriptSerializer().Deserialize<Binding[]>(reader.ReadToEnd());
      foreach (Binding binding in bindings)
        result.Add((binding.Modifiers << 8) | binding.VirtualKey, binding);
      return result;
    }
  }

  private static bool HasNixOS() {
    using (RegistryKey distributions = Registry.CurrentUser.OpenSubKey(
               @"Software\Microsoft\Windows\CurrentVersion\Lxss")) {
      if (distributions == null)
        return false;
      foreach (string id in distributions.GetSubKeyNames()) {
        using (RegistryKey distribution = distributions.OpenSubKey(id)) {
          if (distribution != null &&
              string.Equals(distribution.GetValue("DistributionName") as string,
                            "NixOS", StringComparison.OrdinalIgnoreCase))
            return true;
        }
      }
      return false;
    }
  }

  public bool TryLaunch(int key, int modifiers) {
    Binding binding;
    if (!bindings.TryGetValue((modifiers << 8) | key, out binding))
      return false;
    ThreadPool.QueueUserWorkItem(delegate { Launch(binding); });
    return true;
  }

  private static void Launch(Binding binding) {
    string command = "exec " + binding.Command;
    string quotedCommand =
        "\"" +
        Regex.Replace(command, "(\\\\*)(\"|$)",
                      match => match.Groups[1].Value + match.Groups[1].Value +
                               (match.Groups[2].Length == 0 ? "" : "\\\"")) +
        "\"";
    var startInfo = new ProcessStartInfo {
      FileName = Path.Combine(Environment.SystemDirectory, "wsl.exe"),
      Arguments =
          "--distribution NixOS --cd ~ --exec bash -lc " + quotedCommand,
      UseShellExecute = false,
      CreateNoWindow = true,
    };
    try {
      using (Process process = Process.Start(startInfo)) {}
    } catch (Exception error) {
      Trace.TraceError("WSL action {0}: {1}", binding.Action, error.Message);
    }
  }
}
