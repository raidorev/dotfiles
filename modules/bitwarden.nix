{
  den.aspects.bitwarden.nixos = { pkgs, ... }: {
    environment.systemPackages = [ pkgs.bitwarden-desktop ];
  };
}
