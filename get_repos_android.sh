#! /bin/bash

# Imports the ROS 2 core packages that 'build_android.sh' cross-compiles for Android.
# Run 'get_repos.sh' first: it imports the packages that are shared with the host build.
# The core packages go to 'android/src'. A host build does not see them ('android/COLCON_IGNORE').

SCRIPT_DIR=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")

if [ -z "${ROS_DISTRO}" ]; then
    echo "Can't detect ROS2 version. Source your ros2 distro first."
    exit 1
fi

REPOS_FILE="ros2_${ROS_DISTRO}_android.repos"
if [ ! -f "${SCRIPT_DIR}/${REPOS_FILE}" ]; then
    echo "Android build is not supported for ROS2 ${ROS_DISTRO} ('${REPOS_FILE}' not found)."
    exit 1
fi

echo "Detected ROS2 ${ROS_DISTRO}. Getting Android dependencies from '${REPOS_FILE}'"
mkdir -p "${SCRIPT_DIR}/android/src"
vcs import --recursive "${SCRIPT_DIR}/android/src" < "${SCRIPT_DIR}/${REPOS_FILE}"
