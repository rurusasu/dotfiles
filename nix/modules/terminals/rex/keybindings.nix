{ lib, herdrKeys }:
let
  keys = {
    cycle_pane_next = "prefix+tab";
    cycle_pane_previous = "prefix+shift+tab";
    goto = "prefix+g";
    help = "prefix+?";
    settings = "prefix+s";
    toggle_sidebar = "prefix+b";
    workspace_picker = "prefix+w";
  }
  // herdrKeys;

  prefixes = lib.toList (keys.prefix or "ctrl+b");
  toLua = lib.generators.toLua { };
  bind =
    key: action: args:
    "rex.bind(${toLua key}, ${toLua action}${lib.optionalString (args != { }) ", ${toLua args}"})";
  bindKey =
    key: action: args:
    let
      chord = lib.replaceStrings [ "?" ] [ "shift+/" ] key;
      sequences =
        if lib.hasPrefix "prefix+" chord then
          map (prefix: "${prefix}>${lib.removePrefix "prefix+" chord}") prefixes
        else
          [ chord ];
    in
    map (sequence: bind sequence action args) sequences;

  configuredKeys = name: lib.filter (key: key != "") (lib.toList (keys.${name} or [ ]));
  bindAction = name: action: lib.concatMap (key: bindKey key action { }) (configuredKeys name);

  actions = {
    close_pane = "pane.close";
    close_tab = "client.tab.close";
    close_workspace = "session.close";
    copy_mode = "pane.copy_mode.enter";
    cycle_pane_next = "pane.focus_next";
    cycle_pane_previous = "pane.focus_previous";
    goto = "pane.go_to";
    help = "client.palette.toggle";
    move_tab_next = "client.tab.move.forward";
    move_tab_previous = "client.tab.move.backward";
    new_tab = "client.tab.new";
    new_workspace = "session.new";
    next_tab = "client.tab.next";
    next_workspace = "session.next";
    previous_tab = "client.tab.previous";
    previous_workspace = "session.previous";
    reload_config = "client.config.reload";
    rename_pane = "pane.rename";
    rename_tab = "client.tab.rename";
    rename_workspace = "session.rename";
    settings = "client.settings";
    split_horizontal = "pane.split.down";
    split_vertical = "pane.split.right";
    toggle_sidebar = "client.sidebar.toggle";
    workspace_picker = "session.switch";
    zoom = "pane.zoom";
  };

  resizeKeys = configuredKeys "resize_mode";
  directions = {
    left = "h";
    down = "j";
    up = "k";
    right = "l";
  };
in
lib.concatLines (
  lib.concatLists (lib.mapAttrsToList bindAction actions)
  ++ lib.concatLists (
    lib.mapAttrsToList (
      direction: _:
      bindAction "focus_pane_${direction}" "pane.focus.${direction}"
      ++ lib.concatMap (key: bindKey key "pane.resize" { inherit direction; }) (
        configuredKeys "resize_pane_${direction}"
      )
    ) directions
  )
  ++ lib.concatMap (
    key:
    let
      digits = builtins.match ".*([1-9])" key;
    in
    if lib.hasSuffix "1..9" key then
      lib.concatMap (
        index:
        bindKey "${lib.removeSuffix "1..9" key}${toString index}" "client.tab.goto" { inherit index; }
      ) (lib.range 1 9)
    else
      lib.optionals (digits != null) (
        bindKey key "client.tab.goto" { index = lib.toInt (builtins.head digits); }
      )
  ) (configuredKeys "switch_tab")
  ++ lib.optionals (resizeKeys != [ ]) (
    [ ''rex.mode("resize", { exclusive = true })'' ]
    ++ lib.concatMap (key: bindKey key "client.mode.enter" { name = "resize"; }) resizeKeys
    ++ lib.concatLists (
      lib.mapAttrsToList (direction: letter: [
        (bind "resize/${direction}" "pane.resize" { inherit direction; })
        (bind "resize/shift+${direction}" "pane.resize" { inherit direction; })
        (bind "resize/${letter}" "pane.resize" { inherit direction; })
      ]) directions
    )
    ++ map (key: bind "resize/${key}" "client.mode.exit" { }) (
      lib.unique (
        [
          "enter"
          "esc"
        ]
        ++ map (lib.removePrefix "prefix+") resizeKeys
      )
    )
  )
  # A doubled prefix sends the prefix through to the shell or an inner multiplexer.
  ++ map (key: bind "${key}>${key}" "pane.send_key" { inherit key; }) prefixes
)
