# atomicos

# Flavors

* `desktop` (default, also tagged `stable` and `latest`) - Wayland desktop image (`iso`, `qcow2`, `raw`)
* `server` - Headless Proxmox VE / Cloud-Init server image (`qcow2`, `raw`)

# Dependencies

* just
* podman

# Usage

Build container images:

    just build
    just build server

Build bootable images:

    just build-iso
    just build-qcow2 server

Run local VM test:

    just run-vm-qcow2 server
