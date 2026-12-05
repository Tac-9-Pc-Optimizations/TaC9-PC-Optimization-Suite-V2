using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Windows.Forms;

namespace TaC9.CodConfigInstaller
{
    internal sealed class TintedPanel : Panel
    {
        private readonly Color tint;

        public TintedPanel(Color tintColor)
        {
            tint = tintColor;
            SetStyle(ControlStyles.SupportsTransparentBackColor |
                     ControlStyles.OptimizedDoubleBuffer |
                     ControlStyles.AllPaintingInWmPaint, true);
            BackColor = Color.Transparent;
        }

        protected override void OnPaintBackground(PaintEventArgs eventArgs)
        {
            base.OnPaintBackground(eventArgs);
            using (SolidBrush brush = new SolidBrush(tint))
            {
                eventArgs.Graphics.FillRectangle(brush, ClientRectangle);
            }
        }
    }

    internal sealed class MainForm : Form
    {
        private static readonly Color BackColorValue = Color.FromArgb(6, 9, 13);
        private static readonly Color BandTint = Color.FromArgb(220, 7, 12, 19);
        private static readonly Color Gold = Color.FromArgb(255, 201, 0);
        private static readonly Color Blue = Color.FromArgb(0, 145, 235);
        private static readonly Color White = Color.FromArgb(245, 247, 250);
        private static readonly Color Muted = Color.FromArgb(155, 168, 183);

        private readonly Label pathHeading;
        private readonly Label pathValue;
        private readonly Label configState;
        private readonly Label configDetail;
        private readonly Label shaderState;
        private readonly Label shaderDetail;
        private readonly Label footerStatus;
        private readonly Button installButton;
        private readonly Button restoreButton;
        private readonly Button changeButton;
        private readonly Button openButton;
        private readonly Button cod25ProfileButton;
        private readonly Button mw4RetailProfileButton;
        private readonly Button xboxButton;
        private readonly Button battleNetButton;
        private readonly Button steamButton;
        private readonly TableLayoutPanel root;
        private readonly TableLayoutPanel platformLayout;
        private readonly Panel shaderBand;
        private readonly BackgroundWorker worker;

        private GameProfile selectedProfile;
        private StoreMode selectedStore;
        private string shaderCachePath;
        private bool pendingRestore;
        private bool originalBackupAvailable;

