# The smallest Linux computer with a screen and no monitor that Flisk Control can drive. Used by test.sh.
FROM debian:bookworm-slim
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
    xvfb xdotool scrot dbus-x11 at-spi2-core python3 python3-pyatspi gir1.2-atspi-2.0 openbox fonts-dejavu-core galculator >/dev/null \
    && rm -rf /var/lib/apt/lists/*
COPY flisk-control-linux desk.sh check.py /opt/flisk/
# Programs run as an ordinary user, never as root.
RUN useradd --create-home flisk
USER flisk
WORKDIR /home/flisk
ENV PATH="/opt/flisk:${PATH}"
CMD ["sh", "-c", ". /opt/flisk/desk.sh && python3 /opt/flisk/check.py"]
