#!/usr/bin/env bash
# ==============================================================================
# HiSilicon Kirin 659 (Hi6250) Linux 4.9 Phenix Kernel Builder
# Single Source of Truth for Local (WSL2/Linux) and GitHub Actions CI
# ==============================================================================
set -euo pipefail

BOLD='\033[1m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

log_info()    { echo -e "${BLUE}[*]${NC} $*"; }
log_success() { echo -e "${GREEN}[+]${NC} ${BOLD}$*${NC}"; }
log_warn()    { echo -e "${YELLOW}[!]${NC} $*"; }
log_error()   { echo -e "${RED}[-] ERROR:${NC} $*" >&2; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Pinned Build Metadata & Supply-Chain Integrity
KSU_VERSION_TAG="v3.4.2"
KSU_VERSION_CODE="33355"
KSU_APK_NAME="KernelSU_Next_${KSU_VERSION_TAG}_${KSU_VERSION_CODE}.apk"
KSU_APK_URL="https://github.com/KernelSU-Next/KernelSU-Next/releases/download/${KSU_VERSION_TAG}/KernelSU_Next_${KSU_VERSION_TAG}_${KSU_VERSION_CODE}-release.apk"
KSU_APK_SHA256="774a5511f7034a4930e881114e202319cbdc34c5aaaa5c7c6b6d2902364e4c58"

ANYKERNEL3_REPO="https://github.com/osm0sis/AnyKernel3.git"
ANYKERNEL3_COMMIT="41f04bdb4ee30a44e429c2c1131d5e8bb32b15f1"

GCC8_NAME="gcc-arm-8.3-2019.03-x86_64-aarch64-linux-gnu"
GCC8_TAR="${GCC8_NAME}.tar.xz"
GCC8_URL="https://developer.arm.com/-/media/Files/downloads/gnu-a/8.3-2019.03/binrel/${GCC8_TAR}"

TOOLCHAIN_DIR="${TOOLCHAIN_DIR:-${SCRIPT_DIR}/toolchain}"
OUT_DIR="${SCRIPT_DIR}/out"
OUT_IMAGES_DIR="${SCRIPT_DIR}/out_images"
DEFCONFIG_FILE="arch/arm64/configs/phenix_defconfig"

# Kirin 659 Memory Offsets & Base Addresses
KIRIN_OFFSETS="--base 0x00478000 --kernel_offset 0x00008000 --ramdisk_offset 0x0ff88000 --second_offset 0x00e88000 --tags_offset 0x07988000 --header_version 0"
CMDLINE_COMMON="loglevel=4 coherent_pool=512K page_tracker=on slub_min_objects=12 unmovable_isolate1=2:192M,3:224M,4:256M printktimer=0xfff0a000,0x534,0x538 buildvariant=user"

FAST_MODE=0
CI_MODE=0
CLEAN_BUILD=0
FORCE_DEFCONFIG=0
CHECK_ONLY=0
STRICT_WARNINGS=0
TOOLCHAIN_MODE="${TOOLCHAIN_MODE:-gcc8}"

usage() {
    cat <<USAGE
Usage: ./build.sh [OPTIONS]

Options:
  -f, --fast               Fast local test build: incremental compile + permissive .img only
  -c, --clean              Clean out/ directory before building
  -d, --defconfig          Force regenerate out/.config from phenix_defconfig
      --ci                 CI release mode (full build + GitHub Actions outputs if GITHUB_ENV set)
      --check-config       Regenerate out/.config and verify Kirin 659 invariants only (no compile)
      --toolchain <mode>   Select toolchain: gcc8 (default), gcc-sys, clang
      --strict-warnings    Do not pass global KCFLAGS=-w (surface compiler warnings)
  -h, --help               Show this help message
USAGE
}

parse_args() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -f|--fast)         FAST_MODE=1 ;;
            -c|--clean)        CLEAN_BUILD=1 ;;
            -d|--defconfig)    FORCE_DEFCONFIG=1 ;;
            --ci)              CI_MODE=1; FAST_MODE=0 ;;
            --check-config)    CHECK_ONLY=1; FORCE_DEFCONFIG=1 ;;
            --strict-warnings) STRICT_WARNINGS=1 ;;
            --toolchain)
                shift
                TOOLCHAIN_MODE="${1:-}"
                if [ -z "$TOOLCHAIN_MODE" ]; then
                    log_error "--toolchain requires an argument (gcc8|gcc-sys|clang)"
                    exit 1
                fi
                ;;
            -h|--help)         usage; exit 0 ;;
            *)
                log_error "Unknown option: $1"
                usage
                exit 1
                ;;
        esac
        shift
    done
}

