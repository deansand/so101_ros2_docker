# syntax=docker/dockerfile:1
# ============================================================================
# so101_ros2 Docker image
# Base: ROS2 Humble (Ubuntu 22.04) + Miniconda (lerobot_ros2 env) + workspace
# ============================================================================
FROM osrf/ros:humble-desktop AS base

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    ROS_DISTRO=humble \
    RMW_IMPLEMENTATION=rmw_fastrtps_cpp

# ---------------------------------------------------------------------------
# System dependencies
# ---------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        git \
        curl \
        wget \
        nano \
        vim \
        build-essential \
        cmake \
        python3-pip \
        python3-rosdep \
        python3-colcon-common-extensions \
        python3-catkin-pkg-modules \
        ros-humble-rmw-cyclonedds-cpp \
        iproute2 \
        net-tools \
        udev \
        usbutils \
        sudo \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
# Non-root user (needed for dialout/USB access and to avoid Conda-as-root issues)
# ---------------------------------------------------------------------------
ARG USERNAME=ros
ARG USER_UID=1000
ARG USER_GID=1000

RUN groupadd --gid $USER_GID $USERNAME \
    && useradd --uid $USER_UID --gid $USER_GID -m $USERNAME \
    && echo "$USERNAME ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/$USERNAME \
    && chmod 0440 /etc/sudoers.d/$USERNAME \
    && usermod -aG dialout,plugdev $USERNAME

USER $USERNAME
WORKDIR /home/$USERNAME

# ---------------------------------------------------------------------------
# Miniforge (community conda-forge installer — avoids Anaconda ToS/channel
# issues that commonly break "conda create" in fresh containers)
# ---------------------------------------------------------------------------
ENV CONDA_DIR=/home/$USERNAME/miniconda3
RUN ARCH=$(uname -m) \
    && wget -q "https://github.com/conda-forge/miniforge/releases/latest/download/Miniforge3-Linux-${ARCH}.sh" -O /tmp/miniconda.sh \
    && bash /tmp/miniconda.sh -b -p $CONDA_DIR \
    && rm /tmp/miniconda.sh
ENV PATH=$CONDA_DIR/bin:$PATH

# Use -v for verbose output so any real failure is visible in build logs,
# and set always-yes/show-channel-urls to avoid interactive hangs.
RUN conda config --set always_yes yes \
    && conda create -v -n lerobot_ros2 python=3.10 \
    && conda install -v -n lerobot_ros2 -c conda-forge "libstdcxx-ng>=12" "libgcc-ng>=12" \
    && conda init bash

# ---------------------------------------------------------------------------
# Forked LeRobot
# ---------------------------------------------------------------------------
RUN git clone https://github.com/nimiCurtis/lerobot.git /home/$USERNAME/lerobot
RUN $CONDA_DIR/envs/lerobot_ros2/bin/pip install -e "/home/$USERNAME/lerobot[all]"

# ---------------------------------------------------------------------------
# ROS2 workspace + so101_ros2
# ---------------------------------------------------------------------------
ENV ROS2_WS=/home/$USERNAME/ros2_ws
RUN mkdir -p $ROS2_WS/src
WORKDIR $ROS2_WS/src
RUN git clone --recurse-submodules https://github.com/nimiCurtis/so101_ros2.git

WORKDIR $ROS2_WS
RUN sudo rosdep init || true \
    && rosdep update \
    && . /opt/ros/$ROS_DISTRO/setup.sh \
    && sudo apt-get update \
    && rosdep install --from-paths src --ignore-src -r -y --skip-keys "librealsense2" \
    && sudo rm -rf /var/lib/apt/lists/*

# Symlink the lerobot package into the bridge's install site-packages
# (mirrors the manual workaround described in the project README)
ENV LECONDA_SITE_PACKAGES=$CONDA_DIR/envs/lerobot_ros2/lib/python3.10/site-packages \
    LEROBOT_SRC=/home/$USERNAME/lerobot/src/lerobot \
    SO101BRIDGE_INSTALL_SITE_PACKAGES=$ROS2_WS/install/so101_ros2_bridge/lib/python3.10/site-packages/lerobot

RUN PATH="/usr/bin:$PATH" . /opt/ros/$ROS_DISTRO/setup.sh \
    && PATH="/usr/bin:$PATH" colcon build --symlink-install \
    && mkdir -p $(dirname $SO101BRIDGE_INSTALL_SITE_PACKAGES) \
    && ln -sf $LEROBOT_SRC $SO101BRIDGE_INSTALL_SITE_PACKAGES

# ---------------------------------------------------------------------------
# Shell environment
# ---------------------------------------------------------------------------
RUN echo "source /opt/ros/$ROS_DISTRO/setup.bash" >> /home/$USERNAME/.bashrc \
    && echo "export RMW_IMPLEMENTATION=rmw_fastrtps_cpp" >> /home/$USERNAME/.bashrc \
    && echo "source $ROS2_WS/install/setup.bash" >> /home/$USERNAME/.bashrc \
    && echo "export LECONDA_SITE_PACKAGES=$LECONDA_SITE_PACKAGES" >> /home/$USERNAME/.bashrc \
    && echo "export LEROBOT_SRC=$LEROBOT_SRC" >> /home/$USERNAME/.bashrc \
    && echo "export SO101BRIDGE_INSTALL_SITE_PACKAGES=$SO101BRIDGE_INSTALL_SITE_PACKAGES" >> /home/$USERNAME/.bashrc

COPY --chown=$USERNAME:$USERNAME entrypoint.sh /home/$USERNAME/entrypoint.sh
RUN sudo chmod +x /home/$USERNAME/entrypoint.sh

ENTRYPOINT ["/home/ros/entrypoint.sh"]
CMD ["bash"]