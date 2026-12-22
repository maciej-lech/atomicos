export image_name := env("IMAGE_NAME", "atomicos")
export default_flavor := env("DEFAULT_FLAVOR", "desktop")
export default_tag := env("DEFAULT_TAG", "stable")
export image_registry := env("IMAGE_REGISTRY", "ghcr.io/maciej-lech")
export bib_image := env("BIB_IMAGE", "ghcr.io/osbuild/bootc-image-builder:latest@sha256:83e1675a3970f7192f73613ddaf7e8654da5b333beaeebb0b1f6bccf21e417ce")
export qemu_image := env("QEMU_IMAGE", "ghcr.io/qemus/qemu:7.50@sha256:e7f6fda52503a546fd649670ba46e4bc23dc6dcef275bc3fac48877fbbc430df")
brewfile_common := "system/common/usr/share/atomicos/Brewfile"
brewfile_desktop := "system/desktop/usr/share/atomicos/Brewfile.desktop"
brew_dump_flags := "--no-describe --no-vscode --no-go --no-cargo --no-uv --no-npm --no-krew"

alias build-vm := build-qcow2
alias rebuild-vm := rebuild-qcow2
alias run-vm := run-vm-qcow2

[private]
default:
    @just --list

# Clean Repo
clean:
    #!/usr/bin/bash
    set -eoux pipefail
    touch _build
    find *_build* -exec rm -rf {} \;
    rm -f previous.manifest.json
    rm -f changelog.md
    rm -f output.env
    rm -rf output/

# Validate flavor name (desktop or server)
[private]
_check-flavor $flavor:
    #!/usr/bin/env bash
    set -euo pipefail
    case "${flavor}" in
        desktop | server) ;;
        *)
            echo "ERROR: unknown flavor '${flavor}' (expected 'desktop' or 'server')" >&2
            exit 1
            ;;
    esac

# Resolve default tag for a flavor (desktop honors DEFAULT_TAG, server uses 'server')
[private]
_default-tag $flavor $tag:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ -n "${tag}" ]]; then
        echo "${tag}"
    elif [[ "${flavor}" == "desktop" ]]; then
        echo "${DEFAULT_TAG:-stable}"
    else
        echo "${flavor}"
    fi

