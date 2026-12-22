# atomicos

# Flavors

* `desktop` (default, tagged `stable` / `latest` / `desktop`) - Wayland desktop image (`iso`, `qcow2`, `raw`)
* `server` - Headless Proxmox VE / Cloud-Init server image (`qcow2`, `raw`)

# Dependencies

* just
* podman

# Usage

Recipes take `[flavor] [target_image] [tag]` (defaulting to `desktop` with `DEFAULT_TAG=stable`, or `server` with tag `server`). Bootable artifacts are written under `output/<flavor>/`.

Build container images:

    just build
    just build server

Build bootable images:

    just build-iso
    just build-qcow2 server

Run local VM test (server auto-generates a local Cloud-Init seed using `~/.ssh/id_*.pub`, or set `SEED_PASSWORD` to opt into password login):

    just run-vm-qcow2 server
