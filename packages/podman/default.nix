{ pkgs }:

# Podman - open-source (Apache-2.0) replacement for Docker Desktop.
#
# The container engine runs in a Podman machine VM (Apple Virtualization via
# vfkit, which nixpkgs' podman wrapper already puts on its PATH). The Docker
# CLI, compose and buildx - all Apache-2.0 - talk to it through Podman's
# Docker-compatible API socket, so `docker`, `docker compose` and the `dc`
# alias keep working unchanged.
#
# The VM is NOT started automatically; start/stop it on demand:
#   podman machine start
#   podman machine stop
#
# `podman-apply` (activationCommand) is idempotent:
#   - creates the machine on first run (rootful, sized like the old Docker
#     Desktop VM) and disables SELinux labelling inside it, so mounting
#     /var/run/docker.sock into containers (Testcontainers, Traefik, ...) works
#   - creates a `podman` docker context and switches to it when first created
#   - points ~/.docker/cli-plugins/docker-{compose,buildx} at the Nix plugins
#     (Docker Desktop's are symlinks into /Applications/Docker.app)
#
# Rootful and rootless machines keep separate image/volume storage, so the
# mode is chosen once here; changing it later looks like lost data.

let
  inherit (pkgs) lib;
  dotfilesLib = import ../../lib { inherit pkgs; };

  machineName = "podman-machine-default";
  contextName = "podman";

  # Matches Docker Desktop's previous Resource Allocation settings.
  machine = {
    cpus = 10;
    memoryMiB = 8192;
    swapMiB = 1024;
    diskGiB = 60;
  };

  podman = pkgs.podman;
  docker = pkgs.docker;
  plugins = [ pkgs.docker-compose pkgs.docker-buildx ];

  # ~/.nix-profile only links bin/share/etc, so re-expose the CLI plugins
  # under share/ to give ~/.docker/cli-plugins a stable, upgrade-proof target.
  cliPlugins = pkgs.runCommand "docker-cli-plugins" { } ''
    mkdir -p $out/share/docker/cli-plugins
    ${lib.concatMapStringsSep "\n" (p: ''
      for f in ${p}/libexec/docker/cli-plugins/*; do
        ln -s "$f" $out/share/docker/cli-plugins/
      done
    '') plugins}
  '';

  podmanApply = pkgs.writeShellScriptBin "podman-apply" ''
    set -euo pipefail
    podman=${podman}/bin/podman
    docker=${docker}/bin/docker

    # --- CLI plugins --------------------------------------------------------
    plugin_dir="''${DOCKER_CONFIG:-$HOME/.docker}/cli-plugins"
    profile_plugins="$HOME/.nix-profile/share/docker/cli-plugins"
    mkdir -p "$plugin_dir"
    for name in docker-compose docker-buildx; do
      link="$plugin_dir/$name"
      target="$profile_plugins/$name"
      if [ -L "$link" ]; then
        current=$(readlink "$link")
        [ "$current" = "$target" ] && continue
        # Only take over Docker Desktop's links; leave anything else alone.
        if [[ "$current" != /Applications/Docker.app/* ]]; then
          echo "[WARN] $link -> $current is not Docker Desktop's, leaving it alone"
          continue
        fi
      elif [ -e "$link" ]; then
        echo "[WARN] $link is a regular file, leaving it alone"
        continue
      fi
      ln -sfn "$target" "$link"
      echo "[INFO] Linked $link -> $target"
    done

    # --- Podman machine -----------------------------------------------------
    if ! "$podman" machine inspect ${machineName} >/dev/null 2>&1; then
      echo "[INFO] Creating Podman machine ${machineName} (downloads the VM image once)"
      "$podman" machine init \
        --rootful \
        --cpus ${toString machine.cpus} \
        --memory ${toString machine.memoryMiB} \
        --swap ${toString machine.swapMiB} \
        --disk-size ${toString machine.diskGiB} \
        ${machineName}
      "$podman" machine start ${machineName}
      # Persisted in the VM's /etc, survives restarts.
      "$podman" machine ssh ${machineName} \
        'sudo mkdir -p /etc/containers/containers.conf.d && printf "[containers]\nlabel = false\n" | sudo tee /etc/containers/containers.conf.d/90-dotfiles.conf >/dev/null'
      "$podman" machine stop ${machineName}
      echo "[INFO] Machine created and stopped; run 'podman machine start' when needed"
    fi

    # --- Docker context -----------------------------------------------------
    # Socket lives in the per-user temp dir ($TMPDIR, from launchd).
    socket="$(getconf DARWIN_USER_TEMP_DIR)podman/${machineName}-api.sock"
    if ! "$docker" context inspect ${contextName} >/dev/null 2>&1; then
      "$docker" context create ${contextName} \
        --description "Podman machine ${machineName}" \
        --docker "host=unix://$socket" >/dev/null
      "$docker" context use ${contextName} >/dev/null
      echo "[INFO] Created and switched to docker context '${contextName}'"
    elif [ "$("$docker" context inspect ${contextName} --format '{{.Endpoints.docker.Host}}')" != "unix://$socket" ]; then
      "$docker" context update ${contextName} --docker "host=unix://$socket" >/dev/null
      echo "[INFO] Updated docker context '${contextName}' socket"
    fi
  '';

in
pkgs.symlinkJoin {
  name = "podman-configured-${podman.version}";
  paths = [ podman docker cliPlugins podmanApply ] ++ plugins;

  passthru = {
    unwrapped = podman;
    inherit (podman) version;
    # Consumed by lib.mkDotfilesApply.
    activationCommand = "podman-apply";
  };

  meta = dotfilesLib.mkMeta {
    description = "Podman with Docker CLI, compose and buildx wired to the Podman machine";
    homepage = "https://podman.io";
    license = lib.licenses.asl20;
    mainProgram = "podman";
  };
}
