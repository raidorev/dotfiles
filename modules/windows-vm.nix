{ inputs, __findFile, ... }:
let
  # Same on every host, so the VM looks identical on the laptop and the PC.
  vm = {
    name = "win11";
    mac = "52:54:00:a1:0b:01";
    ip = "192.168.123.50"; # pinned to `mac` by DHCP below
    bridge = "virbr1";
    dir = "/var/lib/libvirt/images/win11";
    # Point at a Windows 11 ISO for the first install, then set back to null.
    installIso = null;
  };
in
{
  flake-file.inputs.nixvirt = {
    url = "github:AshleyYakeley/NixVirt";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # Declarative Windows VM + `winapp`, which opens single Windows apps as native
  # windows on the host (RDP RemoteApp). Apps register via `windowsVm.apps`.
  #
  # One-time setup inside the guest, per host (the disk itself is not synced):
  #   - load the virtio drivers from the second CD during install
  #   - Settings > System > Remote Desktop: on (needs Windows 11 Pro)
  #   - allow RemoteApp for any program (admin PowerShell):
  #     Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Terminal Server\TSAppAllowList' fDisabledAllowList 1
  # And on the host: secret-tool store --label='Windows VM' service windows-vm user $USER
  den.aspects.windows-vm = {
    includes = [ <libvirt> ];

    nixos =
      let
        nv = inputs.nixvirt.lib;
      in
      {
        imports = [ inputs.nixvirt.nixosModules.default ];

        virtualisation.libvirt = {
          enable = true;
          swtpm.enable = true; # Windows 11 wants a TPM

          # Listing these makes NixVirt own them: unlisted networks/pools are undefined.
          connections."qemu:///system" = {
            networks = [
              {
                definition = nv.network.writeXML (
                  nv.network.templates.bridge {
                    name = "win";
                    uuid = "41f8ad11-8dc9-4cf0-b0f5-95a98aec0a01";
                    bridge_name = vm.bridge;
                    subnet_byte = 123;
                    dhcp_hosts = [ { inherit (vm) mac name ip; } ];
                  }
                );
                active = true;
              }
            ];

            pools = [
              {
                definition = nv.pool.writeXML {
                  inherit (vm) name;
                  uuid = "8319e562-594c-49d7-aa86-58196e045068";
                  type = "dir";
                  target.path = vm.dir;
                };
                active = true;
                volumes = [
                  {
                    definition = nv.volume.writeXML {
                      name = "${vm.name}.qcow2";
                      capacity = {
                        count = 128;
                        unit = "GiB";
                      };
                      target.format.type = "qcow2";
                    };
                  }
                ];
              }
            ];

            domains = [
              {
                definition = nv.domain.writeXML (
                  nv.domain.templates.windows {
                    inherit (vm) name;
                    uuid = "4134d9f7-b4e8-4c31-82b1-8e5fdf328f24";
                    vcpu.count = 4;
                    memory = {
                      count = 8;
                      unit = "GiB";
                    };
                    storage_vol = {
                      pool = vm.name;
                      volume = "${vm.name}.qcow2";
                    };
                    install_vol = vm.installIso;
                    nvram_path = "${vm.dir}/VARS.fd";
                    bridge_name = vm.bridge;
                    net_iface_mac = vm.mac;
                    virtio_net = true;
                    virtio_drive = true;
                    install_virtio = true;
                  }
                );
                # Not autostarted; `winapp` boots it on demand.
              }
            ];
          };
        };

        systemd.tmpfiles.rules = [ "d ${vm.dir} 0755 root root -" ];

        # Guest DHCP/DNS go to libvirt's dnsmasq on the host.
        networking.firewall.trustedInterfaces = [ vm.bridge ];
      };

    homeManager =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        cfg = config.windowsVm;
        user = config.home.username;

        crlf = lib.replaceStrings [ "\n" ] [ "\r\n" ];

        # Every app's script, shared into the guest as \\tsclient\winapp.
        scripts = pkgs.runCommand "windows-vm-apps" { } (
          "mkdir $out\n"
          + lib.concatStrings (
            lib.mapAttrsToList (id: app: ''
              cp ${pkgs.writeText "${id}.cmd" (crlf "@echo off\n${app.script}")} $out/${id}.cmd
            '') cfg.apps
          )
        );

        winapp = pkgs.writeShellApplication {
          name = "winapp";
          runtimeInputs = with pkgs; [
            libvirt
            freerdp
            libsecret
            libnotify
          ];
          text = ''
            vm=${vm.name}
            ip=${vm.ip}

            if [ "''${1:-}" = -h ] || [ "''${1:-}" = --help ]; then
              cat <<'EOF'
            usage: winapp                     full Windows desktop
                   winapp <app>               one of: ${lib.concatStringsSep " " (lib.attrNames cfg.apps)}
                   winapp 'C:\path\to\x.exe'  any Windows program
            EOF
              exit 0
            fi

            # Launched from a desktop entry nobody sees stderr, so also notify.
            say() { echo ":: $1" >&2; notify-send -a "Windows VM" "$1" 2>/dev/null || true; }

            pass=$(secret-tool lookup service windows-vm user ${user}) || {
              say "No RDP password stored. Run: secret-tool store --label='Windows VM' service windows-vm user ${user}"
              exit 1
            }

            if [ "$(virsh -c qemu:///system domstate "$vm" 2>/dev/null)" != running ]; then
              say "Starting Windows…"
              virsh -c qemu:///system start "$vm" >/dev/null
            fi

            up() { timeout 1 bash -c "</dev/tcp/$ip/3389" 2>/dev/null; }
            for _ in $(seq 90); do up && break; sleep 2; done
            up || { say "Windows did not come up (no RDP on $ip)"; exit 1; }

            args=(
              "/v:$ip" "/u:${user}" "/p:$pass"
              /cert:tofu +clipboard /sound /dynamic-resolution
              "/drive:winapp,${scripts}"
              ${lib.concatMapStringsSep " " (n: ''"/drive:${n},${cfg.shares.${n}}"'') (
                lib.attrNames cfg.shares
              )}
            )
            if [ -n "''${1:-}" ]; then
              if [ -f "${scripts}/$1.cmd" ]; then
                cmd='C:\Windows\System32\cmd.exe' share='\\tsclient\winapp'
                args+=("/app:program:$cmd,cmd:/c $share\\$1.cmd")
              else
                args+=("/app:program:$1")
              fi
            fi

            # Via stdin so the password never shows up in `ps`.
            printf '%s\n' "''${args[@]}" | xfreerdp /args-from:stdin
          '';
        };
      in
      {
        options.windowsVm = {
          apps = lib.mkOption {
            description = "Windows apps to launch with `winapp <id>`, each with a desktop entry.";
            default = { };
            type = lib.types.attrsOf (
              lib.types.submodule (
                { name, ... }:
                {
                  options = {
                    name = lib.mkOption {
                      type = lib.types.str;
                      default = name;
                    };
                    script = lib.mkOption {
                      type = lib.types.lines;
                      description = "cmd.exe batch run in the guest. End with `start \"\" app.exe`.";
                    };
                  };
                }
              )
            );
          };

          shares = lib.mkOption {
            description = "Host folders visible in the guest as \\\\tsclient\\<name>.";
            type = lib.types.attrsOf lib.types.str;
            default.dev = "${config.home.homeDirectory}/dev";
          };
        };

        config = {
          home.packages = [ winapp ];

          xdg.desktopEntries = {
            windows = {
              name = "Windows";
              comment = "Windows VM desktop";
              exec = "winapp";
              icon = "computer";
              categories = [ "System" ];
            };
          }
          // lib.mapAttrs (id: app: {
            inherit (app) name;
            comment = "Windows app (runs in the VM)";
            exec = "winapp ${id}";
            icon = "applications-development";
            categories = [ "Development" ];
          }) cfg.apps;
        };
      };
  };
}
