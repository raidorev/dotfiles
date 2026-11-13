{ __findFile, lib, ... }:
{
  den.default.nixos.system.stateVersion = "26.11";
  den.default.homeManager.home.stateVersion = "26.11";
  den.default.includes = [ <den/hostname> ];

  den.schema.host.includes = [ <den/user-aspects> ];
  den.migrations.user-host-content.acknowledged = true;

  # enable hm by default
  den.schema.user.classes = lib.mkDefault [ "homeManager" ];
}
