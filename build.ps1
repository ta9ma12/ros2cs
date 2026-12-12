
<#
.SYNOPSIS
    Builds 'ros2cs'
.DESCRIPTION
    This script runs colcon build
.PARAMETER with_tests
    build with tests
.PARAMETER standalone
    standalone build
#>
Param (
    [Parameter(Mandatory=$false)][switch]$with_tests=$false,
    [Parameter(Mandatory=$false)][switch]$standalone=$false
)

$msg="Build started."
$tests_switch=0
if($with_tests) {
    $msg+=" (with tests)"
    $tests_switch=1
}
$standalone_switch=0
if($standalone) {
    $msg+=" (standalone)"
    $standalone_switch=1
}

# With several Pythons installed, CMake takes the newest one it finds, which may lack the Python
# packages of ROS 2 (catkin_pkg, empy...): use the Python of the environment colcon runs in
$python_args=@()
$python=$null
if(Get-Command python -ErrorAction SilentlyContinue) {
    $python=(& python -c "import sys; print(sys.executable)" 2>$null)
}
if($python -and (Test-Path $python)) {
    $python_args=@("-DPython3_EXECUTABLE=$python", "-DPYTHON_EXECUTABLE=$python")
    $msg+=" Python: $python"
}

Write-Host $msg -ForegroundColor Green
colcon build --merge-install --event-handlers console_direct+ --cmake-args -DSTANDALONE_BUILD:int=$standalone_switch -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING:int=$tests_switch @python_args --no-warn-unused-cli
