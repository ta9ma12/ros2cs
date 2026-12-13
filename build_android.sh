#!/bin/bash

# Cross-compiles ros2cs for Android (arm64-v8a), together with the ROS 2 core libraries it needs.
# Run it from the workspace root, after 'get_repos.sh' and 'get_repos_android.sh'.
# The build goes to 'build_android', 'install_android' and 'log_android', apart from a host build.

SCRIPT_DIR=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")

display_usage() {
    echo "Usage: "
    echo "build_android.sh [--ndk-path <ANDROID_NDK>] [--api-level <API_LEVEL>] [--clean]"
    echo ""
    echo "Options:"
    echo "--ndk-path - Android NDK directory, default: ANDROID_NDK_HOME or ANDROID_NDK_ROOT."
    echo "--api-level - Android API level the libraries are built for (the lowest one they run on), default: 28."
    echo "--clean - remove the previous Android build first."
}

if [ -z "${ROS_DISTRO}" ]; then
    echo "Source your ros2 distro first (humble and jazzy are supported for Android)"
    exit 1
fi

ANDROID_NDK="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT}}"
ANDROID_ABI=arm64-v8a
ANDROID_API_LEVEL=28
CLEAN=0

while [[ $# -gt 0 ]]; do
  key="$1"
  case $key in
    -p|--ndk-path)
      ANDROID_NDK="$2"
      shift # past argument
      shift # past value
      ;;
    -a|--api-level)
      ANDROID_API_LEVEL="$2"
      shift # past argument
      shift # past value
      ;;
    -c|--clean)
      CLEAN=1
      shift # past argument
      ;;
    -h|--help)
      display_usage
      exit 0
      ;;
    *)    # unknown option
      echo "Unknown option: $key"
      display_usage
      exit 1
      ;;
  esac
done

TOOLCHAIN_FILE="${ANDROID_NDK}/build/cmake/android.toolchain.cmake"
if [ -z "${ANDROID_NDK}" ] || [ ! -f "${TOOLCHAIN_FILE}" ]; then
    echo "Android NDK not found. Pass its directory with '--ndk-path'."
    echo "Unity's Android Build Support comes with one: <UNITY_EDITOR_DIR>/Editor/Data/PlaybackEngines/AndroidPlayer/NDK"
    exit 1
fi
ANDROID_NDK=$(readlink -f "${ANDROID_NDK}")
TOOLCHAIN_FILE="${ANDROID_NDK}/build/cmake/android.toolchain.cmake"

ANDROID_SRC="${SCRIPT_DIR}/android/src"
if [ ! -d "${ANDROID_SRC}" ]; then
    echo "Android dependencies not found in '${ANDROID_SRC}'. Run 'get_repos_android.sh' first."
    exit 1
fi

BUILD_BASE="${PWD}/build_android"
INSTALL_BASE="${PWD}/install_android"
LOG_BASE="${PWD}/log_android"

if [ $CLEAN == 1 ]; then
    echo "Removing the previous Android build..."
    rm -rf "${BUILD_BASE}" "${INSTALL_BASE}" "${LOG_BASE}"
fi

# dotnet_cmake_module stops on systems it does not know. C# assemblies do not depend on the
# platform, so Android builds them as Linux does.
DOTNET_CMAKE_MODULE="${SCRIPT_DIR}/src/external/build_tools/dotnet_cmake_module"
DOTNET_CMAKE_MODULE_PATCH="${SCRIPT_DIR}/android/patches/dotnet_cmake_module.patch"
if ! git -C "${DOTNET_CMAKE_MODULE}" apply --reverse --check "${DOTNET_CMAKE_MODULE_PATCH}" 2>/dev/null; then
    if ! git -C "${DOTNET_CMAKE_MODULE}" apply "${DOTNET_CMAKE_MODULE_PATCH}"; then
        echo "Could not patch '${DOTNET_CMAKE_MODULE}' for Android. Run 'get_repos.sh' first."
        exit 1
    fi
fi

# Fixes of the Android sources for the distribution: android/patches/<distro>/<repository>.patch is
# applied to the repository android/src/<repository>, as in the .repos file
PATCHES_DIR="${SCRIPT_DIR}/android/patches/${ROS_DISTRO}"
if [ -d "${PATCHES_DIR}" ]; then
    while IFS= read -r -d '' PATCH; do
        REPO="${PATCH#"${PATCHES_DIR}/"}"
        REPO="${ANDROID_SRC}/${REPO%.patch}"
        if git -C "${REPO}" apply --reverse --check "${PATCH}" 2>/dev/null; then
            continue
        fi
        if ! git -C "${REPO}" apply "${PATCH}"; then
            echo "Could not apply '${PATCH}' to '${REPO}'. Run 'get_repos_android.sh' again."
            exit 1
        fi
        echo "Applied '${PATCH}'."
    done < <(find "${PATCHES_DIR}" -name "*.patch" -print0 | sort -z)
fi