build_tag() {
    local date_iso git_sha
    date_iso=$(date +%Y%m%d)
    git_sha=$(git rev-parse --short=7 HEAD 2>/dev/null || echo "nogit")
    echo "${date_iso}-${git_sha}"
}

acquire_toolchain() {
    case "${TOOLCHAIN_MODE}" in
        gcc8)
            if [ ! -d "${TOOLCHAIN_DIR}/${GCC8_NAME}" ]; then
                log_info "ARM GCC 8.3 toolchain not found. Downloading..."
                mkdir -p "${TOOLCHAIN_DIR}"
                wget -c -q --show-progress "${GCC8_URL}" -O "${TOOLCHAIN_DIR}/${GCC8_TAR}" || \
                    curl -fsSL "${GCC8_URL}" -o "${TOOLCHAIN_DIR}/${GCC8_TAR}"
                log_info "Extracting toolchain..."
                tar -xf "${TOOLCHAIN_DIR}/${GCC8_TAR}" -C "${TOOLCHAIN_DIR}"
                rm -f "${TOOLCHAIN_DIR}/${GCC8_TAR}"
            fi
            export PATH="${TOOLCHAIN_DIR}/${GCC8_NAME}/bin:${PATH}"
            CC_BIN="aarch64-linux-gnu-gcc"
            MAKE_EXTRA_ARGS=()
            log_success "Compiler [gcc8]: $(aarch64-linux-gnu-gcc --version | head -n 1)"
            ;;
        gcc-sys)
            if ! command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
                log_error "System aarch64-linux-gnu-gcc not found in PATH"
                exit 1
            fi
            CC_BIN="aarch64-linux-gnu-gcc"
            MAKE_EXTRA_ARGS=()
            log_success "Compiler [gcc-sys]: $(aarch64-linux-gnu-gcc --version | head -n 1)"
            ;;
        clang)
            if [ -d "${HOME}/toolchains/bin" ]; then
                export PATH="${HOME}/toolchains/bin:${PATH}"
            fi
            if ! command -v clang >/dev/null 2>&1; then
                log_error "clang not found in PATH"
                exit 1
            fi
            CC_BIN="clang"
            MAKE_EXTRA_ARGS=(
                CLANG_TRIPLE="aarch64-linux-gnu-"
                LD="ld.lld"
                AR="llvm-ar"
                NM="llvm-nm"
                OBJCOPY="llvm-objcopy"
                OBJDUMP="llvm-objdump"
                STRIP="llvm-strip"
            )
            log_success "Compiler [clang]: $(clang --version | head -n 1)"
            ;;
        *)
            log_error "Unsupported toolchain mode: ${TOOLCHAIN_MODE}"
            exit 1
            ;;
    esac
}

verify_invariants() {
    local cfg="${OUT_DIR}/.config"
    local failed=0

    log_info "Verifying non-negotiable Kirin 659 kernel invariants..."

    require_y() {
        if ! grep -qx "${1}=y" "$cfg"; then
            log_error "INVARIANT VIOLATION: ${1} MUST be =y"
            failed=1
        fi
    }

    require_not_y() {
        if grep -qx "${1}=y" "$cfg"; then
            log_error "INVARIANT VIOLATION: ${1} MUST NOT be enabled"
            failed=1
        fi
    }

    # Invariant 2: SELinux pmalloc protection (Manual hook ONLY, no KSU kprobes)
    require_y     "CONFIG_KSU"
    require_y     "CONFIG_KSU_LSM_SECURITY_HOOKS"
    require_not_y "CONFIG_KSU_KPROBES_KSUD"
    require_not_y "CONFIG_KSU_KPROBES_HOOK"

    # Invariant 3: Interactive CPU governor default (schedutil RT DL battery bug)
    require_y     "CONFIG_CPU_FREQ_DEFAULT_GOV_INTERACTIVE"
    require_not_y "CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL"

    # Invariant 4: Huawei BFM / OASES / KSTATE / HWLOG disabled, LOG_EXCEPTION kept
    require_not_y "CONFIG_HUAWEI_BFM"
    require_not_y "CONFIG_HW_BFMR_HISI"
    require_not_y "CONFIG_USE_BOOTFAIL_RECOVERY_SOLUTION"
    require_not_y "CONFIG_OASES"
    require_not_y "CONFIG_HUAWEI_KSTATE"
    require_not_y "CONFIG_HWLOG_KERNEL"
    require_y     "CONFIG_LOG_EXCEPTION"
    # Invariant 6: Zero closed-source .S block blobs -> DEBUG_SPINLOCK disabled + deadline I/O
    require_not_y "CONFIG_HISI_BLK"
    require_not_y "CONFIG_HISI_BLOCK_FREQUENCE_CONTROL"
    require_not_y "CONFIG_DEBUG_SPINLOCK"
    require_y     "CONFIG_DEFAULT_DEADLINE"
    # Invariant 7: Linux 4.9 lz4hc ZRAM backend fails decompression (err=-22)
    require_not_y "CONFIG_CRYPTO_LZ4HC"

    if [ "$failed" -ne 0 ]; then
        log_error "Aborting build due to Kirin 659 invariant violation(s)."
        exit 1
    fi
    log_success "All Kirin 659 invariants verified OK."
}

