#!/usr/bin/env bash
set -e

source /opt/ros/humble/setup.bash
if [ -f /home/ros/ros2_ws/install/setup.bash ]; then
    source /home/ros/ros2_ws/install/setup.bash
fi
export RMW_IMPLEMENTATION=rmw_cyclonedds_cpp

exec "$@"