        public MainForm()
        {
            Text = ProductInfo.WindowTitle;
            StartPosition = FormStartPosition.CenterScreen;
            WindowState = FormWindowState.Maximized;
            MinimumSize = new Size(900, 670);
            ClientSize = new Size(960, 690);
            BackColor = BackColorValue;
            BackgroundImage = PayloadProvider.LoadBackground();
            BackgroundImageLayout = ImageLayout.Zoom;
            ForeColor = White;
            Font = new Font("Segoe UI", 9.5f, FontStyle.Regular, GraphicsUnit.Point);
            AutoScaleMode = AutoScaleMode.Dpi;
            AutoScaleDimensions = new SizeF(96f, 96f);
            MaximizeBox = true;
            DoubleBuffered = true;
            try { Icon = System.Drawing.Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

            root = new TableLayoutPanel();
            root.Dock = DockStyle.Fill;
            root.ColumnCount = 1;
            root.RowCount = 9;
            root.Padding = new Padding(22, 16, 22, 14);
            root.BackColor = Color.Transparent;
            root.RowStyles.Add(new RowStyle(SizeType.Absolute, 120f));
            root.RowStyles.Add(new RowStyle(SizeType.Absolute, 2f));
            root.RowStyles.Add(new RowStyle(SizeType.Absolute, 60f));
            root.RowStyles.Add(new RowStyle(SizeType.Absolute, 64f));
            root.RowStyles.Add(new RowStyle(SizeType.Absolute, 90f));
            root.RowStyles.Add(new RowStyle(SizeType.Absolute, 88f));
            root.RowStyles.Add(new RowStyle(SizeType.Absolute, 88f));
            root.RowStyles.Add(new RowStyle(SizeType.Absolute, 82f));
            root.RowStyles.Add(new RowStyle(SizeType.Percent, 100f));
            Controls.Add(root);

            root.Controls.Add(BuildHeader(), 0, 0);
            Panel goldLine = new Panel();
            goldLine.Dock = DockStyle.Fill;
            goldLine.BackColor = Gold;
            root.Controls.Add(goldLine, 0, 1);

            Panel profileBand = new Panel();
            profileBand.Dock = DockStyle.Fill;
            profileBand.Size = new Size(916, 60);
            profileBand.BackColor = Color.Transparent;
            TableLayoutPanel profileLayout = new TableLayoutPanel();
            profileLayout.Dock = DockStyle.Fill;
            profileLayout.ColumnCount = 3;
            profileLayout.RowCount = 1;
            profileLayout.Padding = new Padding(0, 10, 0, 4);
            profileLayout.BackColor = Color.Transparent;
            profileLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 125f));
            profileLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50f));
            profileLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50f));
            Label profileLabel = BuildHeading("INSTALLER");
            profileLabel.Dock = DockStyle.Fill;
            profileLabel.TextAlign = ContentAlignment.MiddleLeft;
            profileLayout.Controls.Add(profileLabel, 0, 0);
            cod25ProfileButton = BuildModeButton("BOPS7");
            cod25ProfileButton.Dock = DockStyle.Fill;
            cod25ProfileButton.Margin = new Padding(0, 0, 7, 0);
            cod25ProfileButton.Click += delegate { SwitchProfile(GameProfile.Cod25); };
            profileLayout.Controls.Add(cod25ProfileButton, 1, 0);
            mw4RetailProfileButton = BuildModeButton("MW4");
            mw4RetailProfileButton.Dock = DockStyle.Fill;
            mw4RetailProfileButton.Margin = new Padding(7, 0, 0, 0);
            mw4RetailProfileButton.Click += delegate { SwitchProfile(GameProfile.Mw4Retail); };
            profileLayout.Controls.Add(mw4RetailProfileButton, 2, 0);
            profileBand.Controls.Add(profileLayout);
            root.Controls.Add(profileBand, 0, 2);

            Panel platformBand = new Panel();
            platformBand.Dock = DockStyle.Fill;
            platformBand.Size = new Size(916, 64);
            platformBand.BackColor = Color.Transparent;
            platformLayout = new TableLayoutPanel();
            platformLayout.Dock = DockStyle.Fill;
            platformLayout.ColumnCount = 4;
            platformLayout.RowCount = 1;
            platformLayout.Padding = new Padding(0, 10, 0, 8);
            platformLayout.BackColor = Color.Transparent;
            platformLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 125f));
            platformLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50f));
            platformLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50f));
            platformLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 0f));
            Label platformLabel = BuildHeading("PLATFORM");
            platformLabel.Dock = DockStyle.Fill;
            platformLabel.TextAlign = ContentAlignment.MiddleLeft;
            platformLayout.Controls.Add(platformLabel, 0, 0);
            xboxButton = BuildModeButton("XBOX APP");
            xboxButton.Dock = DockStyle.Fill;
            xboxButton.Margin = new Padding(0, 0, 7, 0);
            xboxButton.Click += delegate { SwitchStore(StoreMode.Xbox); };
            platformLayout.Controls.Add(xboxButton, 1, 0);
            battleNetButton = BuildModeButton("BATTLE.NET");
            battleNetButton.Dock = DockStyle.Fill;
            battleNetButton.Margin = new Padding(7, 0, 0, 0);
            battleNetButton.Click += delegate { SwitchStore(StoreMode.BattleNet); };
            platformLayout.Controls.Add(battleNetButton, 2, 0);
            steamButton = BuildModeButton("STEAM");
            steamButton.Dock = DockStyle.Fill;
            steamButton.Margin = new Padding(7, 0, 0, 0);
            steamButton.Click += delegate { SwitchStore(StoreMode.Steam); };
            platformLayout.Controls.Add(steamButton, 3, 0);
            platformBand.Controls.Add(platformLayout);
            root.Controls.Add(platformBand, 0, 3);

            Panel pathBand = BuildBand(916, 82);
            pathHeading = BuildHeading("DETECTED CALL OF DUTY LOCATION");
            pathHeading.Location = new Point(16, 11);
            pathBand.Controls.Add(pathHeading);
            pathValue = new Label();
            pathValue.AutoEllipsis = true;
            pathValue.Location = new Point(16, 40);
            pathValue.Size = new Size(700, 24);
            pathValue.Anchor = AnchorStyles.Left | AnchorStyles.Top | AnchorStyles.Right;
            pathValue.ForeColor = White;
            pathBand.Controls.Add(pathValue);
            changeButton = BuildOutlineButton("CHANGE");
            changeButton.Size = new Size(92, 34);
            changeButton.Location = new Point(724, 34);
            changeButton.Anchor = AnchorStyles.Top | AnchorStyles.Right;
            changeButton.Click += ChangeButtonClick;
            pathBand.Controls.Add(changeButton);
            openButton = BuildOutlineButton("OPEN");
            openButton.Size = new Size(82, 34);
            openButton.Location = new Point(824, 34);
            openButton.Anchor = AnchorStyles.Top | AnchorStyles.Right;
            openButton.Click += OpenButtonClick;
            pathBand.Controls.Add(openButton);
            root.Controls.Add(pathBand, 0, 4);

            Panel configBand = BuildBand(916, 80);
            Label configHeading = BuildHeading("PLAYER CONFIGURATION");
            configHeading.Location = new Point(16, 11);
            configBand.Controls.Add(configHeading);
            configDetail = BuildDetailLabel();
            configDetail.Location = new Point(16, 39);
            configDetail.Size = new Size(710, 24);
            configDetail.Anchor = AnchorStyles.Left | AnchorStyles.Top | AnchorStyles.Right;
            configBand.Controls.Add(configDetail);
            configState = BuildStateLabel();
            configState.Location = new Point(746, 29);
            configState.Size = new Size(160, 32);
            configState.Anchor = AnchorStyles.Top | AnchorStyles.Right;
            configBand.Controls.Add(configState);
            root.Controls.Add(configBand, 0, 5);

            shaderBand = BuildBand(916, 80);
            Label shaderHeading = BuildHeading("SHADER CACHE");
            shaderHeading.Location = new Point(16, 11);
            shaderBand.Controls.Add(shaderHeading);
            shaderDetail = BuildDetailLabel();
            shaderDetail.Location = new Point(16, 39);
            shaderDetail.Size = new Size(710, 24);
            shaderDetail.Anchor = AnchorStyles.Left | AnchorStyles.Top | AnchorStyles.Right;
            shaderBand.Controls.Add(shaderDetail);
            shaderState = BuildStateLabel();
            shaderState.Location = new Point(746, 29);
            shaderState.Size = new Size(160, 32);
            shaderState.Anchor = AnchorStyles.Top | AnchorStyles.Right;
            shaderBand.Controls.Add(shaderState);
            root.Controls.Add(shaderBand, 0, 6);

            Panel actions = new Panel();
            actions.Dock = DockStyle.Fill;
            actions.Size = new Size(916, 82);
            actions.BackColor = Color.Transparent;
            installButton = BuildPrimaryButton("INSTALL FOR XBOX APP");
            installButton.Location = new Point(0, 18);
            installButton.Size = new Size(280, 46);
            installButton.Click += InstallButtonClick;
            actions.Controls.Add(installButton);
            restoreButton = BuildOutlineButton("RESTORE ORIGINAL");
            restoreButton.Location = new Point(294, 18);
            restoreButton.Size = new Size(190, 46);
            restoreButton.Click += RestoreButtonClick;
            actions.Controls.Add(restoreButton);
            Button closeButton = BuildOutlineButton("CLOSE");
            closeButton.Size = new Size(110, 46);
            closeButton.Location = new Point(796, 18);
            closeButton.Anchor = AnchorStyles.Top | AnchorStyles.Right;
            closeButton.Click += delegate { Close(); };
            actions.Controls.Add(closeButton);
            root.Controls.Add(actions, 0, 7);

            Panel footer = new Panel();
            footer.Dock = DockStyle.Fill;
            footer.BackColor = Color.Transparent;
            footerStatus = new Label();
            footerStatus.Dock = DockStyle.Fill;
            footerStatus.ForeColor = Muted;
            footerStatus.TextAlign = ContentAlignment.MiddleLeft;
            footerStatus.AutoEllipsis = true;
            footer.Controls.Add(footerStatus);
            root.Controls.Add(footer, 0, 8);

            worker = new BackgroundWorker();
            worker.DoWork += WorkerDoWork;
            worker.RunWorkerCompleted += WorkerCompleted;

            selectedProfile = GameProfile.Mw4Retail;
            selectedStore = StoreMode.BattleNet;
            shaderCachePath = LoadSelectedShaderPath(selectedProfile, selectedStore);
            UpdateModeButtons();
            Shown += delegate { RefreshLiveStatus(); };
        }

        private Control BuildHeader()
        {
            Panel header = new Panel();
            header.Dock = DockStyle.Fill;
            header.Size = new Size(916, 120);
            header.BackColor = Color.Transparent;

            PictureBox leftEmblem = new PictureBox();
            leftEmblem.Image = PayloadProvider.LoadEmblem();
            leftEmblem.SizeMode = PictureBoxSizeMode.Zoom;
            leftEmblem.Location = new Point(0, 6);
            leftEmblem.Size = new Size(88, 88);
            header.Controls.Add(leftEmblem);

            PictureBox wordmark = new PictureBox();
            wordmark.Image = PayloadProvider.LoadWordmark();
            wordmark.SizeMode = PictureBoxSizeMode.Zoom;
            wordmark.Location = new Point(98, 8);
            wordmark.Size = new Size(720, 78);
            wordmark.Anchor = AnchorStyles.Left | AnchorStyles.Top | AnchorStyles.Right;
            header.Controls.Add(wordmark);

            PictureBox rightEmblem = new PictureBox();
            rightEmblem.Image = PayloadProvider.LoadEmblem();
            rightEmblem.SizeMode = PictureBoxSizeMode.Zoom;
            rightEmblem.Location = new Point(828, 6);
            rightEmblem.Size = new Size(88, 88);
            rightEmblem.Anchor = AnchorStyles.Top | AnchorStyles.Right;
            header.Controls.Add(rightEmblem);

            Label version = new Label();
            version.Location = new Point(98, 91);
            version.Size = new Size(720, 20);
            version.Anchor = AnchorStyles.Left | AnchorStyles.Top | AnchorStyles.Right;
            version.TextAlign = ContentAlignment.MiddleCenter;
            version.ForeColor = Muted;
            version.Font = new Font("Segoe UI", 8.5f, FontStyle.Bold, GraphicsUnit.Point);
            version.Text = "VERSION  " + ProductInfo.Version;
            header.Controls.Add(version);
            return header;
        }

        private static Panel BuildBand(int width, int height)
        {
            Panel panel = new TintedPanel(BandTint);
            panel.Dock = DockStyle.Fill;
            panel.Size = new Size(width, height);
            panel.Margin = new Padding(0, 8, 0, 0);
            panel.Paint += delegate(object sender, PaintEventArgs args)
            {
                Control control = (Control)sender;
                using (Pen pen = new Pen(Color.FromArgb(48, 66, 86)))
                {
                    args.Graphics.DrawRectangle(pen, 0, 0, control.Width - 1, control.Height - 1);
                }
            };
            return panel;
        }

        private static Label BuildHeading(string text)
        {
            Label label = new Label();
            label.AutoSize = true;
            label.Text = text;
            label.ForeColor = Gold;
            label.Font = new Font("Segoe UI", 9.5f, FontStyle.Bold, GraphicsUnit.Point);
            return label;
        }

        private static Label BuildDetailLabel()
        {
            Label label = new Label();
            label.AutoEllipsis = true;
            label.ForeColor = Muted;
            return label;
        }

        private static Label BuildStateLabel()
        {
            Label label = new Label();
            label.TextAlign = ContentAlignment.MiddleCenter;
            label.Font = new Font("Segoe UI", 9.5f, FontStyle.Bold, GraphicsUnit.Point);
            return label;
        }

        private static Button BuildPrimaryButton(string text)
        {
            Button button = new Button();
            button.Text = text;
            button.FlatStyle = FlatStyle.Flat;
            button.FlatAppearance.BorderSize = 1;
            button.FlatAppearance.BorderColor = Gold;
            button.FlatAppearance.MouseOverBackColor = Color.FromArgb(19, 126, 201);
            button.BackColor = Blue;
            button.ForeColor = Color.White;
            button.Font = new Font("Segoe UI", 10f, FontStyle.Bold, GraphicsUnit.Point);
            button.Cursor = Cursors.Hand;
            return button;
        }

        private static Button BuildOutlineButton(string text)
        {
            Button button = new Button();
            button.Text = text;
            button.FlatStyle = FlatStyle.Flat;
            button.FlatAppearance.BorderSize = 1;
            button.FlatAppearance.BorderColor = Gold;
            button.FlatAppearance.MouseOverBackColor = Color.FromArgb(29, 36, 47);
            button.BackColor = Color.FromArgb(9, 13, 19);
            button.ForeColor = Gold;
            button.Font = new Font("Segoe UI", 9f, FontStyle.Bold, GraphicsUnit.Point);
            button.Cursor = Cursors.Hand;
            return button;
        }

        private static Button BuildModeButton(string text)
        {
            Button button = BuildOutlineButton(text);
            button.Font = new Font("Segoe UI", 10f, FontStyle.Bold, GraphicsUnit.Point);
            return button;
        }

        private StoreMode ChooseInitialStore(GameProfile profile)
        {
            if (!ProductInfo.SupportsStore(profile, StoreMode.Xbox))
            {
                return StoreMode.BattleNet;
            }

            return PathDiscovery.FindShaderCaches(profile, StoreMode.Xbox).Count > 0
                ? StoreMode.Xbox
                : StoreMode.BattleNet;
        }

        private void SwitchProfile(GameProfile profile)
        {
            if (worker.IsBusy || selectedProfile == profile)
            {
                return;
            }

            selectedProfile = profile;
            if (!ProductInfo.SupportsStore(selectedProfile, selectedStore))
            {
                selectedStore = StoreMode.BattleNet;
            }

            shaderCachePath = null;
            shaderCachePath = LoadSelectedShaderPath(selectedProfile, selectedStore);
            UpdateModeButtons();
            RefreshLiveStatus();
        }

        private void SwitchStore(StoreMode store)
        {
            if (worker.IsBusy || selectedStore == store)
            {
                return;
            }

            selectedStore = store;
            shaderCachePath = null;
            shaderCachePath = LoadSelectedShaderPath(selectedProfile, selectedStore);
            UpdateModeButtons();
            RefreshLiveStatus();
        }

        private void UpdateModeButtons()
        {
            bool cod25 = selectedProfile == GameProfile.Cod25;
            bool retail = selectedProfile == GameProfile.Mw4Retail;
            bool steamVisible = selectedProfile != GameProfile.Mw4;
            bool xbox = selectedStore == StoreMode.Xbox;
            StyleModeButton(cod25ProfileButton, cod25, Blue);
            StyleModeButton(mw4RetailProfileButton, retail, Blue);
            xboxButton.Text = "XBOX APP";
            xboxButton.Enabled = true;
            StyleModeButton(xboxButton, xbox, Blue);
            StyleModeButton(battleNetButton, selectedStore == StoreMode.BattleNet, Blue);
            StyleModeButton(steamButton, selectedStore == StoreMode.Steam, Blue);
            steamButton.Visible = steamVisible;
            platformLayout.ColumnStyles[1].Width = steamVisible ? 33.333f : 50f;
            platformLayout.ColumnStyles[2].Width = steamVisible ? 33.333f : 50f;
            platformLayout.ColumnStyles[3].SizeType = steamVisible ? SizeType.Percent : SizeType.Absolute;
            platformLayout.ColumnStyles[3].Width = steamVisible ? 33.334f : 0f;
            pathHeading.Text = "DETECTED " + ProductInfo.GetProfileName(selectedProfile) + " " + ProductInfo.GetStoreName(selectedStore).ToUpperInvariant() + " LOCATION";
            installButton.Text = retail
                ? "INSTALL MW4 CONFIG"
                : selectedProfile == GameProfile.Mw4 ? "INSTALL MW4 BETA CONFIG"
                : "INSTALL FOR " + ProductInfo.GetStoreName(selectedStore).ToUpperInvariant();
        }

        private static void StyleModeButton(Button button, bool selected, Color selectedColor)
        {
            button.BackColor = selected ? selectedColor : Color.FromArgb(9, 13, 19);
            button.ForeColor = selected ? Color.White : Gold;
            button.FlatAppearance.BorderColor = Gold;
            button.FlatAppearance.MouseOverBackColor = selected ? selectedColor : Color.FromArgb(29, 36, 47);
            button.FlatAppearance.MouseDownBackColor = selected ? selectedColor : Color.FromArgb(38, 47, 61);
        }

        private void RefreshLiveStatus()
        {
            try
            {
                OperationRequest request = BuildRequest();
                LiveStatus status = ConfigEngine.ReadStatus(request);
                shaderCachePath = request.ShaderCachePath;
                bool retail = selectedProfile == GameProfile.Mw4Retail;
                bool targetExists = !retail || File.Exists(Path.Combine(request.PlayerRoot, ProductInfo.Mw4RetailConfigFile));
                string gameRoot = GetGameRootDisplay(shaderCachePath);
                pathValue.Text = string.IsNullOrWhiteSpace(gameRoot) && retail ? "No verified MW4 cache found. Configuration installation is still available." : gameRoot;
                pathValue.Tag = shaderCachePath;
                openButton.Text = retail ? "CONFIG" : "OPEN";
                openButton.Enabled = Directory.Exists(retail ? request.PlayerRoot : gameRoot);
                installButton.Enabled = !worker.IsBusy && (!retail || targetExists && string.IsNullOrWhiteSpace(status.CpuDetectionError) && status.WorkerSelection != null);

                bool installed = status.AllConfigsInstalled;
                if (installed)
                {
                    SetState(configState, "INSTALLED", Blue);
                    configDetail.Text = status.ConfigFiles.Count == 1
                        ? "The " + ProductInfo.GetProfileName(selectedProfile) + " player configuration file matches the embedded TaC9 configuration."
                        : "Both " + ProductInfo.GetProfileName(selectedProfile) + " player files match the embedded TaC9 configuration.";
                }
                else if (retail && !targetExists)
                {
                    SetState(configState, "FILE MISSING", Gold);
                    configDetail.Text = "Launch MW4 once to create s.1.0.cod26.txt, then close the game and reopen this installer.";
                }
                else if (!status.PlayerRootExists)
                {
                    SetState(configState, "NOT FOUND", Gold);
                    configDetail.Text = "The Call of Duty " + (selectedProfile == GameProfile.Mw4 ? "playersBeta" : "players") + " folder has not been created for this Windows user.";
                }
                else
                {
                    SetState(configState, "READY", Blue);
                    List<string> fileStates = new List<string>();
                    foreach (ConfigFileStatus file in status.ConfigFiles)
                    {
                        fileStates.Add(FormatFileState(file.Name, file.State));
                    }
                    configDetail.Text = string.Join("    ", fileStates.ToArray());
                }

                if (status.ShaderCacheExists)
                {
                    SetState(shaderState, "FOUND", Gold);
                    shaderDetail.Text = status.ShaderFileCount < 0
                        ? "Cache detected. Size is unavailable until the operation runs."
                        : string.Format(CultureInfo.InvariantCulture, "{0:N0} files    {1}", status.ShaderFileCount, FormatBytes(status.ShaderBytes));
                }
                else
                {
                    SetState(shaderState, retail ? "SKIPPED" : "NOT FOUND", Blue);
                    shaderDetail.Text = retail ? "No verified cache found. Shader cleanup will be skipped; the config can still be installed."
                        : "No shader-cache folder exists at the selected " + ProductInfo.GetStoreName(selectedStore) + " location.";
                }

                originalBackupAvailable = status.OriginalBackupExists;
                restoreButton.Enabled = true;
                restoreButton.Text = originalBackupAvailable ? "RESTORE ORIGINAL" : "NO BACKUP YET";
                footerStatus.Text = retail && !targetExists ? "Launch MW4 once and close it before installing its config."
                    : retail && !string.IsNullOrWhiteSpace(status.CpuDetectionError) ? status.CpuDetectionError
                    : installed && !status.ShaderCacheExists
                    ? ProductInfo.GetProfileName(selectedProfile) + " is current for " + ProductInfo.GetStoreName(selectedStore) + "."
                    : "Ready for " + ProductInfo.GetProfileName(selectedProfile) + " on " + ProductInfo.GetStoreName(selectedStore) + ". Call of Duty must be closed.";
            }
            catch (Exception exception)
            {
                installButton.Enabled = false;
                footerStatus.Text = "Status error: " + exception.Message;
            }
        }

        private void InstallButtonClick(object sender, EventArgs e)
        {
            int payloadCount = PayloadProvider.LoadPayloads(selectedProfile).Count;
            string replacementDescription = payloadCount == 1
                ? "replace the current " + ProductInfo.GetProfileName(selectedProfile) + " player configuration file with the TaC9 version"
                : "replace both current " + ProductInfo.GetProfileName(selectedProfile) + " player files with the TaC9 versions";
            DialogResult confirmation = MessageBox.Show(
                this,
                selectedProfile == GameProfile.Mw4Retail
                    ? "The existing s.1.0.cod26.txt will be backed up and replaced, preserving this PC's hardware metadata and applying its CPU worker count. Only a verified MW4 shader cache will be cleared. If no verified cache is found, cleanup is skipped and the config still applies.\n\nMW4 must be closed. Continue?"
                    : "This will preserve the first-seen originals, " + replacementDescription + ", and permanently clear only the selected " + ProductInfo.GetStoreName(selectedStore) + " shader-cache folder.\n\nCall of Duty must be closed. Continue?",
                "Install " + ProductInfo.GetProfileName(selectedProfile) + " TaC9 Configuration",
                MessageBoxButtons.YesNo,
                MessageBoxIcon.Question,
                MessageBoxDefaultButton.Button2);

            if (confirmation == DialogResult.Yes)
            {
                BeginOperation(false);
            }
        }

        private void RestoreButtonClick(object sender, EventArgs e)
        {
            if (!originalBackupAvailable)
            {
                MessageBox.Show(this, "A first-seen backup will be created automatically the first time the TaC9 configuration is installed.", ProductInfo.WindowTitle, MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }

            int payloadCount = PayloadProvider.LoadPayloads(selectedProfile).Count;
            string restoreDescription = payloadCount == 1
                ? "Restore the first-seen version of the player configuration file?"
                : "Restore the first-seen versions of both player files?";
            DialogResult confirmation = MessageBox.Show(
                this,
                restoreDescription + " The current configuration will be backed up first.",
                "Restore Original Configuration",
                MessageBoxButtons.YesNo,
                MessageBoxIcon.Question,
                MessageBoxDefaultButton.Button2);

            if (confirmation == DialogResult.Yes)
            {
                BeginOperation(true);
            }
        }

        private void BeginOperation(bool restore)
        {
            if (worker.IsBusy)
            {
                return;
            }

            string processName;
            if (GameProcessGuard.IsCallOfDutyRunning(out processName))
            {
                MessageBox.Show(this, "Close Call of Duty before continuing. Running process: " + processName, ProductInfo.WindowTitle, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }

            pendingRestore = restore;
            SetBusy(true, restore ? "Restoring the first-seen configuration..." : selectedProfile == GameProfile.Mw4Retail
                ? "Installing MW4 configuration; cleaning only a verified shader cache when available..."
                : "Installing configuration and clearing shader cache...");
            worker.RunWorkerAsync(BuildRequest());
        }

        private void WorkerDoWork(object sender, DoWorkEventArgs e)
        {
            OperationRequest request = (OperationRequest)e.Argument;
            bool needsElevation = !pendingRestore && Directory.Exists(request.ShaderCachePath) && !ElevationSupport.IsAdministrator();
            if (needsElevation)
            {
                e.Result = ElevationSupport.RunElevated(request, false);
            }
            else
            {
                e.Result = pendingRestore ? ConfigEngine.RestoreOriginal(request) : ConfigEngine.Apply(request);
            }
        }

        private void WorkerCompleted(object sender, RunWorkerCompletedEventArgs e)
        {
            SetBusy(false, null);
            if (e.Error != null)
            {
                footerStatus.Text = "Operation failed: " + e.Error.Message;
                MessageBox.Show(this, e.Error.Message, "TaC9 Operation Failed", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            else
            {
                OperationResult result = (OperationResult)e.Result;
                if (result.Success)
                {
                    string cacheSummary = result.ClearedShaderFiles > 0
                        ? string.Format(CultureInfo.InvariantCulture, "\n\nShader cache removed: {0:N0} files ({1}).", result.ClearedShaderFiles, FormatBytes(result.ClearedShaderBytes))
                        : string.Empty;
                    footerStatus.Text = result.Message;
                    MessageBox.Show(this, result.Message + cacheSummary, ProductInfo.WindowTitle, MessageBoxButtons.OK, MessageBoxIcon.Information);
                }
                else
                {
                    footerStatus.Text = "Operation failed: " + result.Message;
                    MessageBox.Show(this, result.Message, "TaC9 Operation Failed", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
            }

            RefreshLiveStatus();
        }

        private void ChangeButtonClick(object sender, EventArgs e)
        {
            using (FolderBrowserDialog dialog = new FolderBrowserDialog())
            {
                dialog.Description = selectedProfile == GameProfile.Mw4Retail
                    ? "Select the MW4 retail game folder, its cod26 folder, or shadercache folder. Shader cleanup is skipped if no verified cache is found."
                    : selectedProfile == GameProfile.Mw4 && selectedStore == StoreMode.Xbox
                    ? "Select the MW4 Beta game folder, Content folder, cod26 folder, or shadercache folder."
                    : selectedProfile == GameProfile.Mw4
                        ? "Select the Call of Duty folder, _beta_ folder, cod26 folder, or shadercache folder."
                        : "Select the Call of Duty folder, _retail_ or Content folder, cod25 folder, or shadercache folder.";
                dialog.ShowNewFolderButton = false;
                string gameRoot = GetGameRootDisplay(shaderCachePath);
                if (Directory.Exists(gameRoot))
                {
                    dialog.SelectedPath = gameRoot;
                }

                if (dialog.ShowDialog(this) == DialogResult.OK)
                {
                    string normalized = PathDiscovery.NormalizeSelectedFolder(selectedProfile, selectedStore, dialog.SelectedPath);
                    if (normalized == null)
                    {
                        string expected = selectedProfile == GameProfile.Mw4Retail
                            ? "Select the MW4 retail installation for the selected launcher, or its cod26 or shadercache folder. Beta and Black Ops 7 paths are not accepted."
                            : selectedProfile == GameProfile.Mw4 && selectedStore == StoreMode.Xbox
                            ? "Select the Call of Duty- Modern Warfare 4- Beta folder or one of its Content, cod26, or shadercache folders."
                            : selectedProfile == GameProfile.Mw4
                                ? "Select the Call of Duty game folder or one of its _beta_, cod26, or shadercache folders."
                                : "Select the Call of Duty game folder or one of its _retail_, Content, cod25, or shadercache folders.";
                        MessageBox.Show(this, expected, ProductInfo.WindowTitle, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                        return;
                    }

                    shaderCachePath = normalized;
                    SaveSelectedShaderPath(selectedProfile, selectedStore, shaderCachePath);
                    RefreshLiveStatus();
                }
            }
        }

        private void OpenButtonClick(object sender, EventArgs e)
        {
            string path = selectedProfile == GameProfile.Mw4Retail ? ProductInfo.GetPlayerRoot(selectedProfile) : GetGameRootDisplay(shaderCachePath);
            if (Directory.Exists(path))
            {
                Process.Start("explorer.exe", "\"" + path + "\"");
            }
        }

        private OperationRequest BuildRequest()
        {
            OperationRequest request = new OperationRequest();
            request.Profile = selectedProfile;
            request.Store = selectedStore;
            request.PlayerRoot = ProductInfo.GetPlayerRoot(selectedProfile);
            request.BackupRoot = ProductInfo.GetBackupRoot(selectedProfile, selectedStore);
            request.ShaderCachePath = shaderCachePath;
            request.SkipGameProcessCheck = false;
            return request;
        }

        private string LoadSelectedShaderPath(GameProfile profile, StoreMode store)
        {
            string settingsPath = GetSettingsPath(profile, store);
            try
            {
                if (File.Exists(settingsPath))
                {
                    string saved = File.ReadAllText(settingsPath).Trim();
                    string resolved = PathDiscovery.ResolveSelectedShaderCache(profile, store, saved);
                    if (resolved != null) return resolved;
                }
            }
            catch
            {
            }

            return PathDiscovery.GetDefaultShaderCache(profile, store);
        }

        private void SaveSelectedShaderPath(GameProfile profile, StoreMode store, string path)
        {
            try
            {
                Directory.CreateDirectory(ProductInfo.DataRoot);
                File.WriteAllText(GetSettingsPath(profile, store), path);
            }
            catch
            {
            }
        }

        private static string GetSettingsPath(GameProfile profile, StoreMode store)
        {
            return Path.Combine(ProductInfo.DataRoot, "selected-" + ProductInfo.GetProfileSlug(profile) + "-" + ProductInfo.GetStoreSlug(store) + "-path.txt");
        }

        private void SetBusy(bool busy, string message)
        {
            installButton.Enabled = !busy;
            restoreButton.Enabled = !busy;
            changeButton.Enabled = !busy;
            openButton.Enabled = !busy;
            cod25ProfileButton.Enabled = !busy;
            mw4RetailProfileButton.Enabled = !busy;
            xboxButton.Enabled = !busy;
            battleNetButton.Enabled = !busy;
            steamButton.Enabled = !busy;
            UseWaitCursor = busy;
            if (!string.IsNullOrWhiteSpace(message))
            {
                footerStatus.Text = message;
            }
        }

        private static void SetState(Label label, string text, Color color)
        {
            label.Text = text;
            label.ForeColor = color.ToArgb() == Gold.ToArgb() ? BackColorValue : Color.White;
            label.BackColor = color;
        }

        private static string FormatFileState(string name, InstalledState state)
        {
            return name + ": " + state.ToString();
        }

        private static string FormatBytes(long bytes)
        {
            if (bytes < 0)
            {
                return "Unavailable";
            }

            string[] units = new string[] { "B", "KB", "MB", "GB", "TB" };
            double value = bytes;
            int unit = 0;
            while (value >= 1024d && unit < units.Length - 1)
            {
                value /= 1024d;
                unit++;
            }

            return value.ToString(value >= 100d || unit == 0 ? "N0" : "N1", CultureInfo.InvariantCulture) + " " + units[unit];
        }

        private string GetGameRootDisplay(string shaderPath)
        {
            try
            {
                return PathDiscovery.GetGameRoot(shaderPath, selectedProfile, selectedStore) ?? shaderPath;
            }
            catch
            {
                return shaderPath;
            }
        }
    }
}
