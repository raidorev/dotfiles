{ __findFile, ... }:
{
  den.aspects.hosts.desktop = {
    includes = [
      <hosts/base>
      <bluetooth>
      <keyd>
      <pipewire>
      <power>
      <wayland>
    ];

    nixos = { pkgs, ... }: {
      boot = {
        loader = {
          limine.resolution = "2560x1440";
          efi.canTouchEfiVariables = true;
        };
        plymouth.enable = true;
      };
      environment.systemPackages = [ pkgs.trayscale ];
    };

    # Every user on a desktop host gets the desktop session and apps.
    provides.to-users = {
      includes = [
        <ghostty>
        <firefox>
        <zed>
        <stylix>
        <niri>
        <umbriel>
        <noctalia>
        <luciole>
        <helium>
        <llms>
        <vesktop>
        <kenku-fm>
        <jetbrains>
        <libvirt>
        <samba>
        <solaar>
        <qmk>
        <bitwarden>

        <thunar>
        <zathura>
        <qbittorrent>
        <flatpak>

        <media>
        <obsidian>
        <thunderbird>

        <gaming>
        <steam>

        <spotify>

        <plumsail>
        <forms-designer>
      ];

      homeManager = { pkgs, ... }: {
        xdg.mimeApps.enable = true;

        home.packages = with pkgs; [
          telegram-desktop
          zapzap
          kitty
          calibre
          unetbootin
          super-productivity
        ];
      };
    };
  };
}
