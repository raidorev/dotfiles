{ inputs, ... }:
{
  flake-file.inputs.luciole.url = "github:noctalia-dev/luciole";

  den.aspects.luciole.nixos = { pkgs, ... }: {
    imports = [ inputs.luciole.nixosModules.default ];

    nix.settings = {
      extra-substituters = [ "https://noctalia.cachix.org" ];
      extra-trusted-public-keys = [
        "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      ];
    };

    programs.luciole.enable = true;
    services.gvfs.enable = true;

    xdg.portal = {
      enable = true;
      extraPortals = with pkgs; [
        inputs.luciole.packages.${stdenv.hostPlatform.system}.default
        xdg-desktop-portal-gtk
      ];
      config.common = {
        default = [ "gtk" ];
        "org.freedesktop.impl.portal.FileChooser" = [
          "luciole"
          "gtk"
        ];
      };
    };
  };
}
