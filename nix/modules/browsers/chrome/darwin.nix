{
  config,
  lib,
  pkgs,
  ...
}:
let
  user = config.system.primaryUser;
  home = config.home-manager.users.${user};
  chromeEnabled = home.programs.chromium.enable;
  chromeApp = "/Applications/Google Chrome.app";
  extensionEnabled =
    chromeEnabled
    && home.programs.codex.enable
    && (home.programs.codex.settings.plugins."chrome@openai-bundled".enabled or false);
  extensionId = "hehggadaopoacecdllhhajmbjkdcmajg";
  googleDirectory = "/Library/Application Support/Google";
  chromeDirectory = "${googleDirectory}/Chrome";
  extensionsDirectory = "${chromeDirectory}/External Extensions";
  destination = "${extensionsDirectory}/${extensionId}.json";
  preferences = (pkgs.formats.json { }).generate "codex-chrome-extension.json" {
    external_update_url = "https://clients2.google.com/service/update2/crx";
  };
in
{
  home-manager.users.${user} =
    { lib, ... }:
    {
      programs.chromium.package = null;
      home.activation.registerChromeApplication = lib.mkIf chromeEnabled (
        lib.hm.dag.entryAfter [ "copyApps" ] ''
          run /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
            -f ${lib.escapeShellArg chromeApp}
        ''
      );
    };

  system.activationScripts.postActivation.text = lib.mkBefore (
    lib.optionalString chromeEnabled ''
      (
        chromeApp=${lib.escapeShellArg chromeApp}
        verifyChrome() {
          /usr/bin/codesign --verify --deep "$@" \
            --test-requirement='=identifier "com.google.Chrome" and anchor apple generic and certificate leaf[subject.OU] = "EQHXZ8M8AV"' \
            "$chromeApp"
        }
        if [[ -L "$chromeApp" ]]; then
          printf >&2 'Chrome application destination is a symbolic link: %s\n' "$chromeApp"
          exit 1
        fi
        if [[ -d "$chromeApp" && ! -O "$chromeApp" ]]; then
          # Finder metadata from an existing installation is removed after synchronization.
          verifyChrome --strict=symlinks
          /usr/sbin/chown root:wheel "$chromeApp"
        fi
        /bin/mkdir -p "$chromeApp"
        ${lib.getExe pkgs.rsync} --recursive --checksum --perms --links --copy-unsafe-links \
          --specials --delete --owner --group --chown=root:wheel --chmod=u+w,go-w \
          ${lib.escapeShellArg "${pkgs.google-chrome}/Applications/Google Chrome.app/"} "$chromeApp/"
        /usr/bin/xattr -rsd com.apple.FinderInfo "$chromeApp"
        /usr/bin/xattr -rsd com.apple.ResourceFork "$chromeApp"
        verifyChrome --strict
      )
    ''
    # Chrome checks that the machine-wide preference is a real, root-owned file.
    + ''
      (
        chromeExtension=${lib.escapeShellArg destination}
        if ${lib.boolToString extensionEnabled} || [[ -e "$chromeExtension" ]]; then
          for chromeDir in ${
            lib.escapeShellArgs [
              "/Library"
              "/Library/Application Support"
              googleDirectory
              chromeDirectory
              extensionsDirectory
            ]
          }; do
            if [[ ! -e "$chromeDir" && ! -L "$chromeDir" ]]; then
              /usr/bin/install -d -o root -g wheel -m 0755 "$chromeDir"
            fi
            read -r owner group mode <<< "$(/usr/bin/stat -f '%Su %Sg %Lp' "$chromeDir")"
            if [[ ! -d "$chromeDir" || -L "$chromeDir" || $owner != root || ( $group != wheel && $group != admin ) ]] \
              || (( 8#$mode & 0002 )); then
              printf >&2 'Chrome extension directory has unsupported ownership or permissions: %s\n' "$chromeDir"
              exit 1
            fi
          done
          if [[ -L "$chromeExtension" || ( -e "$chromeExtension" && ! -f "$chromeExtension" ) ]]; then
            printf >&2 'Chrome extension preference must be a regular file: %s\n' "$chromeExtension"
            exit 1
          fi
          ${
            if extensionEnabled then
              ''
                /usr/bin/install -C -o root -g wheel -m 0644 ${preferences} "$chromeExtension"
              ''
            else
              ''
                if /usr/bin/cmp -s ${preferences} "$chromeExtension"; then
                  /bin/rm "$chromeExtension"
                fi
              ''
          }
        fi
      )
    ''
  );
}
