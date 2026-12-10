{ __findFile, ... }:
{
  den.aspects.qmk = {
    includes = [ (<den/unfree> [ "via" ]) ];

    nixos = { pkgs, ... }: {
      hardware.keyboard.qmk.enable = true;
      services.udev.packages = [ pkgs.via ];
    };

    homeManager = { pkgs, ... }: {
      home.packages = [ pkgs.via ];
    };
  };
}
