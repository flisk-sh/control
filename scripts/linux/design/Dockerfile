# A Linux computer with no monitor that can open a building model: FreeCAD, Flisk Control and a screen in memory.
FROM debian:trixie-slim
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
    freecad python3-pip python3-numpy python3-matplotlib xvfb xdotool scrot dbus-x11 at-spi2-core \
    python3-pyatspi gir1.2-atspi-2.0 openbox fonts-dejavu-core libgl1-mesa-dri >/dev/null \
    && rm -rf /var/lib/apt/lists/*
# IfcOpenShell reads the model; Debian does not have it.
RUN pip install -q --break-system-packages --no-cache-dir --only-binary :all: ifcopenshell==0.9.0.post1
COPY flisk-control-linux desk.sh design/ /opt/flisk/
RUN useradd --create-home flisk
USER flisk
WORKDIR /home/flisk
ENV PATH="/opt/flisk:${PATH}"
