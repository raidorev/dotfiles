# Exposes `nix run .#changelog`: markdown report of upstream release notes for
# every installed package whose version changed between two flake states.
# Needs `gh` authenticated (`gh auth login`, or set `GH_TOKEN`).
{
  perSystem =
    { pkgs, ... }:
    let
      # Applied to `nixosConfigurations`; lists top-level packages per host.
      snapshotExpr = pkgs.writeText "changelog-snapshot.nix" ''
        { cfgs, hosts }:
        let
          force = x: let r = builtins.tryEval (builtins.deepSeq x x); in if r.success then r.value else null;
          strs = x: if builtins.isString x then [ x ] else if builtins.isList x then builtins.filter builtins.isString x else [ ];
          ghRepo =
            url:
            let m = builtins.match "https?://github\\.com/([^/]+)/([^/#?]+).*" url;
            in if m == null then null else builtins.elemAt m 0 + "/" + (builtins.replaceStrings [ ".git" ] [ "" ] (builtins.elemAt m 1));
          firstRepo = urls: builtins.foldl' (acc: u: if acc != null then acc else ghRepo u) null urls;
          info =
            host: p:
            let
              meta = p.meta or { };
              changelog = force (builtins.head (strs (meta.changelog or null) ++ [ null ]));
              homepage = force (builtins.head (strs (meta.homepage or null) ++ [ null ]));
              srcHome = force (builtins.head (strs ((p.src or { }).meta.homepage or null) ++ [ null ]));
            in
            {
              inherit host changelog homepage;
              pname = force (p.pname or null);
              version = force (p.version or null);
              srcRev = force ((p.src or { }).rev or null);
              repo = force (firstRepo (builtins.filter (u: u != null) [ changelog homepage srcHome ]));
            };
          pkgsOf =
            host:
            let
              c = (builtins.getAttr host cfgs).config;
              hm = builtins.concatLists (
                map (u: u.home.packages) (builtins.attrValues (c.home-manager.users or { }))
              );
            in
            map (info host) (builtins.filter (p: builtins.isAttrs p) (c.environment.systemPackages ++ hm));
        in
        builtins.filter (i: i.pname != null && i.version != null) (builtins.concatMap pkgsOf hosts)
      '';
    in
    {
      packages.changelog = pkgs.writeShellApplication {
        name = "changelog";
        runtimeInputs = [
          pkgs.gh
          pkgs.jq
          pkgs.git
          pkgs.coreutils
          pkgs.nix
        ];
        text = ''
          FROM="HEAD"
          HOSTS=()
          SELF_TEST=0
          SUMMARIZE=0

          while [ $# -gt 0 ]; do
            case "$1" in
              --self-test) SELF_TEST=1; shift ;;
              --summarize) SUMMARIZE=1; shift ;;
              --from) FROM="$2"; shift 2 ;;
              -H) HOSTS+=("$2"); shift 2 ;;
              *) echo "usage: changelog [--from REV] [-H HOST]... [--summarize]" >&2; exit 2 ;;
            esac
          done

          # normalize_version TAG: drop everything up to the first digit, "_" -> ".".
          normalize_version() {
            local t="$1"
            t="''${t#"''${t%%[0-9]*}"}"
            printf '%s' "''${t//_/.}"
          }

          # in_range V OLD NEW: true if OLD < V <= NEW (version order).
          in_range() {
            local v="$1" old="$2" new="$3"
            [ "$v" != "$old" ] || return 1
            [ "$(printf '%s\n%s\n' "$old" "$v" | sort -V | tail -n1)" = "$v" ] || return 1
            [ "$(printf '%s\n%s\n' "$v" "$new" | sort -V | tail -n1)" = "$new" ]
          }

          # release_notes REPO OLD NEW: newest-first notes of releases in (OLD, NEW];
          # prints nothing if none matched.
          release_notes() {
            local repo="$1" old="$2" new="$3" rel tag n=0 shown=0 oldest_in_range="" oldest_shown=""
            local releases
            releases="$(gh api "repos/$repo/releases?per_page=100" --jq '.[] | select((.draft or .prerelease) | not) | {tag: .tag_name, body: (.body // "")}' 2>/dev/null)" || return 0
            while IFS= read -r rel; do
              [ -z "$rel" ] && continue
              tag="$(jq -r .tag <<<"$rel")"
              in_range "$(normalize_version "$tag")" "$old" "$new" || continue
              n=$((n + 1))
              oldest_in_range="$tag"
              if [ "$shown" -lt 10 ]; then
                shown=$((shown + 1))
                oldest_shown="$tag"
                printf '#### %s\n\n%s\n\n' "$tag" "$(jq -r .body <<<"$rel")"
              fi
            done <<<"$releases"
            if [ "$n" -gt "$shown" ]; then
              printf '_%d more: https://github.com/%s/compare/%s...%s_\n\n' \
                "$((n - shown))" "$repo" "$oldest_in_range" "$oldest_shown"
            fi
          }

          # commit_titles REPO OLDREV NEWREV [CAP]
          commit_titles() {
            local repo="$1" old="$2" new="$3" cap="''${4:-30}" titles count
            titles="$(gh api "repos/$repo/compare/$old...$new" --jq '.commits[].commit.message | split("\n")[0]' 2>/dev/null)" || return 0
            [ -z "$titles" ] && return 0
            count="$(wc -l <<<"$titles")"
            head -n "$cap" <<<"$titles" | sed 's/^/- /'
            if [ "$count" -gt "$cap" ]; then
              printf -- '- … %d more: https://github.com/%s/compare/%s...%s\n' "$((count - cap))" "$repo" "$old" "$new"
            fi
            echo
          }

          # package_notes: one "### pname old → new" per entry of the changed JSON.
          package_notes() {
            local pkg pname old new repo oldrev newrev link notes
            while IFS= read -r pkg; do
              pname="$(jq -r .pname <<<"$pkg")"
              old="$(jq -r '.old // empty' <<<"$pkg")"
              new="$(jq -r '.new // empty' <<<"$pkg")"
              repo="$(jq -r '.repo // empty' <<<"$pkg")"
              oldrev="$(jq -r '.oldRev // empty' <<<"$pkg")"
              newrev="$(jq -r '.srcRev // empty' <<<"$pkg")"
              link="$(jq -r '.changelog // .homepage // empty' <<<"$pkg")"
              echo "### $pname ''${old:-—} → ''${new:-—}"
              echo
              echo "Progress: $pname" >&2
              if [ -z "$old" ]; then echo "added"; echo; continue; fi
              if [ -z "$new" ]; then echo "removed"; echo; continue; fi
              notes=""
              if [ -n "$repo" ]; then
                if [[ "$new" != *unstable* ]]; then
                  notes="$(release_notes "$repo" "$old" "$new")"
                fi
                if [ -z "$notes" ] && [ -n "$oldrev" ] && [ -n "$newrev" ]; then
                  notes="$(commit_titles "$repo" "$oldrev" "$newrev")"
                fi
              fi
              if [ -n "$notes" ]; then
                printf '%s\n\n' "$notes"
              elif [ -n "$link" ]; then
                echo "No release notes found: $link"
                echo
              else
                echo "No release notes found."
                echo
              fi
            done < <(jq -c '.[]' "$1")
          }

          # flake_inputs OLDLOCK NEWLOCK: changed non-nixpkgs inputs.
          flake_inputs() {
            local row name type owner repo old new
            while IFS= read -r row; do
              name="$(jq -r .name <<<"$row")"
              type="$(jq -r .type <<<"$row")"
              owner="$(jq -r '.owner // empty' <<<"$row")"
              repo="$(jq -r '.repo // empty' <<<"$row")"
              old="$(jq -r '.old // empty' <<<"$row")"
              new="$(jq -r '.new // empty' <<<"$row")"
              echo "### $name ''${old:0:7} → ''${new:0:7}"
              echo
              echo "Progress: input $name" >&2
              if [ "$type" = github ] && [ -n "$old" ]; then
                commit_titles "$owner/$repo" "$old" "$new" 30
              fi
            done < <(jq -c -n --slurpfile o "$1" --slurpfile n "$2" '
              ($o[0].nodes | map_values(.locked.rev // .locked.narHash // null)) as $old
              | $n[0].nodes | to_entries[]
              | select((.key | test("^nixpkgs") | not) and .value.locked != null)
              | {name: .key, type: .value.locked.type, owner: .value.locked.owner,
                 repo: .value.locked.repo, old: $old[.key],
                 new: (.value.locked.rev // .value.locked.narHash)}
              | select(.old != .new)')
          }

          self_test() {
            local fail=0
            check() {
              if [ "$2" != "$3" ]; then echo "FAIL: $1: got '$2', want '$3'" >&2; fail=1; fi
            }
            check "v-prefix" "$(normalize_version v1.2.3)" "1.2.3"
            check "name-prefix" "$(normalize_version foo-1.2.3)" "1.2.3"
            check "underscores" "$(normalize_version release-1_2_3)" "1.2.3"
            if in_range 1.2.4 1.2.3 1.3.0; then :; else echo "FAIL: 1.2.4 in (1.2.3,1.3.0]" >&2; fail=1; fi
            if in_range 1.2.3 1.2.3 1.3.0; then echo "FAIL: 1.2.3 not in (1.2.3,1.3.0]" >&2; fail=1; fi
            if in_range 1.10.0 1.9.0 1.10.0; then :; else echo "FAIL: 1.10.0 in (1.9.0,1.10.0]" >&2; fail=1; fi
            [ "$fail" -eq 0 ] && echo "self-test ok" >&2
            return "$fail"
          }

          # snapshot DIR: JSON of top-level packages, merged by pname across hosts.
          snapshot() {
            local dir="$1" hostlist
            hostlist="[ $(printf '"%s" ' "''${HOSTS[@]}") ]"
            nix eval --json "$dir#nixosConfigurations" \
              --apply "c: ($(cat ${snapshotExpr})) { cfgs = c; hosts = $hostlist; }" \
              | jq 'group_by(.pname)
                    | map({
                        pname: .[0].pname,
                        version: .[0].version,
                        hosts: (map(.host) | unique),
                        changelog: (map(.changelog) | map(select(. != null)) | first),
                        homepage: (map(.homepage) | map(select(. != null)) | first),
                        srcRev: (map(.srcRev) | map(select(. != null)) | first),
                        repo: (map(.repo) | map(select(. != null)) | first)
                      })'
          }

          # changed OLD.json NEW.json: packages whose version differs.
          changed() {
            jq -n --slurpfile o "$1" --slurpfile n "$2" '
              ($o[0] | map({key: .pname, value: .}) | from_entries) as $old
              | ($n[0] | map({key: .pname, value: .}) | from_entries) as $new
              | [ ($old + $new | keys[]) as $k
                  | ($old[$k]) as $a | ($new[$k]) as $b
                  | select(($a.version // null) != ($b.version // null))
                  | ($b // $a) + {pname: $k, old: ($a.version // null), new: ($b.version // null), oldRev: ($a.srcRev // null)}
                ]'
          }

          require_gh() {
            if ! gh auth status >/dev/null 2>&1; then
              echo "error: gh is not authenticated; run \`gh auth login\` or set GH_TOKEN" >&2
              exit 1
            fi
          }

          if [ "$SELF_TEST" -eq 1 ]; then
            self_test
            exit
          fi

          if [ "''${#HOSTS[@]}" -eq 0 ]; then
            mapfile -t HOSTS < <(nix eval --json .#nixosConfigurations --apply builtins.attrNames | jq -r '.[]')
          fi

          tmp="$(mktemp -d)"
          trap 'git worktree remove --force "$tmp/wt" 2>/dev/null || true; rm -rf "$tmp"' EXIT

          echo "Evaluating old state ($FROM)..." >&2
          git worktree add --detach "$tmp/wt" "$FROM" >&2
          snapshot "$tmp/wt" > "$tmp/old.json"
          echo "Evaluating working tree..." >&2
          snapshot . > "$tmp/new.json"
          changed "$tmp/old.json" "$tmp/new.json" > "$tmp/changed.json"

          report() {
              echo "## Packages"
            echo
            echo "| package | old → new | hosts |"
            echo "|---|---|---|"
            jq -r '.[] | "| \(.pname) | \(.old // "—") → \(.new // "—") | \(.hosts | join(", ")) |"' "$tmp/changed.json"
            echo

            require_gh
            if [ "$(jq length "$tmp/changed.json")" -gt 0 ]; then
              echo "## Release notes"
              echo
              package_notes "$tmp/changed.json"
            fi

            git show "$FROM:flake.lock" > "$tmp/old.lock"
            echo "## Flake inputs"
            echo
            flake_inputs "$tmp/old.lock" flake.lock
          }

          if [ "$SUMMARIZE" -eq 1 ] && ! command -v claude >/dev/null; then
            echo "warning: claude not on PATH; printing the raw report" >&2
            SUMMARIZE=0
          fi

          if [ "$SUMMARIZE" -eq 1 ]; then
            report | claude -p --model haiku "Summarize these package updates for a NixOS user. Lead with breaking changes and config-affecting changes, then notable features; one line per package; skip packages with nothing notable."
          else
            report
          fi
        '';
      };
    };
}
