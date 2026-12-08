# rclone + 本地 crypt，对齐 OpenList /crypt-store
# 密码/盐走 sops（/run/secrets/...），不进 nix store。
#
# 依赖（NixOS 侧，见本文件底部注释）：
#   sops.secrets."rclone-crypt-password"
#   sops.secrets."rclone-crypt-salt"
# 内容必须是 OpenList Crypt 创建时的「明文」密码/盐（不要 ___Obfuscated___ 前缀）。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  home = "/run/media/msdone/Seagate";
  # 明文暂存 / 密文输出（百度客户端上传 encrypted/ 内容到网盘 crypt-store/）
  plainDir = "${home}/fps/plain";
  encryptedDir = "${home}/fps/encrypted";

  # 系统 sops-nix 解密路径
  passwordFile = "/run/secrets/rclone-crypt-password";
  saltFile = "/run/secrets/rclone-crypt-salt";
in
{
  programs.rclone = {
    enable = true;
    package = pkgs.rclone;

    # 系统级 sops-nix 在 boot 时写好 /run/secrets；用户登录后 oneshot 再渲染 conf。
    # 若偶发「Secret not found」，先确保已 nixos-rebuild 且 age key 可用。
    remotes = {
      # 纯本地目录（可选）：方便 rclone ls local-plain: 等
      local-plain = {
        config = {
          type = "local";
          nounc = true;
        };
      };

      local-encrypted = {
        config = {
          type = "local";
          nounc = true;
        };
      };

      # 与 OpenList Crypt 对齐的本地加密层
      # remote 指向「密文落地目录」；逻辑路径用 crypt-local:B/d.mp4
      crypt-local = {
        config = {
          type = "crypt";
          # 密文写到这里；再把该目录内容上传到百度 crypt-store/
          remote = encryptedDir;
          filename_encryption = "standard";
          directory_name_encryption = true;
          # OpenList 默认 base64；不设会与网盘已有密文对不上
          filename_encoding = "base64";
          # 可选：与 OpenList 一致
          # suffix = ".bin";  # 仅 filename_encryption=off 时有意义
        };
        secrets = {
          # rclone-config.service 会 cat 这些文件并 config update（自动 obscure）
          password = passwordFile;
          password2 = saltFile;
        };
      };
    };
  };

  # 工作目录
  home.activation.rcloneCryptDirs = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p ${lib.escapeShellArg plainDir} ${lib.escapeShellArg encryptedDir}
    chmod 700 ${lib.escapeShellArg "${home}/crypt-work"} \
              ${lib.escapeShellArg plainDir} \
              ${lib.escapeShellArg encryptedDir} || true
  '';

  # 常用别名（zsh 里直接用）
  home.shellAliases = {
    # 加密单个文件到 crypt 根：rclone-crypt-put ./a.mp4
    rclone-crypt-put = "rclone copy --progress";
    # 列解密视图
    rclone-crypt-ls = "rclone ls crypt-local:";
    rclone-crypt-tree = "rclone tree crypt-local:";
  };

  # 可选：说明文件（不进 conf）
  home.file."crypt-work/README.md".text = ''
    # crypt-work

    - `plain/`      可选：放待加密明文
    - `encrypted/`  rclone crypt-local 输出的密文（上传到百度 **crypt-store/**）

    ## 与 OpenList 对齐

    | 项 | 值 |
    |----|-----|
    | remote 名 | crypt-local |
    | 文件名加密 | standard |
    | 目录名加密 | true |
    | filename_encoding | base64 |
    | 百度目录 | crypt-store （OpenList: /baidu/crypt-store → /crypt-store） |

    ## 命令

    ```bash
    # 加密到根
    rclone copy -P ./a.mp4 crypt-local:

    # 增量：只加密 B/d.mp4（本地不必有 a/c）
    rclone copy -P ./d.mp4 crypt-local:B/

    # 查看（解密视角）
    rclone ls crypt-local:
    rclone ls crypt-local:B/

    # 真实乱码文件
    ls -la ~/crypt-work/encrypted
    ```

    然后用百度客户端把 `encrypted/` 里**对应乱码**传到网盘 `crypt-store/`。
    OpenList 打开 **/crypt-store** 刷新即可解密播放。

    ## 密钥

    明文密码/盐在 sops：
    - /run/secrets/rclone-crypt-password
    - /run/secrets/rclone-crypt-salt

    切换用户会话后若 conf 未生成：
    `systemctl --user start rclone-config.service`
  '';
}
