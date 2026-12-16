{
  config,
  lib,
  ...
}:
{
  config = lib.mkMerge [
    { programs.zsh.enable = true; }
    (lib.mkIf config.programs.zsh.enable {
      # ── Shell: zsh ────────────────────────────────────────────────────────
      programs.zsh = {
        dotDir = config.xdg.configHome + "/zsh";
        setOptions = [
          "AUTO_CD"
          "NO_BEEP"
          "NUMERIC_GLOB_SORT"
        ];
        history = {
          path = config.xdg.stateHome + "/zsh/history";
          size = 10000;
          save = 10000;
          append = true;
          share = true;
          extended = true;
          ignoreDups = true;
          ignoreSpace = true;
          saveNoDups = true;
          expireDuplicatesFirst = true;
        };
        initContent = lib.mkMerge [
          (lib.mkIf config.programs.zsh.enableCompletion ''
            # direnv can add or replace Task after compinit has run.
            _go_task() {
              local task_bin=$commands[task] completion
              [[ -n $task_bin ]] || return 1
              if [[ $task_bin != ''${_go_task_bin-} ]]; then
                completion=$("$task_bin" --completion zsh 2>/dev/null) || return 1
                [[ $completion == '#compdef task'$'\n'* ]] || return 1
                eval "$completion" || return 1
                # Task registers _task itself. Keep checking for PATH changes.
                compdef _go_task task
                typeset -g _go_task_bin=$task_bin
              fi
              _task "$@"
            }
            compdef -n _go_task task
          '')
          ''
            # Backspace / Delete のキー設定。
            bindkey '^?' backward-delete-char
            bindkey '^H' backward-delete-char
            if zmodload -F zsh/terminfo +p:terminfo; then
              if [[ -n "''${terminfo[kdch1]:-}" ]]; then
                bindkey "''${terminfo[kdch1]}" delete-char
              fi
            fi
            bindkey '^[[3~' delete-char
          ''
          # Home Manager emits shellAliases at order 1100, between bindings and hooks.
          (lib.mkOrder 1101 ''
            autoload -Uz add-zsh-hook

            # Disable mouse reporting at the shell prompt. Mouse-aware programs re-enable it.
            __disable_mouse_reporting() {
              printf '\033[?1000l\033[?1002l\033[?1003l\033[?1006l' 2>/dev/null
            }
            add-zsh-hook precmd __disable_mouse_reporting
          '')
        ];
        enableCompletion = true;
      };
    })
  ];
}
