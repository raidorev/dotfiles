{
  # TP-Link 2357:0138 USB dongle (rtw88_8822bu)
  den.aspects.wifi.nixos = {
    boot.extraModprobeConfig = ''
      options rtw88_core disable_lps_deep=1
      options cfg80211 ieee80211_regdom=RS
    '';
    networking.networkmanager.wifi.powersave = false;
  };
}
