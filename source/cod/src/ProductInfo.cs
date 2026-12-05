using System;
using System.IO;

namespace TaC9.CodConfigInstaller
{
    internal enum GameProfile
    {
        Cod25,
        Mw4,
        Mw4Retail
    }

    internal enum StoreMode
    {
        Xbox,
        BattleNet,
        Steam
    }

    internal static class ProductInfo
    {
        public const string Version = "1.2.2.1";
        public const string ConfigFileZero = "s.1.0.cod25.txt0";
        public const string ConfigFileOne = "s.1.0.cod25.txt1";
        public const string Mw4ConfigFile = "s.1.1.bt.cod26.txt";
        public const string Mw4RetailConfigFile = "s.1.0.cod26.txt";

        public static string PlayerRoot
        {
            get { return GetPlayerRoot(GameProfile.Cod25); }
        }

        public static string DataRoot
        {
            get
            {
                return Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "TaC9",
                    "COD Config Installer");
            }
        }

        public static string WindowTitle
        {
            get { return "TaC-_-9s COD Config Installer"; }
        }

        public static string GetPlayerRoot(GameProfile profile)
        {
            return Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Activision",
                "Call of Duty",
                profile == GameProfile.Mw4 ? "playersBeta" : "players");
        }

        public static string GetBackupRoot(GameProfile profile, StoreMode store)
        {
            if (profile == GameProfile.Cod25)
            {
                return DataRoot;
            }

            return Path.Combine(DataRoot, profile == GameProfile.Mw4Retail ? "MW4-Retail" : "MW4");
        }

        public static string GetConfigFileZero(GameProfile profile)
        {
            return profile == GameProfile.Mw4Retail ? Mw4RetailConfigFile : profile == GameProfile.Mw4 ? Mw4ConfigFile : ConfigFileZero;
        }

        public static string GetConfigFileOne(GameProfile profile)
        {
            return profile == GameProfile.Cod25 ? ConfigFileOne : string.Empty;
        }

        public static string GetProfileName(GameProfile profile)
        {
            return profile == GameProfile.Cod25 ? "BOPS7" : profile == GameProfile.Mw4 ? "MW4 Beta" : "MW4";
        }

        public static string GetProfileSlug(GameProfile profile)
        {
            return profile == GameProfile.Mw4Retail ? "mw4-retail" : profile == GameProfile.Mw4 ? "mw4" : "cod25";
        }

        public static bool SupportsStore(GameProfile profile, StoreMode store)
        {
            return Enum.IsDefined(typeof(GameProfile), profile) && Enum.IsDefined(typeof(StoreMode), store) &&
                   (store != StoreMode.Steam || profile != GameProfile.Mw4);
        }

        public static bool SupportsShaderCleanup(GameProfile profile)
        {
            return Enum.IsDefined(typeof(GameProfile), profile);
        }

        public static string GetStoreName(StoreMode store)
        {
            return store == StoreMode.Steam ? "Steam" : store == StoreMode.Xbox ? "Xbox App" : "Battle.net";
        }

        public static string GetStoreSlug(StoreMode store)
        {
            return store == StoreMode.Steam ? "steam" : store == StoreMode.Xbox ? "xbox" : "battlenet";
        }
    }
}
