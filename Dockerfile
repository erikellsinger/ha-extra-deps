FROM ghcr.io/home-assistant/home-assistant:stable

# Baked in so HA skips runtime pip install and the container stays rootless.
COPY python-deps.txt /tmp/python-deps.txt
RUN uv pip install --no-cache -r /tmp/python-deps.txt \
    && rm /tmp/python-deps.txt