compile_kernel() {
    export ARCH=arm64
    export SUBARCH=arm64
    export CROSS_COMPILE=aarch64-linux-gnu-

    local cores cc_cmd kcflags
    cores=$(nproc --all 2>/dev/null || nproc 2>/dev/null || echo 4)

    if command -v ccache >/dev/null 2>&1; then
        export CCACHE_DIR="${CCACHE_DIR:-${HOME}/.cache/ccache}"
        cc_cmd="ccache ${CC_BIN}"
        log_info "ccache enabled (${CCACHE_DIR})"
    else
        cc_cmd="${CC_BIN}"
    fi

    if [ "${CLEAN_BUILD}" -eq 1 ]; then
        log_info "Cleaning ${OUT_DIR}..."
        rm -rf "${OUT_DIR}"
    fi

    if [ "${FORCE_DEFCONFIG}" -eq 1 ] || [ ! -f "${OUT_DIR}/.config" ] || [ "${DEFCONFIG_FILE}" -nt "${OUT_DIR}/.config" ]; then
        log_info "Generating kernel configuration via phenix_defconfig..."
        make O=out "${MAKE_EXTRA_ARGS[@]}" phenix_defconfig
    else
        log_info "Reusing existing out/.config (pass --defconfig to force regenerate)"
    fi

    verify_invariants
    if [ "${CHECK_ONLY}" -eq 1 ]; then
        log_success "Config check completed (--check-config)."
        exit 0
    fi

    if [ "${STRICT_WARNINGS}" -eq 1 ]; then
        kcflags=""
        log_info "Strict warning mode enabled (no global -w)."
    else
        kcflags="-w"
    fi

    log_info "Compiling Linux 4.9 kernel using ${cores} threads..."
    make O=out CC="${cc_cmd}" "${MAKE_EXTRA_ARGS[@]}" ${kcflags:+KCFLAGS="$kcflags"} -j"${cores}"

    if [ ! -f "out/arch/arm64/boot/Image.gz" ]; then
        log_error "Kernel binary Image.gz was not produced. Compilation failed."
        exit 1
    fi
    log_success "Kernel binary compiled: out/arch/arm64/boot/Image.gz"
    if command -v ccache >/dev/null 2>&1; then
        ccache -s | head -n 8 || true
    fi
}

assemble_images() {
    mkdir -p "${OUT_IMAGES_DIR}"
    local tag
    tag=$(build_tag)

    log_info "Packing Permissive boot image (Recommended for Treble GSIs)..."
    python3 tools/mkbootimg --kernel out/arch/arm64/boot/Image.gz \
        ${KIRIN_OFFSETS} \
        --cmdline "${CMDLINE_COMMON} androidboot.selinux=permissive" \
        --output "${OUT_IMAGES_DIR}/Phenix_KSU-permissive-${tag}.img"

    if [ "${FAST_MODE}" -eq 0 ]; then
        log_info "Packing Enforcing boot image..."
        python3 tools/mkbootimg --kernel out/arch/arm64/boot/Image.gz \
            ${KIRIN_OFFSETS} \
            --cmdline "${CMDLINE_COMMON} androidboot.selinux=enforcing" \
            --output "${OUT_IMAGES_DIR}/Phenix_KSU-enforcing-${tag}.img"
    fi

    log_success "Flashable image(s) saved to: ${OUT_IMAGES_DIR}/"
    ls -lh "${OUT_IMAGES_DIR}"/Phenix_KSU-*-"${tag}".img
}

