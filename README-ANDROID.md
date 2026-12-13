# Ros2cs - Android

This readme explains how to cross-compile ros2cs for Android (`arm64-v8a`) on Ubuntu. For general information, please see [README.md](README.md).

Android has no ROS 2 installation to rely on, so the Android build compiles the ROS 2 core libraries (rcl, rmw, Fast DDS, ...) from source with the Android NDK, together with ros2cs and the messages. The middleware is `rmw_fastrtps_cpp` (Fast DDS).

## Prerequisites

* The prerequisites of the Ubuntu build ([README-UBUNTU.md](README-UBUNTU.md)), with ROS 2 Humble or Jazzy installed on its Ubuntu version. The build runs the code generators of the installed ROS 2.
* Android NDK. Unity's Android Build Support comes with one, in `<UNITY_EDITOR_DIR>/Editor/Data/PlaybackEngines/AndroidPlayer/NDK`.

## Building

```bash
. /opt/ros/jazzy/setup.bash   # or humble
./get_repos.sh
./get_repos_android.sh
./build_android.sh --ndk-path <ANDROID_NDK>
```

* `get_repos_android.sh` imports the ROS 2 core packages listed in `ros2_<distro>_android.repos` into `android/src`.
* `build_android.sh` options:
  * `--ndk-path` - Android NDK directory. Defaults to `ANDROID_NDK_HOME` or `ANDROID_NDK_ROOT`.
  * `--api-level` - Android API level the libraries are built for, default `28`. The application can't support lower API levels than this.
  * `--clean` - removes the previous Android build first.

The build goes to `build_android`, `install_android` and `log_android`, so it does not mix with a host build (`build.sh`). A host build does not see the packages in `android/src` either (`android/COLCON_IGNORE`).

Results:

* `install_android/lib/dotnet` - C# assemblies, the same as on other platforms.
* `install_android/lib` - native libraries, including the C++ runtime of the NDK (`libc++_shared.so`). Jazzy puts the libraries of some vendor packages into `install_android/opt/<package>/lib`.

## Using the libraries

On Android, ros2cs loads its native libraries by file name (`GlobalVariables.absolutePath` is empty by default), so pack all of them into the application, in `lib/arm64-v8a` of the APK. The dynamic linker of the application finds them there.

## Notes

* `build_android.sh` patches `dotnet_cmake_module` (in `src/external`) to accept Android as a target system, see `android/patches`.
* It also applies the fixes in `android/patches/<distro>` to the sources in `android/src`, e.g. for Humble a fix of Fast DDS 2.6 for the C++ library of the NDK (libc++), from Fast DDS 2.10.
* Libraries are linked for 16 KB memory pages, which apps on Google Play have to support for Android 15 and later devices.