# Packages ros2cs does not need on Android: linters, Python, tests, examples, and geometry2
# packages except tf2_msgs (the others need ROS 2 client libraries or more dependencies).
PKG_IGNORE="ament_lint_auto ament_lint_common ament_lint_cmake ament_flake8 ament_pep257 ament_copyright
lttngpy tf2_py tf2_ros_py examples_tf2_py
test_rmw_implementation test_tracetools test_tracetools_launch test_tf2 ros2cs_tests ros2cs_examples
geometry2 tf2 tf2_bullet tf2_eigen tf2_eigen_kdl tf2_geometry_msgs tf2_kdl tf2_ros tf2_sensor_msgs tf2_tools"

# Android 15 and later devices can use 16 KB memory pages, which Google Play requires apps to support.
# The toolchain file of the NDK ignores LDFLAGS: its option for 16 KB pages (NDK r27 and later) is set
# in a toolchain file that includes it, which the vendor packages pass on to the libraries they build
NDK_MAJOR=$(sed -n 's/^Pkg\.Revision *= *\([0-9]*\).*/\1/p' "${ANDROID_NDK}/source.properties" 2>/dev/null)
if [ -n "${NDK_MAJOR}" ] && [ "${NDK_MAJOR}" -lt 27 ]; then
    echo "Warning: the libraries built with NDK r${NDK_MAJOR} do not support 16 KB memory pages, use NDK r27 or later."
fi
mkdir -p "${BUILD_BASE}"
TOOLCHAIN_WRAPPER="${BUILD_BASE}/android_flexible_page_sizes.toolchain.cmake"
cat > "${TOOLCHAIN_WRAPPER}" <<EOF
set(ANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES ON)
include("${TOOLCHAIN_FILE}")
EOF
# pkg-config must only see libraries built for Android (libyaml_vendor looks up yaml-0.1 with it)
export PKG_CONFIG_LIBDIR="${INSTALL_BASE}/lib/pkgconfig"

# Fast DDS runs a test program at configuration (try_run) to find out whether std::shared_mutex lets
# readers in while a writer waits, which cannot be done when cross-compiling. Its result with the
# libc++ of the NDK is given: writers first, with which Fast DDS uses its own shared_mutex
FASTDDS_TRY_RUN_RESULTS="-DSM_RUN_RESULT=0 -DSM_RUN_RESULT__TRYRUN_OUTPUT=PTHREAD_RWLOCK_PREFER_WRITER_NONRECURSIVE_NP"

# With PSModulePath set, as in a PowerShell session or on GitHub runners, colcon sets up the build
# environment with PowerShell, which leaves out the environment hooks of ament packages (PYTHONPATH
# and AMENT_PREFIX_PATH) with ROS 2 Humble: the generators of ros2cs are then not found
unset PSModulePath
echo "Build started (Android ${ANDROID_ABI}, API level ${ANDROID_API_LEVEL})."
if ! colcon --log-base "${LOG_BASE}" build \
--base-paths . "${ANDROID_SRC}" \
--build-base "${BUILD_BASE}" \
--install-base "${INSTALL_BASE}" \
--merge-install \
--event-handlers console_stderr+ \
--packages-ignore ${PKG_IGNORE} \
--cmake-args \
-DCMAKE_BUILD_TYPE=Release \
-DBUILD_TESTING=OFF \
-DSTANDALONE_BUILD=OFF \
-DCMAKE_TOOLCHAIN_FILE="${TOOLCHAIN_WRAPPER}" \
-DANDROID_NDK="${ANDROID_NDK}" \
-DCMAKE_ANDROID_NDK="${ANDROID_NDK}" \
-DANDROID_ABI=${ANDROID_ABI} \
-DCMAKE_ANDROID_ARCH_ABI=${ANDROID_ABI} \
-DANDROID_PLATFORM=android-${ANDROID_API_LEVEL} \
-DANDROID_NATIVE_API_LEVEL=${ANDROID_API_LEVEL} \
-DANDROID_STL=c++_shared \
-DCMAKE_FIND_ROOT_PATH="${INSTALL_BASE}" \
-DFOONATHAN_MEMORY_FORCE_VENDORED_BUILD=ON \
-DTHIRDPARTY_TinyXML2=FORCE \
-DTHIRDPARTY_Asio=FORCE \
-DCOMPILE_EXAMPLES=OFF \
-DTRACETOOLS_DISABLED=ON \
-DTRACETOOLS_STATUS_CHECKING_TOOL=OFF \
${FASTDDS_TRY_RUN_RESULTS} \
-Wno-deprecated \
--no-warn-unused-cli; then
    exit 1
fi

# The libraries share one C++ runtime (ANDROID_STL=c++_shared), which has to be shipped with them
CXX_SHARED=$(find "${ANDROID_NDK}/toolchains/llvm/prebuilt" -path "*/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so" | head -n 1)
if [ -z "${CXX_SHARED}" ]; then
    echo "libc++_shared.so for ${ANDROID_ABI} not found in '${ANDROID_NDK}'."
    exit 1
fi
cp "${CXX_SHARED}" "${INSTALL_BASE}/lib/"
