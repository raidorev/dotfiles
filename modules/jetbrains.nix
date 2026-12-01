{ __findFile, ... }:
{
  den.aspects.jetbrains = {
    includes = [
      (<den/unfree> [
        "webstorm"
        "rider"
      ])
      # TODO: https://github.com/NixOS/nixpkgs/issues/590447
      (<den/insecure> [ "rider-2026.2.4" ])
    ];

    homeManager = { pkgs, ... }: {
      home.packages = with pkgs; [
        jetbrains.webstorm
        jetbrains.rider
      ];
    };
  };
}
