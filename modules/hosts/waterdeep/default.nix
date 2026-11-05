{ __findFile, ... }:
{
  den.aspects.waterdeep = {
    includes = [
      <hosts/desktop>
      <nvidia>
      <podman>
      <wifi>
    ];

    nixos = {
      imports = [ ./_hardware-configuration.nix ];

      programs.appimage = {
        enable = true;
        binfmt = true;
      };
    };

    homeManager = { config, ... }: {
      programs.niri.settings.outputs."DP-1" = {
        mode = {
          width = 2560;
          height = 1440;
        };
        backdrop-color = config.lib.stylix.colors.base00;
      };
      programs.umbriel.settings.output."DP-1".mode = "2560x1440";
    };
  };
}