# Create a throwaway local cloud-init NoCloud seed ISO for testing the server VM
# Uses ~/.ssh/id_*.pub by default; set SEED_PASSWORD to opt into password login.
[private]
_make-cloud-init-seed $out_iso:
    #!/usr/bin/env bash
    set -euo pipefail
    seed_dir=$(mktemp -p "${PWD}" -d -t _build-seed.XXXXXXXXXX)
    trap 'rm -rf "${seed_dir}"' EXIT

    shopt -s nullglob
    keys=("${HOME}"/.ssh/id_*.pub)
    shopt -u nullglob
    seed_password="${SEED_PASSWORD:-}"
    if ((${#keys[@]} == 0)) && [[ -z "${seed_password}" ]]; then
        echo "ERROR: no ~/.ssh/id_*.pub keys found; add an SSH public key or set SEED_PASSWORD for local VM testing" >&2
        exit 1
    fi

    cat >"${seed_dir}/meta-data" <<'EOF'
    instance-id: atomicos-server-local
    local-hostname: atomicos-server
    EOF

    {
        cat <<'EOF'
    #cloud-config
    users:
      - name: admin
        groups: [wheel]
        shell: /usr/bin/fish
    EOF
        if [[ -n "${seed_password}" ]]; then
            echo "    lock_passwd: false"
            printf '    plain_text_passwd: %s\n' "$(jq -Rn --arg v "${seed_password}" '$v')"
        else
            echo "    lock_passwd: true"
        fi
        if ((${#keys[@]} > 0)); then
            echo "    ssh_authorized_keys:"
            for pub in "${keys[@]}"; do
                key_line=$(tr -d '\r\n' <"${pub}")
                printf '      - %s\n' "$(jq -Rn --arg k "${key_line}" '$k')"
            done
        fi
        if [[ -n "${seed_password}" ]]; then
            echo "ssh_pwauth: true"
        else
            echo "ssh_pwauth: false"
        fi
    } >"${seed_dir}/user-data"

    if command -v mkisofs >/dev/null; then
        mkisofs -output "${out_iso}" -volid CIDATA -joliet -rock "${seed_dir}/user-data" "${seed_dir}/meta-data"
    elif command -v genisoimage >/dev/null; then
        genisoimage -output "${out_iso}" -volid CIDATA -joliet -rock "${seed_dir}/user-data" "${seed_dir}/meta-data"
    elif command -v xorriso >/dev/null; then
        xorriso -as mkisofs -output "${out_iso}" -volid CIDATA -joliet -rock "${seed_dir}/user-data" "${seed_dir}/meta-data"
    else
        echo "ERROR: mkisofs, genisoimage, or xorriso is required to build the local cloud-init seed ISO" >&2
        exit 1
    fi

# Build the container image for the specified flavor (desktop or server)
build $flavor=default_flavor $target_image=image_name $tag="": (_check-flavor flavor)
    #!/usr/bin/env bash
    set -euo pipefail

    tag="$(just _default-tag "${flavor}" "${tag}")"
    # Avoid rootless podman bind-mounting host NOTIFY_SOCKET into /run/user/<uid>,
    # which leaves an empty mountpoint that fails `bootc container lint --fatal-warnings`.
    unset NOTIFY_SOCKET
    BUILD_ARGS=()
    if [[ -z "$(git status -s)" ]]; then
        BUILD_ARGS+=("--build-arg" "SHA_HEAD_SHORT=$(git rev-parse --short HEAD)")
    fi

    podman build \
        "${BUILD_ARGS[@]}" \
        --pull=newer \
        -f "Containerfile.${flavor}" \
        --tag "${target_image}:${tag}" \
        .

# Split the image into package-based layers for smaller delta updates
rechunk $flavor=default_flavor $target_image=image_name $tag="": (_check-flavor flavor)
    #!/usr/bin/env bash
    set -xeuo pipefail

    tag="$(just _default-tag "${flavor}" "${tag}")"
    # Both base-atomic (desktop) and fedora-bootc (server) ship rpm-ostree, so each
    # image doubles as its own chunker.
    GRAPHROOT="$(podman info --format '{{ '{{.Store.GraphRoot}}' }}')"

    # 90-cleanup.sh empties /var, but rpm-ostree needs a disk-backed /var/tmp
    VARTMP="$(mktemp -p "${PWD}" -d -t _build-rechunk.XXXXXXXXXX)"
    trap 'podman unshare rm -rf "${VARTMP}"' EXIT

    # build-chunked-oci drops the source labels; carry them over except the
    # content hashes it regenerates
    mapfile -t LABELS < <(podman image inspect "${target_image}:${tag}" | jq -r '
      .[0].Labels | to_entries[]
      | select(.key | IN("ostree.commit", "ostree.final-diffid", "rpmostree.inputhash") | not)
      | "--label=\(.key)=\(.value)"')

    podman run --rm --pull=never --privileged \
      --mount=type=image,src="${target_image}:${tag}",target=/rpm-ostree \
      --mount=type=bind,src="${VARTMP}",target=/var/tmp,rw \
      --mount=type=bind,src="${GRAPHROOT}",target=/run/host-container-storage,rw \
      --mount=type=tmpfs,target=/run/rpm-ostree-storage \
      --entrypoint /usr/bin/rpm-ostree \
      "localhost/${target_image}:${tag}" \
      compose build-chunked-oci \
      --max-layers 127 \
      --format-version=2 \
      --bootc \
      --rootfs /rpm-ostree \
      "${LABELS[@]}" \
      --output "containers-storage:[overlay@/run/host-container-storage+/run/rpm-ostree-storage]localhost/${target_image}:${tag}"

# Load image into rootful podman storage if needed
[private]
_rootful_load_image $target_image $tag:
    #!/usr/bin/bash
    set -eoux pipefail

    sudo -v

    if [[ -n "${SUDO_USER:-}" || "${UID}" -eq "0" ]]; then
        echo "Already root or running under sudo, no need to load image from user podman."
        exit 0
    fi

    if podman image exists "${target_image}:${tag}"; then
        USER_IMG_ID=$(podman images -q "${target_image}:${tag}")
        ID=$(sudo podman images -q "${target_image}:${tag}")
        if [[ "$ID" != "$USER_IMG_ID" ]]; then
            COPYTMP=$(mktemp -p "${PWD}" -d -t _build_podman_scp.XXXXXXXXXX)
            sudo TMPDIR="${COPYTMP}" podman image scp "${UID}@localhost::${target_image}:${tag}" "root@localhost::${target_image}:${tag}"
            rm -rf "${COPYTMP}"
        fi
    elif sudo podman image exists "${target_image}:${tag}"; then
        echo "Image only in rootful podman, using it as is."
    else
        sudo podman pull "${target_image}:${tag}"
    fi

# Validate flavor name and image type combination
[private]
_check-flavor-type $flavor $type: (_check-flavor flavor)
    #!/usr/bin/env bash
    set -euo pipefail
    case "${flavor}:${type}" in
        desktop:iso | desktop:qcow2 | desktop:raw | server:qcow2 | server:raw) ;;
        server:iso)
            echo "ERROR: 'iso' images are not supported for the 'server' flavor; use 'qcow2'" >&2
            exit 1
            ;;
        *)
            echo "ERROR: unsupported flavor/type combination '${flavor}:${type}'" >&2
            exit 1
            ;;
    esac

# Build a bootc bootable image using Bootc Image Builder (BIB)
[private]
_build-bib $flavor $target_image $tag $type: (_check-flavor-type flavor type)
    #!/usr/bin/env bash
    set -euo pipefail

    tag="$(just _default-tag "${flavor}" "${tag}")"

    case "${flavor}:${type}" in
        desktop:iso)
            rootfs="btrfs"
            config="images/desktop/iso.toml"
            use_registry_origin=1
            ;;
        desktop:qcow2 | desktop:raw)
            rootfs="btrfs"
            config="images/desktop/disk.toml"
            use_registry_origin=0
            ;;
        server:qcow2 | server:raw)
            rootfs="ext4"
            config="images/server/disk.toml"
            use_registry_origin=1
            ;;
    esac

    just _rootful_load_image "${target_image}" "${tag}"
    sudo -v

    args="--type ${type} "
    args+="--use-librepo=True "
    args+="--rootfs=${rootfs}"

    BUILDTMP=$(mktemp -p "${PWD}" -d -t _build-bib.XXXXXXXXXX)
    trap 'sudo rm -rf "${BUILDTMP}"' EXIT
    mkdir "${BUILDTMP}/output"

    # BIB records the bootc origin from the image reference it is given, so an
    # ISO or server disk image built from a local tag would track localhost/.
    build_image="${target_image}:${tag}"
    config_file="${PWD}/${config}"
    if ((use_registry_origin)); then
        build_image="${image_registry}/${image_name}:${tag}"
        if [[ "${target_image}:${tag}" != "${build_image}" ]]; then
            sudo podman tag "${target_image}:${tag}" "${build_image}"
        fi
    fi
    if [[ "${type}" == "iso" ]]; then
        if ! grep -q '@IMAGE_REF@' "${config}"; then
            echo "ERROR: ${config} lacks the @IMAGE_REF@ sigpolicy switch; installs would skip signature checks" >&2
            exit 1
        fi
        config_file="${BUILDTMP}/config.toml"
        sed "s|@IMAGE_REF@|${build_image}|g" "${config}" >"${config_file}"
    fi

    sudo podman run \
      --rm \
      --privileged \
      --net=host \
      --security-opt label=type:unconfined_t \
      -v "${config_file}:/config.toml:ro" \
      -v "${BUILDTMP}/output:/output" \
      -v /var/lib/containers/storage:/var/lib/containers/storage \
      "${bib_image}" \
      ${args} \
      "${build_image}"

    mkdir -p "output/${flavor}"
    sudo cp -af "${BUILDTMP}"/output/* "output/${flavor}/"
    sudo chown -R "$(id -u):$(id -g)" "output/${flavor}/"

# Build container image and convert it to a bootable disk/ISO image
[private]
_rebuild-bib $flavor $target_image $tag $type: (_check-flavor-type flavor type) (build flavor target_image tag) && (_build-bib flavor target_image tag type)

# Build a QCOW2 virtual machine image
[group('Build Virtual Machine Image')]
build-qcow2 $flavor=default_flavor $target_image=("localhost/" + image_name) $tag="": && (_build-bib flavor target_image tag "qcow2")

# Build a RAW virtual machine image
[group('Build Virtual Machine Image')]
build-raw $flavor=default_flavor $target_image=("localhost/" + image_name) $tag="": && (_build-bib flavor target_image tag "raw")

# Build an ISO installer image (desktop only)
[group('Build Virtual Machine Image')]
build-iso $flavor=default_flavor $target_image=("localhost/" + image_name) $tag="": && (_build-bib flavor target_image tag "iso")

# Rebuild a QCOW2 virtual machine image
[group('Build Virtual Machine Image')]
rebuild-qcow2 $flavor=default_flavor $target_image=("localhost/" + image_name) $tag="": && (_rebuild-bib flavor target_image tag "qcow2")

# Rebuild a RAW virtual machine image
[group('Build Virtual Machine Image')]
rebuild-raw $flavor=default_flavor $target_image=("localhost/" + image_name) $tag="": && (_rebuild-bib flavor target_image tag "raw")

# Rebuild an ISO installer image (desktop only)
[group('Build Virtual Machine Image')]
rebuild-iso $flavor=default_flavor $target_image=("localhost/" + image_name) $tag="": && (_rebuild-bib flavor target_image tag "iso")

# Run a virtual machine with the specified flavor and image type
[private]
_run-vm $flavor $target_image $tag $type: (_check-flavor-type flavor type)
    #!/usr/bin/bash
    set -eoux pipefail

    # BIB output directories follow osbuild export names, not the type.
    # Disk images boot with -snapshot so the guest never writes to the build
    # artifact; the ISO installs onto the container's throwaway disk.
    case "${type}" in
        qcow2) image_file="output/${flavor}/qcow2/disk.qcow2"; boot_mount="/boot.qcow2"; qemu_args="-snapshot" ;;
        raw) image_file="output/${flavor}/image/disk.raw"; boot_mount="/boot.img"; qemu_args="-snapshot" ;;
        iso) image_file="output/${flavor}/bootiso/install.iso"; boot_mount="/boot.iso"; qemu_args="" ;;
        *) echo "ERROR: unknown image type '${type}' (expected qcow2, raw or iso)" >&2; exit 1 ;;
    esac

    if ! command -v podman >/dev/null; then
        echo "ERROR: podman not found" >&2
        exit 1
    fi
    if [[ ! -w /dev/kvm ]]; then
        echo "ERROR: /dev/kvm is missing or not writable (add your user to the kvm group)" >&2
        exit 1
    fi

    if [[ ! -f "${image_file}" ]]; then
        just "build-${type}" "${flavor}" "${target_image}" "${tag}"
    fi

    port=8006
    while grep -q ":${port}" < <(ss -tunalp); do
        port=$((port + 1))
    done
    echo "Using Port: ${port}"
    echo "Connect to http://localhost:${port}"

    run_args=()
    run_args+=(--rm --privileged)
    run_args+=(--publish "127.0.0.1:${port}:8006")
    run_args+=(--env "CPU_CORES=4")
    run_args+=(--env "RAM_SIZE=8G")
    run_args+=(--env "DISK_SIZE=64G")
    run_args+=(--env "BOOT_MODE=uefi")
    run_args+=(--env "TPM=Y")
    run_args+=(--device=/dev/kvm)
    run_args+=(--volume "${PWD}/${image_file}:${boot_mount}")

    seed_tmp=""
    cleanup() {
        if [[ -n "${seed_tmp}" ]]; then
            rm -rf "${seed_tmp}"
        fi
    }
    trap cleanup EXIT

    if [[ "${flavor}" == "server" ]]; then
        seed_tmp=$(mktemp -p "${PWD}" -d -t _build-vm-seed.XXXXXXXXXX)
        just _make-cloud-init-seed "${seed_tmp}/seed.iso"
        run_args+=(--volume "${seed_tmp}/seed.iso:/seed.iso:ro")
        qemu_args="${qemu_args} -drive file=/seed.iso,media=cdrom,readonly=on"
    else
        run_args+=(--env "GPU=Y")
    fi

    [[ -n "${qemu_args}" ]] && run_args+=(--env "ARGUMENTS=${qemu_args}")
    run_args+=("${qemu_image}")

    (sleep 30 && xdg-open "http://localhost:${port}") &
    podman run "${run_args[@]}"

# Run a virtual machine from a QCOW2 image
[group('Run Virtual Machine')]
run-vm-qcow2 $flavor=default_flavor $target_image=("localhost/" + image_name) $tag="": && (_run-vm flavor target_image tag "qcow2")

# Run a virtual machine from a RAW image
[group('Run Virtual Machine')]
run-vm-raw $flavor=default_flavor $target_image=("localhost/" + image_name) $tag="": && (_run-vm flavor target_image tag "raw")

# Run a virtual machine from an ISO (desktop only)
[group('Run Virtual Machine')]
run-vm-iso $flavor=default_flavor $target_image=("localhost/" + image_name) $tag="": && (_run-vm flavor target_image tag "iso")

# Run a virtual machine from a QCOW2 or RAW image using systemd-vmspawn
[group('Run Virtual Machine')]
spawn-vm $flavor=default_flavor rebuild="0" type="qcow2" ram="6G": (_check-flavor flavor)
    #!/usr/bin/env bash
    set -euo pipefail

    case "{{ type }}" in
        qcow2) image_file="output/${flavor}/qcow2/disk.qcow2" ;;
        raw) image_file="output/${flavor}/image/disk.raw" ;;
        *) echo "ERROR: spawn-vm boots qcow2 or raw disk images; use 'just run-vm-iso' for an ISO" >&2; exit 1 ;;
    esac

    for dep in systemd-vmspawn qemu-img; do
        if ! command -v "${dep}" >/dev/null; then
            echo "ERROR: ${dep} not found; use 'just run-vm-{{ type }}' instead" >&2
            exit 1
        fi
    done
    if ! command -v qemu-kvm >/dev/null && ! command -v qemu-system-x86_64 >/dev/null; then
        echo "ERROR: qemu-kvm or qemu-system-x86_64 not found; use 'just run-vm-{{ type }}' instead" >&2
        exit 1
    fi
    if [[ ! -w /dev/kvm ]]; then
        echo "ERROR: /dev/kvm is missing or not writable (add your user to the kvm group)" >&2
        exit 1
    fi

    if [[ "{{ rebuild }}" == 1 ]]; then
        echo "Rebuilding the ${flavor} {{ type }} image"
        just "rebuild-{{ type }}" "${flavor}"
    elif [[ ! -f "${image_file}" ]]; then
        just "build-{{ type }}" "${flavor}"
    fi

    # vmspawn only accepts raw images and writes to them, so boot a scratch copy
    SCRATCH="$(mktemp -p "${PWD}" -d -t _build-vmspawn.XXXXXXXXXX)"
    trap 'rm -rf "${SCRATCH}"' EXIT
    qemu-img convert -p -f "{{ type }}" -O raw "${image_file}" "${SCRATCH}/disk.raw"

    vmspawn_args=(
        -M "bootc-${flavor}"
        --cpus=2
        --ram="$(/usr/bin/numfmt --from=iec <<<"{{ ram }}")"
        --network-user-mode
        --vsock=false
        --pass-ssh-key=false
        -i "${SCRATCH}/disk.raw"
    )
    if [[ "${flavor}" == "server" ]]; then
        just _make-cloud-init-seed "${SCRATCH}/seed.iso"
        vmspawn_args+=(--console=interactive --extra-drive="raw:scsi-cd:${SCRATCH}/seed.iso")
    else
        vmspawn_args+=(--console=gui)
    fi

    systemd-vmspawn "${vmspawn_args[@]}"

# Compare Brewfile with installed packages for the specified flavor
[group('Apps')]
apps-diff $flavor=default_flavor: (_check-flavor flavor)
    #!/usr/bin/env bash
    set -euo pipefail
    export LC_ALL=C
    section() {
        echo "# $1"
        echo "${2:-# none}"
    }
    err=$(mktemp)
    trap 'rm -f "$err"' EXIT
    dump_flags="{{ brew_dump_flags }}"
    if [[ "${flavor}" == "server" ]]; then
        dump_flags+=" --no-cask --no-flatpak"
        listed=$(sort "{{ brewfile_common }}")
    else
        listed=$(sort -u "{{ brewfile_common }}" "{{ brewfile_desktop }}")
    fi
    # shellcheck disable=SC2086
    if ! installed=$(brew bundle dump ${dump_flags} --file=- 2>"$err" | sort); then
        cat "$err" >&2
        exit 1
    fi
    section "Missing (listed, not installed)" "$(comm -23 <(echo "$listed") <(echo "$installed"))"
    echo
    section "Extra (installed, not listed)" "$(comm -13 <(echo "$listed") <(echo "$installed"))"

# Print installed packages in Brewfile format
[group('Apps')]
apps-dump:
    @brew bundle dump {{ brew_dump_flags }} --file=-

# Refresh vendored Flathub descriptor, Terra repo, Terra/Fedora GPG keys and source image cosign keys
update-vendored:
    #!/usr/bin/env bash
    set -euo pipefail
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    keydir=system/common/etc/pki/rpm-gpg

    curl -fsSL -o "$tmp/flathub.flatpakrepo" https://dl.flathub.org/repo/flathub.flatpakrepo

    # Ship disabled and point gpgkey at the vendored key instead of fetching it at install time
    curl -fsSL https://raw.githubusercontent.com/terrapkg/subatomic-repos/main/terra.repo \
        | sed -E -e 's/^enabled=.*/enabled=0/' \
            -e 's|^gpgkey=https://repos\.fyralabs\.com/terra\$releasever/key\.asc$|gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-terra$releasever|' \
        > "$tmp/terra.repo"
    if grep -qE '^gpgkey=.*https?://' "$tmp/terra.repo"; then
        echo "terra.repo: upstream gpgkey format changed, remote key left after rewrite" >&2
        exit 1
    fi

    # Terra signs each Fedora release with its own key; vendor current and next so a rebase works
    fedora=$(sed -nE 's/^FROM .*base-atomic:([0-9]+)@.*/\1/p' Containerfile.desktop)
    server_fedora=$(sed -nE 's/^FROM .*fedora-bootc:([0-9]+)@.*/\1/p' Containerfile.server)
    if [[ "$fedora" != "$server_fedora" ]]; then
        echo "Fedora version mismatch: Containerfile.desktop ($fedora) vs Containerfile.server ($server_fedora)" >&2
        exit 1
    fi
    mkdir "$tmp/keys"
    for release in "$fedora" "$((fedora + 1))"; do
        key="RPM-GPG-KEY-terra$release"
        if curl -fsSL -o "$tmp/keys/$key" "https://repos.fyralabs.com/terra$release/key.asc"; then
            gpg --show-keys "$tmp/keys/$key" >/dev/null
        elif [[ "$release" != "$fedora" && -f "$keydir/$key" ]]; then
            cp "$keydir/$key" "$tmp/keys/"
        elif [[ "$release" == "$fedora" ]]; then
            echo "Missing Terra key for Fedora $release" >&2
            exit 1
        fi
    done

    # Fedora primary key for verifying fedora-bootc base RPMs at build time
    mkdir "$tmp/fedora-gpg"
    fedora_key="RPM-GPG-KEY-fedora-${fedora}-primary"
    curl -fsSL -o "$tmp/fedora-gpg/$fedora_key" "https://src.fedoraproject.org/rpms/fedora-repos/raw/f${fedora}/f/${fedora_key}"
    gpg --show-keys "$tmp/fedora-gpg/$fedora_key" >/dev/null

    # Keys CI verifies Containerfile source images against
    mkdir "$tmp/cosign"
    curl -fsSL -o "$tmp/cosign/quay.io-fedora-atomic-desktops-preview.pub" https://forge.fedoraproject.org/atomic-desktops/bootc-preview/raw/branch/main/quay.io-fedora-atomic-desktops-preview.pub
    curl -fsSL -o "$tmp/cosign/ghcr.io-ublue-os.pub" https://raw.githubusercontent.com/ublue-os/main/main/cosign.pub
    for key in "$tmp/cosign"/*.pub; do
        openssl pkey -pubin -in "$key" -noout
    done

    install -m0644 "$tmp/flathub.flatpakrepo" system/desktop/etc/flatpak/remotes.d/flathub.flatpakrepo
    install -m0644 "$tmp/terra.repo" system/common/etc/yum.repos.d/terra.repo
    rm -f "$keydir"/RPM-GPG-KEY-terra*
    install -m0644 -D -t "$keydir" "$tmp/keys"/*
    rm -f build/gpg/RPM-GPG-KEY-fedora-*
    install -m0644 -D -t build/gpg "$tmp/fedora-gpg"/*
    rm -f .github/cosign/*.pub
    install -m0644 -D -t .github/cosign "$tmp/cosign"/*
    git status --short system/common/etc system/desktop/etc build/gpg .github/cosign

# List shell scripts git tracks: *.sh plus sh/bash shebang scripts under build/ and system/
shell-sources:
    #!/usr/bin/env bash
    set -euo pipefail
    {
        git ls-files '*.sh'
        git ls-files build system | while IFS= read -r f; do
            if [[ -f "$f" && ! -L "$f" ]] && head -n1 "$f" | grep -Eq '^#!\s*(/usr)?/bin/(env\s+)?(ba)?sh(\s|$)'; then
                echo "$f"
            fi
        done
    } | sort -u

# Lint all Bash scripts, Justfiles and Containerfile
lint:
    #!/usr/bin/env bash
    set -eoux pipefail
    if ! command -v shellcheck &> /dev/null; then
        echo "shellcheck could not be found. Please install it."
        exit 1
    fi
    just --unstable --fmt --check -f Justfile
    git ls-files '*.just' | xargs -I{} just --unstable --fmt --check -f {}
    mapfile -t sources < <(just shell-sources)
    shellcheck -x "${sources[@]}"
    if command -v hadolint &> /dev/null; then
        hadolint --config .github/hadolint.yaml Containerfile.desktop Containerfile.server
    else
        echo "hadolint not found, skipping Containerfile lint"
    fi

# Format all Bash scripts and Justfiles
format:
    #!/usr/bin/env bash
    set -eoux pipefail
    if ! command -v shfmt &> /dev/null; then
        echo "shfmt could not be found. Please install it."
        exit 1
    fi
    just --unstable --fmt -f Justfile
    git ls-files '*.just' | xargs -I{} just --unstable --fmt -f {}
    git ls-files '*.sh' | xargs shfmt --write
