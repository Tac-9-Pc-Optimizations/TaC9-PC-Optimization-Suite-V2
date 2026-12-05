using System;
using System.IO;
using System.Threading;
using System.Windows.Forms;

namespace TaC9.CodConfigInstaller
{
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            int premiumExitCode;
            if (PremiumCommand.TryRun(args, out premiumExitCode)) return premiumExitCode;

            if (args.Length > 0 && string.Equals(args[0], "--verify", StringComparison.OrdinalIgnoreCase))
            {
                try
                {
                    PayloadProvider.LoadPayloads(GameProfile.Cod25);
                    PayloadProvider.LoadPayloads(GameProfile.Mw4);
                    PayloadProvider.LoadPayloads(GameProfile.Mw4Retail);
                    using (System.Drawing.Image emblem = PayloadProvider.LoadEmblem())
                    using (System.Drawing.Image wordmark = PayloadProvider.LoadWordmark())
                    using (System.Drawing.Image background = PayloadProvider.LoadBackground())
                    {
                        if (emblem.Width < 64 || emblem.Height < 64 ||
                            wordmark.Width < 512 || wordmark.Height < 64 ||
                            background.Width < 1920 || background.Height < 1080)
                        {
                            return 11;
                        }
                    }
                    return 0;
                }
                catch
                {
                    return 10;
                }
            }

            if (args.Length > 0 && string.Equals(args[0], "--elevated-apply", StringComparison.OrdinalIgnoreCase))
            {
                return ElevationSupport.RunElevatedChild(args, false);
            }

            if (args.Length > 0 && string.Equals(args[0], "--elevated-restore", StringComparison.OrdinalIgnoreCase))
            {
                return ElevationSupport.RunElevatedChild(args, true);
            }

            if (args.Length == 0 || !string.Equals(args[0], "--classic-ui", StringComparison.OrdinalIgnoreCase)) return 4;

            bool created;
            string mutexName = "Local\\TaC9-COD-Config-Installer";
            using (Mutex mutex = new Mutex(true, mutexName, out created))
            {
                if (!created)
                {
                    MessageBox.Show("This TaC9 utility is already open.", ProductInfo.WindowTitle, MessageBoxButtons.OK, MessageBoxIcon.Information);
                    return 2;
                }

                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.ThreadException += delegate(object sender, ThreadExceptionEventArgs eventArgs)
                {
                    MessageBox.Show(eventArgs.Exception.Message, "TaC9 Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                };

                try
                {
                    Application.Run(new MainForm());
                    return 0;
                }
                catch (Exception exception)
                {
                    MessageBox.Show(exception.Message, "TaC9 Startup Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    return 1;
                }
            }
        }
    }
}
