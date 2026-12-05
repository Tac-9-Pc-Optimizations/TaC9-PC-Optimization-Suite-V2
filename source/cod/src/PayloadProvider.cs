using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace TaC9.CodConfigInstaller
{
    internal sealed class PayloadFile
    {
        public string Name { get; private set; }
        public byte[] Bytes { get; private set; }
        public string Sha256 { get; private set; }

        public PayloadFile(string name, byte[] bytes)
        {
            Name = name;
            Bytes = bytes;
            Sha256 = Hashing.Sha256(bytes);
        }
    }

    internal static class Hashing
    {
        public static string Sha256(byte[] bytes)
        {
            using (SHA256 sha = SHA256.Create())
            {
                return ToHex(sha.ComputeHash(bytes));
            }
        }

        public static string Sha256File(string path)
        {
            using (FileStream stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read))
            using (SHA256 sha = SHA256.Create())
            {
                return ToHex(sha.ComputeHash(stream));
            }
        }

        private static string ToHex(byte[] bytes)
        {
            return BitConverter.ToString(bytes).Replace("-", string.Empty);
        }
    }

    internal static class PayloadProvider
    {
        public const string ExpectedCod25PayloadSha256 = "B9AE9D4327795BFEC13B2EC1771DACE9BC5F6DA49FDCD85AC633E8D8D798FBE2";
        public const string ExpectedMw4PayloadSha256 = "3B9893E68E5E479404F898935F76594C7B117DD7C7C786ED924375439513B4CD";
        public const string ExpectedMw4RetailPayloadSha256 = "10240C6C7A6A50E7B305122DF7DB199CD086085ED8655A8104E6A93091D74C8C";
        public const string ExpectedPayloadSha256 = ExpectedCod25PayloadSha256;

        public static IList<PayloadFile> LoadPayloads()
        {
            return LoadPayloads(GameProfile.Cod25);
        }

        public static IList<PayloadFile> LoadPayloads(GameProfile profile)
        {
            List<PayloadFile> payloads = new List<PayloadFile>();
            string expectedHash;

            if (profile == GameProfile.Mw4Retail)
            {
                payloads.Add(new PayloadFile(ProductInfo.Mw4RetailConfigFile, ReadResource("TaC9.Payload.MW4Retail.s.1.0.cod26.txt")));
                expectedHash = ExpectedMw4RetailPayloadSha256;
            }
            else if (profile == GameProfile.Mw4)
            {
                payloads.Add(new PayloadFile(ProductInfo.Mw4ConfigFile, ReadResource("TaC9.Payload.MW4.s.1.1.bt.cod26.txt")));
                expectedHash = ExpectedMw4PayloadSha256;
            }
            else if (profile == GameProfile.Cod25)
            {
                payloads.Add(new PayloadFile(ProductInfo.ConfigFileZero, ReadResource("TaC9.Payload.s.1.0.cod25.txt0")));
                payloads.Add(new PayloadFile(ProductInfo.ConfigFileOne, ReadResource("TaC9.Payload.s.1.0.cod25.txt1")));
                expectedHash = ExpectedCod25PayloadSha256;
            }
            else throw new InvalidOperationException("Unknown COD game profile.");

            foreach (PayloadFile payload in payloads)
            {
                if (!string.Equals(payload.Sha256, expectedHash, StringComparison.OrdinalIgnoreCase))
                {
                    throw new InvalidDataException("Embedded payload verification failed for " + payload.Name + ".");
                }
            }

            return payloads;
        }

        public static string GetExpectedPayloadHash(GameProfile profile)
        {
            if (profile == GameProfile.Mw4Retail) return ExpectedMw4RetailPayloadSha256;
            if (profile == GameProfile.Mw4) return ExpectedMw4PayloadSha256;
            if (profile == GameProfile.Cod25) return ExpectedCod25PayloadSha256;
            throw new InvalidOperationException("Unknown COD game profile.");
        }

        private static readonly HashSet<string> Mw4HardwareSettings = new HashSet<string>(StringComparer.Ordinal)
        {
            "Monitor", "RefreshRate", "Resolution", "WindowHeight", "WindowWidth", "WindowX", "WindowY", "WindowMaximized",
            "GPUName", "LastUsedGPU", "DisplayDriverVersion", "DisplayDriverVersionRecommended", "GPUDriverVersion",
            "DetectedFrequencyGHz", "DetectedMemoryAmountMB", "LastSavedDriveType", "VoiceOutputDevice", "SoundInputDevice",
            "SoundOutputDevice", "AudioWantedChannelsNumber", "ESSDI"
        };

        private static readonly Regex ConfigAssignment = new Regex(
            @"(?m)^(?<prefix>[\t ]*(?<key>(?<name>[A-Za-z][A-Za-z0-9_]*)(?:@\d+;\d+;\d+)?)[\t ]*=[\t ]*)(?<value>[^\r\n]*?)(?<tail>[\t ]*(?://[^\r\n]*)?)(?<ending>\r?\n|$)");

        internal static PayloadFile PreserveMw4RetailHardware(PayloadFile payload, byte[] destinationBytes)
        {
            if (payload == null || payload.Name != ProductInfo.Mw4RetailConfigFile)
                throw new InvalidDataException("Hardware preservation requires the MW4 retail config.");
            if (destinationBytes == null || destinationBytes.Length == 0 || Array.IndexOf(destinationBytes, (byte)0) >= 0)
                throw new InvalidDataException("The existing MW4 config is empty or has an unsupported encoding. Launch MW4 once to regenerate it.");

            Encoding byteView = Encoding.GetEncoding(28591);
            string source = byteView.GetString(payload.Bytes);
            string destination = byteView.GetString(destinationBytes);
            Dictionary<string, string> values = ReadHardwareValues(destination);
            ReadHardwareValues(source); // Reject ambiguous or malformed protected fields in either file.
            string merged = ConfigAssignment.Replace(source, delegate(Match setting)
            {
                if (!Mw4HardwareSettings.Contains(setting.Groups["name"].Value)) return setting.Value;
                string value;
                // A source machine's GPU/display/device identity must never be installed on another PC.
                // Missing matching hardware keys remain absent so the game can discover them itself.
                if (!values.TryGetValue(setting.Groups["key"].Value, out value)) return string.Empty;
                return setting.Groups["prefix"].Value + value + setting.Groups["tail"].Value + setting.Groups["ending"].Value;
            });
            return new PayloadFile(payload.Name, byteView.GetBytes(merged));
        }

        private static Dictionary<string, string> ReadHardwareValues(string text)
        {
            Dictionary<string, string> values = new Dictionary<string, string>(StringComparer.Ordinal);
            HashSet<string> names = new HashSet<string>(StringComparer.Ordinal);
            foreach (Match setting in ConfigAssignment.Matches(text))
            {
                string name = setting.Groups["name"].Value;
                if (!Mw4HardwareSettings.Contains(name)) continue;
                if (!names.Add(name)) throw new InvalidDataException("The MW4 config contains duplicate hardware settings: " + name + ".");
                values.Add(setting.Groups["key"].Value, setting.Groups["value"].Value);
            }
            int candidates = 0;
            foreach (Match line in Regex.Matches(text, @"(?m)^[\t ]*(?<name>[A-Za-z][A-Za-z0-9_]*)(?=[@\t =]|$)"))
                if (Mw4HardwareSettings.Contains(line.Groups["name"].Value)) candidates++;
            if (candidates != names.Count) throw new InvalidDataException("The MW4 config contains a malformed hardware setting. Launch MW4 once to regenerate it.");
            return values;
        }

        public static IList<PayloadFile> PersonalizePayloads(IList<PayloadFile> verifiedPayloads, int workerCount)
        {
            if (workerCount < 1 || workerCount > 16) throw new ArgumentOutOfRangeException("workerCount");
            List<PayloadFile> result = new List<PayloadFile>();
            foreach (PayloadFile payload in verifiedPayloads)
                result.Add(PersonalizeWorkerCount(payload, workerCount));
            return result;
        }

        internal static PayloadFile PersonalizeWorkerCount(PayloadFile payload, int workerCount)
        {
            if (workerCount < 1 || workerCount > 16) throw new ArgumentOutOfRangeException("workerCount");
            // This single-byte view keeps regex offsets identical to byte offsets. Only the
            // ASCII number is replaced; the original encoding, line endings and other bytes stay intact.
            string text = Encoding.GetEncoding(28591).GetString(payload.Bytes);
            MatchCollection candidates = Regex.Matches(text, @"(?m)^[\t ]*RendererWorkerCount(?=[@\t =]|$)");
            MatchCollection settings = Regex.Matches(text,
                @"(?m)^[\t ]*RendererWorkerCount(?:@\d+;\d+;\d+)?[\t ]*=[\t ]*(?<value>-?\d+)[\t ]*(?://[^\r\n]*)?\r?$");
            int previous;
            if (candidates.Count != 1 || settings.Count != 1 ||
                !int.TryParse(settings[0].Groups["value"].Value, NumberStyles.Integer, CultureInfo.InvariantCulture, out previous) ||
                previous < -1 || previous > 16)
                throw new InvalidDataException("The supplied config must contain one valid RendererWorkerCount setting: " + payload.Name + ".");

            Group value = settings[0].Groups["value"];
            byte[] number = Encoding.ASCII.GetBytes(workerCount.ToString(CultureInfo.InvariantCulture));
            byte[] bytes = new byte[payload.Bytes.Length - value.Length + number.Length];
            Buffer.BlockCopy(payload.Bytes, 0, bytes, 0, value.Index);
            Buffer.BlockCopy(number, 0, bytes, value.Index, number.Length);
            Buffer.BlockCopy(payload.Bytes, value.Index + value.Length, bytes, value.Index + number.Length,
                payload.Bytes.Length - value.Index - value.Length);
            return new PayloadFile(payload.Name, bytes);
        }

        public static Image LoadEmblem()
        {
            return LoadImageResource("TaC9.Assets.Emblem.png");
        }

        public static Image LoadWordmark()
        {
            return LoadImageResource("TaC9.Assets.CodConfigWordmark.png");
        }

        public static Image LoadBackground()
        {
            return LoadImageResource("TaC9.Assets.PcOptimizationsBackground.png");
        }

        private static Image LoadImageResource(string resourceName)
        {
            byte[] bytes = ReadResource(resourceName);
            using (MemoryStream stream = new MemoryStream(bytes))
            using (Image source = Image.FromStream(stream))
            {
                return new Bitmap(source);
            }
        }

        private static byte[] ReadResource(string name)
        {
            Assembly assembly = Assembly.GetExecutingAssembly();
            using (Stream stream = assembly.GetManifestResourceStream(name))
            {
                if (stream == null)
                {
                    throw new InvalidDataException("Embedded resource is missing: " + name);
                }

                using (MemoryStream output = new MemoryStream())
                {
                    stream.CopyTo(output);
                    return output.ToArray();
                }
            }
        }
    }
}