package_release() {
    local tag ak3_dir apk_path
    tag=$(build_tag)
    apk_path="${OUT_IMAGES_DIR}/${KSU_APK_NAME}"

    if [ ! -f "${apk_path}" ]; then
        log_info "Fetching matching KernelSU-Next ${KSU_VERSION_TAG} Manager APK..."
        curl -fsSL "${KSU_APK_URL}" -o "${apk_path}"
    else
        log_info "Using cached ${KSU_APK_NAME}"
    fi

    local actual_sha
    actual_sha=$(sha256sum "${apk_path}" | awk '{print $1}')
    if [ "${actual_sha}" != "${KSU_APK_SHA256}" ]; then
        log_error "APK SHA256 mismatch! Expected ${KSU_APK_SHA256}, got ${actual_sha}"
        rm -f "${apk_path}"
        exit 1
    fi
    log_success "Verified ${KSU_APK_NAME} SHA256."

    log_info "Packaging pinned AnyKernel3 (${ANYKERNEL3_COMMIT:0:10}) flashable zip..."
    ak3_dir="${OUT_DIR}/anykernel3"
    if [ ! -f "${ak3_dir}/.pinned_sha" ] || [ "$(cat "${ak3_dir}/.pinned_sha")" != "${ANYKERNEL3_COMMIT}" ]; then
        rm -rf "${ak3_dir}"
        git init -q "${ak3_dir}"
        git -C "${ak3_dir}" remote add origin "${ANYKERNEL3_REPO}"
        git -C "${ak3_dir}" fetch -q --depth 1 origin "${ANYKERNEL3_COMMIT}"
        git -C "${ak3_dir}" checkout -q FETCH_HEAD
        rm -rf "${ak3_dir}/.git" "${ak3_dir}/README.md"
        echo "${ANYKERNEL3_COMMIT}" > "${ak3_dir}/.pinned_sha"
    fi

    cp tools/anykernel3/anykernel.sh "${ak3_dir}/anykernel.sh"
    cp out/arch/arm64/boot/Image.gz "${ak3_dir}/Image.gz"
    (
        cd "${ak3_dir}"
        zip -9 -q -r "${OUT_IMAGES_DIR}/Phenix_KSU-${KSU_VERSION_TAG}-${tag}-AnyKernel3.zip" . -x "*.git*" "README.md" "*placeholder" ".pinned_sha"
    )

    log_info "Integrating flasher scripts..."
    cp tools/flasher/flash.bat tools/flasher/flash.sh "${OUT_IMAGES_DIR}/"

    (
        cd "${OUT_IMAGES_DIR}"
        sha256sum \
            "Phenix_KSU-permissive-${tag}.img" \
            "Phenix_KSU-enforcing-${tag}.img" \
            "${KSU_APK_NAME}" \
            flash.bat flash.sh \
            "Phenix_KSU-${KSU_VERSION_TAG}-${tag}-AnyKernel3.zip" > SHA256SUMS.txt
        zip -9 -q "Phenix_KSU-${KSU_VERSION_TAG}-${tag}.zip" \
            "Phenix_KSU-permissive-${tag}.img" \
            "Phenix_KSU-enforcing-${tag}.img" \
            "${KSU_APK_NAME}" \
            flash.bat flash.sh \
            "Phenix_KSU-${KSU_VERSION_TAG}-${tag}-AnyKernel3.zip" \
            SHA256SUMS.txt
    )

    if [ "${CI_MODE}" -eq 1 ] && [ -n "${GITHUB_ENV:-}" ]; then
        echo "BUILD_TAG=${tag}" >> "${GITHUB_ENV}"
        echo "KSU_VERSION_TAG=${KSU_VERSION_TAG}" >> "${GITHUB_ENV}"
    fi

    log_success "Standalone Release ZIP ready: ${OUT_IMAGES_DIR}/Phenix_KSU-${KSU_VERSION_TAG}-${tag}.zip"
    log_success "AnyKernel3 ZIP ready: ${OUT_IMAGES_DIR}/Phenix_KSU-${KSU_VERSION_TAG}-${tag}-AnyKernel3.zip"
}

main() {
    parse_args "$@"

    echo -e "${BOLD}${BLUE}================================================================${NC}"
    if [ "${FAST_MODE}" -eq 1 ]; then
        echo -e "${BOLD}${BLUE} HiSilicon Kirin 659 (Hi6250) Fast Local Test Builder           ${NC}"
    else
        echo -e "${BOLD}${BLUE} HiSilicon Kirin 659 (Hi6250) KernelSU Automated Builder        ${NC}"
    fi
    echo -e "${BOLD}${BLUE}================================================================${NC}"

    acquire_toolchain
    compile_kernel
    assemble_images
    if [ "${FAST_MODE}" -eq 0 ]; then
        package_release
    else
        log_info "Fast mode: skipped enforcing image, APK, AnyKernel3 & release ZIP."
    fi

    echo -e "${GREEN}================================================================${NC}"
    echo -e "${GREEN}[+] Build completed successfully!                               ${NC}"
    echo -e "${GREEN}================================================================${NC}"
}

main "$@"
